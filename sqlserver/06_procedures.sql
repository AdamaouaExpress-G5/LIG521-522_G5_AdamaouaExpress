/* =====================================================================
   Fichier    : sqlserver/06_procedures.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : procédures de la couche métier
   Prérequis  : 01_creer_base.sql, 02_creer_schemas.sql, 03_creer_tables.sql,
                05_fonctions_calcul.sql (fn_prix_billet)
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

/* ---------------------------------------------------------------------
   metier.p_vendre_billet
   Règles  : RG02 - un siège existe dans le car (1 à nb_places) et n'est
                    vendu qu'une fois par départ ; un billet annulé libère
                    son siège ;
             RG03 - prix selon la ligne et la classe, grille en vigueur à
                    la date du départ (metier.fn_prix_billet) ; la classe
                    vient du siège : 1 à nb_places_vip en VIP (H07) ;
             RG04 - vente fermée 15 min avant le départ, ou départ clos
                    ou annulé ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Tests   : T01 (siège 14 -> billet VALIDE à 5 000 et encaissement),
             T02 (même siège revendu -> 50002), T03 (H-10 min -> 50001)
   Entrées : départ, siège, passager (nom, prénom, téléphone), canal de
             vente, agence (obligatoire au guichet), mode de paiement.
             @date_vente : vide = maintenant. Une autre date (passée)
             n'est acceptée que d'un db_owner : elle sert au jeu d'essai
             et aux tests, jamais au guichet, qui ne peut pas antidater.
   Sorties : @id_billet, @num_billet, @prix
   Erreurs : 50001 (vente fermée, départ inconnu, clos ou sans tarif),
             50002 (siège inexistant ou déjà vendu),
             50000 (paramètre invalide : non journalisé, ce n'est pas un
             refus de règle de gestion)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_vendre_billet
    @id_depart        INT,
    @num_siege        SMALLINT,
    @nom              NVARCHAR(60),
    @prenom           NVARCHAR(60)  = NULL,
    @telephone        VARCHAR(20),
    @canal_vente      VARCHAR(10)   = 'GUICHET',
    @id_agence_vente  INT           = NULL,
    @mode_paiement    VARCHAR(15)   = 'ESPECES',
    @date_vente       DATETIME2(0)  = NULL,
    @id_billet        INT           = NULL OUTPUT,
    @num_billet       VARCHAR(20)   = NULL OUTPUT,
    @prix             INT           = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @fermeture_min      INT = 15;      -- RG04
    DECLARE @maintenant         DATETIME2(0) = SYSDATETIME();
    DECLARE @id_ligne           INT;
    DECLARE @statut_depart      VARCHAR(10);
    DECLARE @date_heure_depart  DATETIME2(0);
    DECLARE @nb_places          SMALLINT;
    DECLARE @nb_places_vip      SMALLINT;
    DECLARE @classe             VARCHAR(10);
    DECLARE @id_passager        INT;
    DECLARE @rang               INT;
    DECLARE @motif              NVARCHAR(400);

    SET @id_billet = NULL;
    SET @num_billet = NULL;
    SET @prix = NULL;

    BEGIN TRY
        /* 0. Paramètres (50000, pas journalisé) */
        IF @date_vente IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date de vente imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_vente > @maintenant
            THROW 50000, N'Date de vente dans le futur : refusée.', 1;
        SET @date_vente = ISNULL(@date_vente, @maintenant);

        IF NULLIF(LTRIM(RTRIM(@nom)), N'') IS NULL OR NULLIF(LTRIM(RTRIM(@telephone)), '') IS NULL
            THROW 50000, N'Passager : le nom et le téléphone sont obligatoires.', 1;
        IF @canal_vente IS NULL OR @canal_vente NOT IN ('GUICHET', 'WEB', 'ANDROID')
            THROW 50000, N'Canal de vente inconnu (GUICHET, WEB ou ANDROID).', 1;
        IF @canal_vente = 'GUICHET' AND @id_agence_vente IS NULL
            THROW 50000, N'Vente au guichet : l''agence est obligatoire.', 1;

        BEGIN TRANSACTION;

        /* 1. Le départ, verrouillé jusqu'au COMMIT : personne ne le clôture
              pendant la vente */
        SELECT @id_ligne          = d.id_ligne,
               @statut_depart     = d.statut,
               @date_heure_depart = d.date_heure_depart,
               @nb_places         = c.nb_places,
               @nb_places_vip     = c.nb_places_vip
        FROM ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK)
        JOIN ref.CAR    AS c ON c.id_car = d.id_car
        WHERE d.id_depart = @id_depart;

        IF @id_ligne IS NULL
        BEGIN
            SET @motif = CONCAT(N'Vente refusée : le départ ', @id_depart, N' n''existe pas.');
            THROW 50001, @motif, 1;
        END;

        /* 2. RG04 : départ encore ouvert, et pas à moins de 15 min */
        IF @statut_depart <> 'PROGRAMME'
        BEGIN
            SET @motif = CONCAT(N'Vente refusée : le départ ', @id_depart, N' est ', @statut_depart, N'.');
            THROW 50001, @motif, 1;
        END;

        IF @date_vente >= DATEADD(MINUTE, -@fermeture_min, @date_heure_depart)
        BEGIN
            SET @motif = CONCAT(N'Vente fermée : le départ ', @id_depart, N' part le ',
                                FORMAT(@date_heure_depart, 'dd/MM/yyyy HH:mm'),
                                N', la vente ferme ', @fermeture_min, N' min avant.');
            THROW 50001, @motif, 1;
        END;

        /* 3. RG02 : le siège existe dans ce car et il est libre */
        IF @num_siege IS NULL OR @num_siege < 1 OR @num_siege > @nb_places
        BEGIN
            SET @motif = CONCAT(N'Siège ', @num_siege, N' inexistant : le car a ', @nb_places, N' places.');
            THROW 50002, @motif, 1;
        END;

        IF EXISTS (SELECT 1 FROM ops.BILLET WITH (UPDLOCK, HOLDLOCK)
                   WHERE id_depart = @id_depart AND num_siege = @num_siege AND statut <> 'ANNULE')
        BEGIN
            SET @motif = CONCAT(N'Siège ', @num_siege, N' déjà vendu sur le départ ', @id_depart, N'.');
            THROW 50002, @motif, 1;
        END;

        /* 4. RG03 : la classe vient du siège, le prix de la grille du jour
              du départ */
        SET @classe = CASE WHEN @num_siege <= @nb_places_vip THEN 'VIP' ELSE 'CLASSIQUE' END;
        SET @prix = metier.fn_prix_billet(@id_ligne, @classe, @date_heure_depart);

        IF @prix IS NULL
        BEGIN
            SET @motif = CONCAT(N'Vente refusée : aucun tarif ', @classe, N' en vigueur le ',
                                FORMAT(@date_heure_depart, 'dd/MM/yyyy'), N' pour la ligne ', @id_ligne, N'.');
            THROW 50001, @motif, 1;
        END;

        /* 5. Le passager : réutilisé s'il est déjà connu (même nom, même
              téléphone), sinon créé */
        SELECT TOP (1) @id_passager = id_passager
        FROM ops.PASSAGER
        WHERE telephone = @telephone AND nom = @nom
        ORDER BY id_passager;

        IF @id_passager IS NULL
        BEGIN
            INSERT INTO ops.PASSAGER (nom, prenom, telephone)
            VALUES (@nom, @prenom, @telephone);
            SET @id_passager = SCOPE_IDENTITY();
        END;

        /* 6. Numéro du billet : B + départ + siège + rang de vente du siège.
              Exemple : B000123-14-1, puis B000123-14-2 si le siège est revendu
              après une annulation. Unique grâce aux verrous pris plus haut. */
        SELECT @rang = COUNT(*) + 1
        FROM ops.BILLET
        WHERE id_depart = @id_depart AND num_siege = @num_siege;

        SET @num_billet = CONCAT('B', FORMAT(@id_depart, '000000'), '-',
                                 FORMAT(@num_siege, '00'), '-', @rang);

        /* 7. Le billet, puis son encaissement : tout ou rien */
        INSERT INTO ops.BILLET (num_billet, id_depart, id_passager, num_siege, classe, prix,
                                canal_vente, id_agence_vente, date_vente)
        VALUES (@num_billet, @id_depart, @id_passager, @num_siege, @classe, @prix,
                @canal_vente, @id_agence_vente, @date_vente);

        SET @id_billet = SCOPE_IDENTITY();

        INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement,
                                      id_billet, date_encaissement)
        VALUES (CASE WHEN @canal_vente = 'GUICHET' THEN @id_agence_vente END,
                'VENTE_BILLET', @prix, @mode_paiement, @id_billet, @date_vente);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @id_billet = NULL;
        SET @num_billet = NULL;
        SET @prix = NULL;

        -- RG10 : trace du refus, après le ROLLBACK pour qu'elle reste
        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_vendre_billet',
                    CONCAT(N'depart=', @id_depart, N';siege=', @num_siege), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_annuler_billet
   Règles  : RG05 - remboursement de 80 % (plus de 24 h avant le départ),
                    50 % (de 2 h à 24 h) ou 0 % (moins de 2 h), calculé
                    par metier.fn_montant_rembourse ;
             RG11 - un billet ne se corrige pas : on l'annule, et son siège
                    redevient libre pour une nouvelle vente ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Test    : T05 (annulations à 30 h, 10 h, 1 h -> 80 %, 50 %, 0 %)
   Entrées : numéro du billet ; agence qui rembourse (vide = agence de
             vente du billet, vide aussi pour le web et Android) ; mode
             de paiement du remboursement.
             @date_annulation : vide = maintenant. Une autre date (passée)
             n'est acceptée que d'un db_owner, pour le jeu d'essai.
   Sortie  : @montant_rembourse
   Erreurs : 50008 (billet inconnu, déjà annulé, embarqué ou absent ;
                    départ clos, annulé ou déjà parti),
             50000 (paramètre invalide, non journalisé)
   Encaissement : une ligne REMBOURSEMENT au montant négatif (H12),
                  seulement si le remboursement n'est pas nul.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_annuler_billet
    @num_billet         VARCHAR(20),
    @id_agence          INT           = NULL,
    @mode_paiement      VARCHAR(15)   = 'ESPECES',
    @date_annulation    DATETIME2(0)  = NULL,
    @montant_rembourse  INT           = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @maintenant         DATETIME2(0) = SYSDATETIME();
    DECLARE @id_billet          INT;
    DECLARE @statut_billet      VARCHAR(10);
    DECLARE @prix               INT;
    DECLARE @date_vente         DATETIME2(0);
    DECLARE @canal_vente        VARCHAR(10);
    DECLARE @id_agence_vente    INT;
    DECLARE @statut_depart      VARCHAR(10);
    DECLARE @date_heure_depart  DATETIME2(0);
    DECLARE @motif              NVARCHAR(400);

    SET @montant_rembourse = NULL;

    BEGIN TRY
        /* 0. Paramètres (50000, pas journalisé) */
        IF @date_annulation IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date d''annulation imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_annulation > @maintenant
            THROW 50000, N'Date d''annulation dans le futur : refusée.', 1;
        SET @date_annulation = ISNULL(@date_annulation, @maintenant);

        BEGIN TRANSACTION;

        /* 1. Le billet et son départ, verrouillés jusqu'au COMMIT : deux
              guichets ne peuvent pas rembourser deux fois le même billet */
        SELECT @id_billet         = b.id_billet,
               @statut_billet     = b.statut,
               @prix              = b.prix,
               @date_vente        = b.date_vente,
               @canal_vente       = b.canal_vente,
               @id_agence_vente   = b.id_agence_vente,
               @statut_depart     = d.statut,
               @date_heure_depart = d.date_heure_depart
        FROM ops.BILLET AS b WITH (UPDLOCK, HOLDLOCK)
        JOIN ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK) ON d.id_depart = b.id_depart
        WHERE b.num_billet = @num_billet;

        IF @id_billet IS NULL
        BEGIN
            SET @motif = CONCAT(N'Annulation refusée : le billet ', @num_billet, N' n''existe pas.');
            THROW 50008, @motif, 1;
        END;

        /* 2. Seul un billet VALIDE s'annule, avant le départ */
        IF @statut_billet <> 'VALIDE'
        BEGIN
            SET @motif = CONCAT(N'Annulation refusée : le billet ', @num_billet, N' est ', @statut_billet, N'.');
            THROW 50008, @motif, 1;
        END;

        IF @statut_depart <> 'PROGRAMME'
        BEGIN
            SET @motif = CONCAT(N'Annulation refusée : le départ du billet ', @num_billet, N' est ', @statut_depart, N'.');
            THROW 50008, @motif, 1;
        END;

        IF @date_annulation >= @date_heure_depart
        BEGIN
            SET @motif = CONCAT(N'Annulation refusée : le départ du billet ', @num_billet, N' a eu lieu le ',
                                FORMAT(@date_heure_depart, 'dd/MM/yyyy HH:mm'), N'.');
            THROW 50008, @motif, 1;
        END;

        IF @date_annulation < @date_vente
            THROW 50000, N'Date d''annulation antérieure à la vente du billet : refusée.', 1;

        /* 3. RG05 : le montant vient de la fonction, jamais du guichet */
        SET @montant_rembourse = metier.fn_montant_rembourse(@prix, @date_heure_depart, @date_annulation);

        /* 4. Le billet passe à ANNULE : son siège redevient libre (RG02).
              La marque de session autorise cette seule modification auprès
              de ops.trg_billet_immuable (RG11, script 07). */
        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = 1;

        UPDATE ops.BILLET
        SET statut            = 'ANNULE',
            date_annulation   = @date_annulation,
            montant_rembourse = @montant_rembourse
        WHERE id_billet = @id_billet;

        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = NULL;

        /* 5. La sortie de caisse, en négatif (H12), si on rend de l'argent */
        IF @montant_rembourse > 0
            INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement,
                                          id_billet, date_encaissement)
            VALUES (CASE WHEN @canal_vente = 'GUICHET' THEN ISNULL(@id_agence, @id_agence_vente) ELSE @id_agence END,
                    'REMBOURSEMENT', -@montant_rembourse, @mode_paiement, @id_billet, @date_annulation);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @montant_rembourse = NULL;
        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = NULL;

        -- RG10 : trace du refus, après le ROLLBACK pour qu'elle reste
        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_annuler_billet',
                    CONCAT(N'billet=', @num_billet), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO
