/* =====================================================================
   Fichier    : sqlserver/06_procedures.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : procédures de la couche métier
   Prérequis  : 01_creer_base.sql, 02_creer_schemas.sql, 03_creer_tables.sql
   Relançable : oui (CREATE OR ALTER)
   Erreurs    : codes normalisés 50001 à 50009 ; chaque refus est annulé
                (ROLLBACK) puis noté dans ops.JOURNAL_AUDIT (RG10)
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   metier.p_programmer_depart
   Règles  : RG01 - un départ = une ligne, un car, un chauffeur, une date
                    et une heure ;
                    le car doit être DISPONIBLE et le chauffeur actif ;
                    ni le car ni le chauffeur ne sont sur deux départs
                    qui se chevauchent ;
                    le chauffeur a au moins 8 h de repos entre l'arrivée
                    prévue d'un départ et le départ suivant.
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Test    : T04 (chauffeur avec 5 h de repos -> 50003)
   Entrées : ligne, sens (ALLER ou RETOUR), car, chauffeur, date et heure
             du départ ; départ initial si c'est un départ supplémentaire (RG13)
   Sortie  : @id_depart, l'identifiant du départ créé
   Erreur  : 50003 (car ou chauffeur indisponible, ou ligne inutilisable)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_programmer_depart
    @id_ligne           INT,
    @sens               VARCHAR(6)   = 'ALLER',
    @id_car             INT,
    @id_chauffeur       INT,
    @date_heure_depart  DATETIME2(0),
    @id_depart_initial  INT          = NULL,
    @id_depart          INT          = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;      -- toute erreur annule la transaction en cours

    DECLARE @repos_min_heures  INT = 8;
    DECLARE @duree_min         INT;
    DECLARE @date_heure_arrivee DATETIME2(0);
    DECLARE @motif             NVARCHAR(400);

    BEGIN TRY
        BEGIN TRANSACTION;

        /* 1. La ligne existe, elle est active, et le sens est valide */
        SELECT @duree_min = l.duree_prevue_min
        FROM ref.LIGNE AS l
        WHERE l.id_ligne = @id_ligne
          AND l.active = 1;

        IF @duree_min IS NULL OR @sens NOT IN ('ALLER', 'RETOUR') OR @date_heure_depart IS NULL
        BEGIN
            SET @motif = CONCAT(N'Ligne ', @id_ligne, N' inconnue ou inactive, ou sens/date invalide.');
            THROW 50003, @motif, 1;
        END;

        -- Fin du départ = heure de départ + durée du trajet de la ligne
        SET @date_heure_arrivee = DATEADD(MINUTE, @duree_min, @date_heure_depart);

        /* 2. Le car existe et il est DISPONIBLE */
        IF NOT EXISTS (SELECT 1 FROM ref.CAR WHERE id_car = @id_car AND statut = 'DISPONIBLE')
        BEGIN
            SET @motif = CONCAT(N'Car ', @id_car, N' inconnu ou non disponible.');
            THROW 50003, @motif, 1;
        END;

        /* 3. Le chauffeur existe et il est actif */
        IF NOT EXISTS (SELECT 1 FROM ref.CHAUFFEUR WHERE id_chauffeur = @id_chauffeur AND actif = 1)
        BEGIN
            SET @motif = CONCAT(N'Chauffeur ', @id_chauffeur, N' inconnu ou inactif.');
            THROW 50003, @motif, 1;
        END;

        /* 4. Le car n'est pas déjà sur un départ qui chevauche celui-ci.
              Deux périodes se chevauchent si chacune commence avant la fin de l'autre.
              UPDLOCK, HOLDLOCK : bloque les départs lus jusqu'au COMMIT, pour que
              deux guichets ne programment pas le même car en même temps. */
        IF EXISTS (
            SELECT 1
            FROM ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK)
            WHERE d.id_car = @id_car
              AND d.statut <> 'ANNULE'
              AND d.date_heure_depart         < @date_heure_arrivee
              AND d.date_heure_arrivee_prevue > @date_heure_depart
        )
        BEGIN
            SET @motif = CONCAT(N'Car ', @id_car, N' déjà sur un départ entre ',
                                FORMAT(@date_heure_depart, 'dd/MM/yyyy HH:mm'), N' et ',
                                FORMAT(@date_heure_arrivee, 'dd/MM/yyyy HH:mm'), N'.');
            THROW 50003, @motif, 1;
        END;

        /* 5. Le chauffeur a 8 h de repos avant ET après ce départ.
              On élargit chaque départ existant de 8 h après son arrivée prévue,
              et le nouveau départ de 8 h après la sienne : si les périodes
              élargies se chevauchent, le repos n'est pas respecté.
              Ce test couvre aussi le simple chevauchement. */
        IF EXISTS (
            SELECT 1
            FROM ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK)
            WHERE d.id_chauffeur = @id_chauffeur
              AND d.statut <> 'ANNULE'
              AND d.date_heure_depart < DATEADD(HOUR, @repos_min_heures, @date_heure_arrivee)
              AND DATEADD(HOUR, @repos_min_heures, d.date_heure_arrivee_prevue) > @date_heure_depart
        )
        BEGIN
            SET @motif = CONCAT(N'Chauffeur ', @id_chauffeur,
                                N' indisponible ou sans 8 h de repos autour du départ du ',
                                FORMAT(@date_heure_depart, 'dd/MM/yyyy HH:mm'), N'.');
            THROW 50003, @motif, 1;
        END;

        /* 6. Tout est bon : on crée le départ */
        INSERT INTO ops.DEPART (id_ligne, sens, id_car, id_chauffeur,
                                date_heure_depart, date_heure_arrivee_prevue,
                                est_supplementaire, id_depart_initial)
        VALUES (@id_ligne, @sens, @id_car, @id_chauffeur,
                @date_heure_depart, @date_heure_arrivee,
                CASE WHEN @id_depart_initial IS NULL THEN 0 ELSE 1 END, @id_depart_initial);

        SET @id_depart = SCOPE_IDENTITY();

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        -- RG10 : on garde la trace du refus, après le ROLLBACK pour qu'elle reste
        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_programmer_depart',
                    CONCAT(N'car=', @id_car, N';chauffeur=', @id_chauffeur), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;      -- renvoie l'erreur d'origine (50003...) à l'application
    END CATCH;
END;
GO
