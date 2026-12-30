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

/* ---------------------------------------------------------------------
   metier.seq_num_colis : numéros des colis (C0000001, C0000002...),
   partagée avec le jeu d'essai
   --------------------------------------------------------------------- */
IF OBJECT_ID(N'metier.seq_num_colis', N'SO') IS NULL
    CREATE SEQUENCE metier.seq_num_colis AS INT START WITH 1 INCREMENT BY 1;
GO

/* ---------------------------------------------------------------------
   metier.p_enregistrer_colis
   Règles  : RG06 - prix = forfait de la tranche de poids + 2 % de la valeur
                    déclarée (metier.fn_tarif_colis) ; 50 kg au maximum ;
             RG07 - la ligne dessert l'agence de dépôt et la destination ;
                    la destination a une agence, où le colis sera retiré ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Test    : T07 (colis pour une ville non desservie -> 50004)
   Entrées : agence de dépôt, ligne, ville de destination, expéditeur et
             destinataire (nom, téléphone), poids, valeur déclarée, mode de
             paiement. @date_enregistrement : vide = maintenant, une date
             passée seulement pour un db_owner (jeu d'essai et tests).
   Sorties : @id_colis, @num_colis, @code_retrait (remis au destinataire),
             @montant
   Erreurs : 50004 (colis refusé), 50000 (paramètre invalide)
   Encaissement : une ligne COLIS à l'agence de dépôt.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_enregistrer_colis
    @id_agence_depot         INT,
    @id_ligne                INT,
    @id_ville_destination    INT,
    @expediteur_nom          NVARCHAR(80),
    @expediteur_telephone    VARCHAR(20),
    @destinataire_nom        NVARCHAR(80),
    @destinataire_telephone  VARCHAR(20),
    @poids_kg                DECIMAL(5,2),
    @valeur_declaree         INT           = 0,
    @mode_paiement           VARCHAR(15)   = 'ESPECES',
    @date_enregistrement     DATETIME2(0)  = NULL,
    @id_colis                INT           = NULL OUTPUT,
    @num_colis               VARCHAR(20)   = NULL OUTPUT,
    @code_retrait            VARCHAR(10)   = NULL OUTPUT,
    @montant                 INT           = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @maintenant    DATETIME2(0) = SYSDATETIME();
    DECLARE @id_ville_depot INT;
    DECLARE @motif         NVARCHAR(400);

    SET @id_colis = NULL; SET @num_colis = NULL; SET @code_retrait = NULL; SET @montant = NULL;

    BEGIN TRY
        /* 0. Paramètres (50000, pas journalisé) */
        IF @date_enregistrement IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date d''enregistrement imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_enregistrement > @maintenant
            THROW 50000, N'Date d''enregistrement dans le futur : refusée.', 1;
        SET @date_enregistrement = ISNULL(@date_enregistrement, @maintenant);

        IF NULLIF(LTRIM(RTRIM(@expediteur_nom)), N'') IS NULL OR NULLIF(LTRIM(RTRIM(@expediteur_telephone)), '') IS NULL
           OR NULLIF(LTRIM(RTRIM(@destinataire_nom)), N'') IS NULL OR NULLIF(LTRIM(RTRIM(@destinataire_telephone)), '') IS NULL
            THROW 50000, N'Colis : le nom et le téléphone de l''expéditeur et du destinataire sont obligatoires.', 1;
        IF @valeur_declaree IS NULL OR @valeur_declaree < 0
            THROW 50000, N'Colis : la valeur déclarée est positive ou nulle.', 1;

        SET @id_ville_depot = (SELECT id_ville FROM ref.AGENCE WHERE id_agence = @id_agence_depot);
        IF @id_ville_depot IS NULL
            THROW 50000, N'Colis : agence de dépôt inconnue.', 1;

        BEGIN TRANSACTION;

        /* 1. RG06 : 50 kg au maximum */
        IF @poids_kg IS NULL OR @poids_kg <= 0 OR @poids_kg > 50
        BEGIN
            SET @motif = CONCAT(N'Colis refusé : ', @poids_kg, N' kg (de 0 à 50 kg).');
            THROW 50004, @motif, 1;
        END;

        /* 2. RG07 : la ligne est active et dessert le dépôt et la destination */
        IF NOT EXISTS (SELECT 1 FROM ref.LIGNE WHERE id_ligne = @id_ligne AND active = 1)
        BEGIN
            SET @motif = CONCAT(N'Colis refusé : la ligne ', @id_ligne, N' est inconnue ou fermée.');
            THROW 50004, @motif, 1;
        END;

        IF @id_ville_destination = @id_ville_depot
           OR NOT EXISTS (SELECT 1 FROM ref.ARRET WHERE id_ligne = @id_ligne AND id_ville = @id_ville_depot)
           OR NOT EXISTS (SELECT 1 FROM ref.ARRET WHERE id_ligne = @id_ligne AND id_ville = @id_ville_destination)
        BEGIN
            SET @motif = CONCAT(N'Colis refusé : la ligne ', (SELECT code_ligne FROM ref.LIGNE WHERE id_ligne = @id_ligne),
                                N' ne relie pas ', (SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_depot),
                                N' à ', ISNULL((SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_destination), N'cette ville'), N'.');
            THROW 50004, @motif, 1;
        END;

        IF NOT EXISTS (SELECT 1 FROM ref.AGENCE WHERE id_ville = @id_ville_destination)
        BEGIN
            SET @motif = CONCAT(N'Colis refusé : pas d''agence de retrait à ',
                                (SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_destination), N'.');
            THROW 50004, @motif, 1;
        END;

        /* 3. RG06 : le prix vient de la fonction, grille du jour du dépôt */
        SET @montant = metier.fn_tarif_colis(@id_ligne, @poids_kg, @valeur_declaree, CAST(@date_enregistrement AS DATE));
        IF @montant IS NULL
        BEGIN
            SET @motif = CONCAT(N'Colis refusé : aucun tarif colis en vigueur le ',
                                FORMAT(@date_enregistrement, 'dd/MM/yyyy'), N' sur cette ligne.');
            THROW 50004, @motif, 1;
        END;

        /* 4. Numéro et code de retrait (6 chiffres, remis au destinataire) */
        SET @num_colis = CONCAT('C', FORMAT(NEXT VALUE FOR metier.seq_num_colis, '0000000'));
        SET @code_retrait = RIGHT(CONCAT('000000', ABS(CHECKSUM(NEWID())) % 1000000), 6);

        INSERT INTO ops.COLIS (num_colis, code_retrait, id_agence_depot, id_ligne, id_ville_destination,
                               expediteur_nom, expediteur_telephone, destinataire_nom, destinataire_telephone,
                               poids_kg, valeur_declaree, montant, date_enregistrement)
        VALUES (@num_colis, @code_retrait, @id_agence_depot, @id_ligne, @id_ville_destination,
                @expediteur_nom, @expediteur_telephone, @destinataire_nom, @destinataire_telephone,
                @poids_kg, @valeur_declaree, @montant, @date_enregistrement);

        SET @id_colis = SCOPE_IDENTITY();

        INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement, id_colis, date_encaissement)
        VALUES (@id_agence_depot, 'COLIS', @montant, @mode_paiement, @id_colis, @date_enregistrement);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @id_colis = NULL; SET @num_colis = NULL; SET @code_retrait = NULL; SET @montant = NULL;

        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_enregistrer_colis',
                    CONCAT(N'agence=', @id_agence_depot, N';ligne=', @id_ligne, N';dest=', @id_ville_destination),
                    ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_charger_colis
   Règles  : RG07 - un colis se charge sur un départ dont la ligne relie,
                    dans le sens du départ, sa ville de dépôt et sa
                    destination ; la soute du car n'est pas dépassée ;
             RG08 - seul un colis ENREGISTRE passe à CHARGE ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Entrées : numéro du colis, départ. @date_chargement : vide = maintenant
             (date passée : db_owner seulement).
   Erreurs : 50001 (départ inconnu, clos ou déjà parti), 50004 (le départ
             ne dessert pas la destination), 50005 (soute pleine),
             50007 (colis pas ENREGISTRE), 50000 (paramètre invalide)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_charger_colis
    @num_colis        VARCHAR(20),
    @id_depart        INT,
    @date_chargement  DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @maintenant        DATETIME2(0) = SYSDATETIME();
    DECLARE @id_colis          INT;
    DECLARE @statut_colis      VARCHAR(10);
    DECLARE @poids_kg          DECIMAL(5,2);
    DECLARE @id_ville_depot    INT;
    DECLARE @id_ville_dest     INT;
    DECLARE @id_ligne          INT;
    DECLARE @sens              VARCHAR(6);
    DECLARE @statut_depart     VARCHAR(10);
    DECLARE @date_heure_depart DATETIME2(0);
    DECLARE @soute_kg          DECIMAL(7,2);
    DECLARE @charge_kg         DECIMAL(9,2);
    DECLARE @ordre_depot       TINYINT;
    DECLARE @ordre_dest        TINYINT;
    DECLARE @motif             NVARCHAR(400);

    BEGIN TRY
        IF @date_chargement IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date de chargement imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_chargement > @maintenant
            THROW 50000, N'Date de chargement dans le futur : refusée.', 1;
        SET @date_chargement = ISNULL(@date_chargement, @maintenant);

        BEGIN TRANSACTION;

        /* 1. Le colis, verrouillé */
        SELECT @id_colis       = c.id_colis,
               @statut_colis   = c.statut,
               @poids_kg       = c.poids_kg,
               @id_ville_depot = a.id_ville,
               @id_ville_dest  = c.id_ville_destination
        FROM ops.COLIS AS c WITH (UPDLOCK, HOLDLOCK)
        JOIN ref.AGENCE AS a ON a.id_agence = c.id_agence_depot
        WHERE c.num_colis = @num_colis;

        IF @id_colis IS NULL
        BEGIN
            SET @motif = CONCAT(N'Chargement refusé : le colis ', @num_colis, N' n''existe pas.');
            THROW 50004, @motif, 1;
        END;

        IF @statut_colis <> 'ENREGISTRE'
        BEGIN
            SET @motif = CONCAT(N'Chargement refusé : le colis ', @num_colis, N' est ', @statut_colis, N'.');
            THROW 50007, @motif, 1;
        END;

        /* 2. Le départ, verrouillé : ouvert et pas encore parti */
        SELECT @id_ligne          = d.id_ligne,
               @sens              = d.sens,
               @statut_depart     = d.statut,
               @date_heure_depart = d.date_heure_depart,
               @soute_kg          = c.capacite_soute_kg
        FROM ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK)
        JOIN ref.CAR    AS c ON c.id_car = d.id_car
        WHERE d.id_depart = @id_depart;

        IF @id_ligne IS NULL OR @statut_depart <> 'PROGRAMME' OR @date_chargement >= @date_heure_depart
        BEGIN
            SET @motif = CONCAT(N'Chargement refusé : le départ ', @id_depart, N' est inconnu, clos ou déjà parti.');
            THROW 50001, @motif, 1;
        END;

        /* 3. RG07 : la ligne relie le dépôt à la destination, dans le sens du départ */
        SET @ordre_depot = (SELECT ordre FROM ref.ARRET WHERE id_ligne = @id_ligne AND id_ville = @id_ville_depot);
        SET @ordre_dest  = (SELECT ordre FROM ref.ARRET WHERE id_ligne = @id_ligne AND id_ville = @id_ville_dest);

        IF @ordre_depot IS NULL OR @ordre_dest IS NULL
           OR (@sens = 'ALLER'  AND @ordre_dest <= @ordre_depot)
           OR (@sens = 'RETOUR' AND @ordre_dest >= @ordre_depot)
        BEGIN
            SET @motif = CONCAT(N'Chargement refusé : le départ ', @id_depart, N' (', @sens,
                                N') ne va pas de ', (SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_depot),
                                N' à ', (SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_dest), N'.');
            THROW 50004, @motif, 1;
        END;

        /* 4. RG07 : la soute n'est pas dépassée */
        SET @charge_kg = ISNULL((SELECT SUM(poids_kg) FROM ops.COLIS WITH (UPDLOCK, HOLDLOCK)
                                 WHERE id_depart = @id_depart), 0);

        IF @charge_kg + @poids_kg > @soute_kg
        BEGIN
            SET @motif = CONCAT(N'Soute pleine : ', @charge_kg, N' kg déjà chargés + ', @poids_kg,
                                N' kg > ', @soute_kg, N' kg sur le départ ', @id_depart, N'.');
            THROW 50005, @motif, 1;
        END;

        /* 5. Le colis passe à CHARGE (marque de session pour trg_statut_colis) */
        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = 1;

        UPDATE ops.COLIS
        SET statut = 'CHARGE', id_depart = @id_depart, date_chargement = @date_chargement
        WHERE id_colis = @id_colis;

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_charger_colis',
                    CONCAT(N'colis=', @num_colis, N';depart=', @id_depart), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_retirer_colis
   Règles  : RG09 - retrait avec le code remis au destinataire, à une agence
                    de la ville de destination ; magasinage de 200 FCFA par
                    jour après 5 jours (metier.fn_frais_magasinage) ;
             RG08 - seul un colis ARRIVE passe à RETIRE ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Test    : T09 (retrait à J+9 -> 800 FCFA de magasinage)
   Entrées : numéro du colis, code de retrait, agence de retrait, mode de
             paiement. @date_retrait : vide = maintenant (date passée :
             db_owner seulement).
   Sortie  : @frais_magasinage
   Erreurs : 50006 (retrait refusé), 50000 (paramètre invalide)
   Encaissement : une ligne MAGASINAGE à l'agence de retrait si les frais
                  ne sont pas nuls.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_retirer_colis
    @num_colis          VARCHAR(20),
    @code_retrait       VARCHAR(10),
    @id_agence_retrait  INT,
    @mode_paiement      VARCHAR(15)  = 'ESPECES',
    @date_retrait       DATETIME2(0) = NULL,
    @frais_magasinage   INT          = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @maintenant      DATETIME2(0) = SYSDATETIME();
    DECLARE @id_colis        INT;
    DECLARE @statut_colis    VARCHAR(10);
    DECLARE @code_attendu    VARCHAR(10);
    DECLARE @id_ville_dest   INT;
    DECLARE @date_arrivee    DATETIME2(0);
    DECLARE @motif           NVARCHAR(400);

    SET @frais_magasinage = NULL;

    BEGIN TRY
        IF @date_retrait IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date de retrait imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_retrait > @maintenant
            THROW 50000, N'Date de retrait dans le futur : refusée.', 1;
        SET @date_retrait = ISNULL(@date_retrait, @maintenant);

        BEGIN TRANSACTION;

        SELECT @id_colis      = id_colis,
               @statut_colis  = statut,
               @code_attendu  = code_retrait,
               @id_ville_dest = id_ville_destination,
               @date_arrivee  = date_arrivee
        FROM ops.COLIS WITH (UPDLOCK, HOLDLOCK)
        WHERE num_colis = @num_colis;

        IF @id_colis IS NULL
        BEGIN
            SET @motif = CONCAT(N'Retrait refusé : le colis ', @num_colis, N' n''existe pas.');
            THROW 50006, @motif, 1;
        END;

        IF @statut_colis <> 'ARRIVE'
        BEGIN
            SET @motif = CONCAT(N'Retrait refusé : le colis ', @num_colis, N' est ', @statut_colis, N'.');
            THROW 50006, @motif, 1;
        END;

        IF ISNULL(@code_retrait, '') <> @code_attendu
        BEGIN
            SET @motif = CONCAT(N'Retrait refusé : code de retrait faux pour le colis ', @num_colis, N'.');
            THROW 50006, @motif, 1;
        END;

        IF NOT EXISTS (SELECT 1 FROM ref.AGENCE WHERE id_agence = @id_agence_retrait AND id_ville = @id_ville_dest)
        BEGIN
            SET @motif = CONCAT(N'Retrait refusé : le colis ', @num_colis, N' se retire à ',
                                (SELECT nom_ville FROM ref.VILLE WHERE id_ville = @id_ville_dest), N'.');
            THROW 50006, @motif, 1;
        END;

        IF @date_retrait < @date_arrivee
        BEGIN
            SET @motif = CONCAT(N'Retrait refusé : le colis ', @num_colis, N' arrive le ',
                                FORMAT(@date_arrivee, 'dd/MM/yyyy HH:mm'), N'.');
            THROW 50006, @motif, 1;
        END;

        /* RG09 : les frais viennent de la fonction */
        SET @frais_magasinage = metier.fn_frais_magasinage(CAST(@date_arrivee AS DATE), CAST(@date_retrait AS DATE));

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = 1;

        UPDATE ops.COLIS
        SET statut = 'RETIRE', date_retrait = @date_retrait,
            id_agence_retrait = @id_agence_retrait, frais_magasinage = @frais_magasinage
        WHERE id_colis = @id_colis;

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        IF @frais_magasinage > 0
            INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement, id_colis, date_encaissement)
            VALUES (@id_agence_retrait, 'MAGASINAGE', @frais_magasinage, @mode_paiement, @id_colis, @date_retrait);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @frais_magasinage = NULL;
        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_retirer_colis', CONCAT(N'colis=', @num_colis), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_cloturer_depart
   Règles  : RG12 - clôture du départ : les billets VALIDE deviennent
                    EMBARQUE, sauf les sièges déclarés absents (ABSENT) ;
                    le manifeste est figé (une seule fois par départ) avec
                    le remplissage calculé ; le départ passe à CLOTURE ;
                    les colis chargés passent à ARRIVE à l'heure d'arrivée
                    prévue (H19) ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Entrées : départ ; sièges absents, séparés par des virgules ('3,17') ;
             @date_cloture : vide = maintenant (date passée : db_owner).
   Sortie  : @taux_remplissage (en %)
   Erreurs : 50001 (départ inconnu, déjà clos ou annulé, ou vente encore
             ouverte), 50000 (siège absent sans billet valide)
   Remplissage = billets vendus non annulés (embarqués + absents) / places.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_cloturer_depart
    @id_depart         INT,
    @sieges_absents    VARCHAR(500)  = NULL,
    @date_cloture      DATETIME2(0)  = NULL,
    @taux_remplissage  DECIMAL(5,2)  = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @maintenant        DATETIME2(0) = SYSDATETIME();
    DECLARE @statut_depart     VARCHAR(10);
    DECLARE @date_heure_depart DATETIME2(0);
    DECLARE @date_arrivee      DATETIME2(0);
    DECLARE @nb_places         SMALLINT;
    DECLARE @motif             NVARCHAR(400);
    DECLARE @absents TABLE (num_siege SMALLINT PRIMARY KEY);

    SET @taux_remplissage = NULL;

    BEGIN TRY
        IF @date_cloture IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
            THROW 50000, N'Date de clôture imposée : réservée au jeu d''essai et aux tests (db_owner).', 1;
        IF @date_cloture > @maintenant
            THROW 50000, N'Date de clôture dans le futur : refusée.', 1;
        SET @date_cloture = ISNULL(@date_cloture, @maintenant);

        INSERT INTO @absents (num_siege)
        SELECT DISTINCT TRY_CAST(LTRIM(RTRIM(value)) AS SMALLINT)
        FROM STRING_SPLIT(ISNULL(@sieges_absents, ''), ',')
        WHERE LTRIM(RTRIM(value)) <> '';

        IF EXISTS (SELECT 1 FROM @absents WHERE num_siege IS NULL)
            THROW 50000, N'Sièges absents : une liste de numéros séparés par des virgules.', 1;

        BEGIN TRANSACTION;

        SELECT @statut_depart     = d.statut,
               @date_heure_depart = d.date_heure_depart,
               @date_arrivee      = d.date_heure_arrivee_prevue,
               @nb_places         = c.nb_places
        FROM ops.DEPART AS d WITH (UPDLOCK, HOLDLOCK)
        JOIN ref.CAR    AS c ON c.id_car = d.id_car
        WHERE d.id_depart = @id_depart;

        IF @statut_depart IS NULL OR @statut_depart <> 'PROGRAMME'
        BEGIN
            SET @motif = CONCAT(N'Clôture refusée : le départ ', @id_depart, N' est ', ISNULL(@statut_depart, N'inconnu'), N'.');
            THROW 50001, @motif, 1;
        END;

        IF @date_cloture < DATEADD(MINUTE, -15, @date_heure_depart)
        BEGIN
            SET @motif = CONCAT(N'Clôture refusée : la vente du départ ', @id_depart, N' est ouverte jusqu''à ',
                                FORMAT(DATEADD(MINUTE, -15, @date_heure_depart), 'dd/MM/yyyy HH:mm'), N'.');
            THROW 50001, @motif, 1;
        END;

        IF EXISTS (SELECT 1 FROM @absents AS a
                   WHERE NOT EXISTS (SELECT 1 FROM ops.BILLET AS b
                                     WHERE b.id_depart = @id_depart AND b.num_siege = a.num_siege AND b.statut = 'VALIDE'))
            THROW 50000, N'Sièges absents : chaque siège déclaré absent doit avoir un billet valide sur ce départ.', 1;

        /* 1. Billets : EMBARQUE ou ABSENT (autorisé par trg_billet_immuable) */
        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = 1;

        UPDATE b
        SET b.statut = CASE WHEN a.num_siege IS NULL THEN 'EMBARQUE' ELSE 'ABSENT' END
        FROM ops.BILLET AS b
        LEFT JOIN @absents AS a ON a.num_siege = b.num_siege
        WHERE b.id_depart = @id_depart AND b.statut = 'VALIDE';

        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = NULL;

        /* 2. Colis chargés : ARRIVE à l'heure d'arrivée prévue (H19) */
        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = 1;

        UPDATE ops.COLIS
        SET statut = 'ARRIVE', date_arrivee = @date_arrivee
        WHERE id_depart = @id_depart AND statut = 'CHARGE';

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        /* 3. Manifeste figé, remplissage calculé */
        INSERT INTO ops.MANIFESTE (id_depart, date_generation, nb_places, nb_billets_valides, nb_absents,
                                   nb_colis, poids_colis_kg, recette_billets, recette_colis, taux_remplissage)
        SELECT @id_depart, @date_cloture, @nb_places,
               (SELECT COUNT(*) FROM ops.BILLET WHERE id_depart = @id_depart AND statut = 'EMBARQUE'),
               (SELECT COUNT(*) FROM ops.BILLET WHERE id_depart = @id_depart AND statut = 'ABSENT'),
               (SELECT COUNT(*) FROM ops.COLIS WHERE id_depart = @id_depart),
               ISNULL((SELECT SUM(poids_kg) FROM ops.COLIS WHERE id_depart = @id_depart), 0),
               ISNULL((SELECT SUM(prix) FROM ops.BILLET WHERE id_depart = @id_depart AND statut IN ('EMBARQUE', 'ABSENT')), 0),
               ISNULL((SELECT SUM(montant) FROM ops.COLIS WHERE id_depart = @id_depart), 0),
               CAST(100.0 * (SELECT COUNT(*) FROM ops.BILLET WHERE id_depart = @id_depart AND statut IN ('EMBARQUE', 'ABSENT'))
                    / @nb_places AS DECIMAL(5,2));

        SET @taux_remplissage = (SELECT taux_remplissage FROM ops.MANIFESTE WHERE id_depart = @id_depart);

        /* 4. Le départ est clos */
        UPDATE ops.DEPART
        SET statut = 'CLOTURE', date_cloture = @date_cloture
        WHERE id_depart = @id_depart;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @taux_remplissage = NULL;
        EXEC sys.sp_set_session_context @key = N'metier.billet', @value = NULL;
        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_cloturer_depart', CONCAT(N'depart=', @id_depart), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_arreter_caisse
   Règles  : RG15 - arrêté de caisse par agence et par jour : montant
                    théorique = somme des encaissements en espèces du jour
                    à cette agence (ventes, colis, magasinage, moins les
                    remboursements) ; écart = compté - théorique ; un écart
                    de plus de 5 000 FCFA (en plus ou en moins) ouvre une
                    alerte ECART ;
             RG10 - refus : ROLLBACK puis journalisation avec motif.
   Entrées : agence, jour, espèces comptées
   Sorties : @montant_theorique, @ecart
   Erreurs : 50007 (caisse déjà arrêtée ce jour), 50000 (paramètre invalide)
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_arreter_caisse
    @id_agence          INT,
    @date_caisse        DATE,
    @montant_compte     INT,
    @montant_theorique  INT = NULL OUTPUT,
    @ecart              INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @seuil_ecart INT = 5000;      -- RG15
    DECLARE @id_arrete   INT;
    DECLARE @motif       NVARCHAR(400);

    SET @montant_theorique = NULL; SET @ecart = NULL;

    BEGIN TRY
        IF NOT EXISTS (SELECT 1 FROM ref.AGENCE WHERE id_agence = @id_agence)
            THROW 50000, N'Arrêté de caisse : agence inconnue.', 1;
        IF @date_caisse IS NULL OR @date_caisse > CAST(SYSDATETIME() AS DATE)
            THROW 50000, N'Arrêté de caisse : jour vide ou dans le futur.', 1;
        IF @montant_compte IS NULL OR @montant_compte < 0
            THROW 50000, N'Arrêté de caisse : le montant compté est positif ou nul.', 1;

        BEGIN TRANSACTION;

        IF EXISTS (SELECT 1 FROM ops.ARRETE_CAISSE WITH (UPDLOCK, HOLDLOCK)
                   WHERE id_agence = @id_agence AND date_caisse = @date_caisse)
        BEGIN
            SET @motif = CONCAT(N'Arrêté refusé : la caisse de l''agence ', @id_agence, N' est déjà arrêtée pour le ',
                                FORMAT(@date_caisse, 'dd/MM/yyyy'), N'.');
            THROW 50007, @motif, 1;
        END;

        SET @montant_theorique = ISNULL((SELECT SUM(montant) FROM ops.ENCAISSEMENT WITH (UPDLOCK, HOLDLOCK)
                                         WHERE id_agence = @id_agence AND mode_paiement = 'ESPECES'
                                           AND id_arrete IS NULL
                                           AND date_encaissement >= @date_caisse
                                           AND date_encaissement <  DATEADD(DAY, 1, @date_caisse)), 0);

        INSERT INTO ops.ARRETE_CAISSE (id_agence, date_caisse, montant_theorique, montant_compte)
        VALUES (@id_agence, @date_caisse, @montant_theorique, @montant_compte);

        SET @id_arrete = SCOPE_IDENTITY();
        SET @ecart = @montant_compte - @montant_theorique;

        UPDATE ops.ENCAISSEMENT
        SET id_arrete = @id_arrete
        WHERE id_agence = @id_agence AND mode_paiement = 'ESPECES' AND id_arrete IS NULL
          AND date_encaissement >= @date_caisse AND date_encaissement < DATEADD(DAY, 1, @date_caisse);

        IF ABS(@ecart) > @seuil_ecart
            INSERT INTO ops.ALERTE (type_alerte, message, id_arrete, id_agence)
            VALUES ('ECART', CONCAT(N'Écart de caisse de ', FORMAT(@ecart, 'N0', 'fr-FR'), N' FCFA le ',
                                    FORMAT(@date_caisse, 'dd/MM/yyyy'), N' (théorique ',
                                    FORMAT(@montant_theorique, 'N0', 'fr-FR'), N', compté ',
                                    FORMAT(@montant_compte, 'N0', 'fr-FR'), N').'),
                    @id_arrete, @id_agence);

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;

        SET @montant_theorique = NULL; SET @ecart = NULL;

        IF ERROR_NUMBER() BETWEEN 50001 AND 50009
            INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, code_erreur, motif)
            VALUES ('REJET', N'metier.p_arreter_caisse',
                    CONCAT(N'agence=', @id_agence, N';jour=', FORMAT(@date_caisse, 'yyyy-MM-dd')), ERROR_NUMBER(), ERROR_MESSAGE());

        THROW;
    END CATCH;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_surveiller_departs  (travail planifié toutes les 30 min)
   Règle   : RG13 - à H-2, un départ rempli à moins de 30 % ouvre une
                    alerte REMPLISSAGE_FAIBLE ; un départ complet avant H-2
                    ouvre une alerte DEPART_COMPLET et reçoit un départ
                    supplémentaire à la même heure, sur un car et avec un
                    chauffeur libres (metier.p_programmer_depart) ;
                    chaque alerte n'est ouverte qu'une fois par départ.
   Entrée  : @maintenant : vide = maintenant (autre date : db_owner, tests)
   Sorties : @nb_alertes, @nb_supplementaires
   Pas de transaction englobante : chaque départ est traité seul, un
   échec sur l'un n'empêche pas les autres.
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_surveiller_departs
    @maintenant          DATETIME2(0) = NULL,
    @nb_alertes          INT          = NULL OUTPUT,
    @nb_supplementaires  INT          = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @seuil_faible DECIMAL(5,2) = 30.0;     -- RG13
    DECLARE @id_depart INT, @id_ligne INT, @sens VARCHAR(6), @heure DATETIME2(0), @id_agence INT;
    DECLARE @id_car INT, @id_chauffeur INT, @fin DATETIME2(0), @id_nouveau INT, @texte NVARCHAR(300);

    IF @maintenant IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
        THROW 50000, N'Heure de surveillance imposée : réservée aux tests (db_owner).', 1;
    SET @maintenant = ISNULL(@maintenant, SYSDATETIME());
    SET @nb_alertes = 0; SET @nb_supplementaires = 0;

    /* 1. Remplissage faible à H-2 (départs des 2 prochaines heures) */
    INSERT INTO ops.ALERTE (type_alerte, message, id_depart, id_agence)
    SELECT 'REMPLISSAGE_FAIBLE',
           CONCAT(N'Départ ', d.id_depart, N' (', l.code_ligne, N', ', FORMAT(d.date_heure_depart, 'dd/MM HH:mm'),
                  N') rempli à ', FORMAT(100.0 * v.vendus / c.nb_places, 'N1', 'fr-FR'), N' % à H-2.'),
           d.id_depart,
           (SELECT TOP (1) a.id_agence FROM ref.AGENCE AS a
            WHERE a.id_ville = CASE WHEN d.sens = 'ALLER' THEN l.id_ville_depart ELSE l.id_ville_arrivee END)
    FROM ops.DEPART AS d
    JOIN ref.LIGNE  AS l ON l.id_ligne = d.id_ligne
    JOIN ref.CAR    AS c ON c.id_car = d.id_car
    CROSS APPLY (SELECT COUNT(*) AS vendus FROM ops.BILLET AS b
                 WHERE b.id_depart = d.id_depart AND b.statut <> 'ANNULE') AS v
    WHERE d.statut = 'PROGRAMME'
      AND d.date_heure_depart >  @maintenant
      AND d.date_heure_depart <= DATEADD(HOUR, 2, @maintenant)
      AND 100.0 * v.vendus / c.nb_places < @seuil_faible
      AND NOT EXISTS (SELECT 1 FROM ops.ALERTE AS x
                      WHERE x.id_depart = d.id_depart AND x.type_alerte = 'REMPLISSAGE_FAIBLE');

    SET @nb_alertes = @@ROWCOUNT;

    /* 2. Départs complets avant H-2 : alerte et départ supplémentaire */
    DECLARE complets CURSOR LOCAL FAST_FORWARD FOR
        SELECT d.id_depart, d.id_ligne, d.sens, d.date_heure_depart,
               (SELECT TOP (1) a.id_agence FROM ref.AGENCE AS a
                WHERE a.id_ville = CASE WHEN d.sens = 'ALLER' THEN l.id_ville_depart ELSE l.id_ville_arrivee END)
        FROM ops.DEPART AS d
        JOIN ref.LIGNE  AS l ON l.id_ligne = d.id_ligne
        WHERE d.statut = 'PROGRAMME'
          AND d.est_supplementaire = 0
          AND d.date_heure_depart > DATEADD(HOUR, 2, @maintenant)
          AND metier.fn_sieges_libres(d.id_depart, NULL) = 0
          AND NOT EXISTS (SELECT 1 FROM ops.ALERTE AS x
                          WHERE x.id_depart = d.id_depart AND x.type_alerte = 'DEPART_COMPLET');

    OPEN complets;
    FETCH NEXT FROM complets INTO @id_depart, @id_ligne, @sens, @heure, @id_agence;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @fin = DATEADD(MINUTE, (SELECT duree_prevue_min FROM ref.LIGNE WHERE id_ligne = @id_ligne), @heure);
        SET @id_car = NULL; SET @id_chauffeur = NULL; SET @id_nouveau = NULL;

        SELECT TOP (1) @id_car = c.id_car
        FROM ref.CAR AS c
        WHERE c.statut = 'DISPONIBLE'
          AND NOT EXISTS (SELECT 1 FROM ops.DEPART AS x
                          WHERE x.id_car = c.id_car AND x.statut <> 'ANNULE'
                            AND x.date_heure_depart < @fin AND x.date_heure_arrivee_prevue > @heure)
        ORDER BY c.nb_places DESC, c.id_car;

        SELECT TOP (1) @id_chauffeur = h.id_chauffeur
        FROM ref.CHAUFFEUR AS h
        WHERE h.actif = 1
          AND NOT EXISTS (SELECT 1 FROM ops.DEPART AS x
                          WHERE x.id_chauffeur = h.id_chauffeur AND x.statut <> 'ANNULE'
                            AND x.date_heure_depart < DATEADD(HOUR, 8, @fin)
                            AND DATEADD(HOUR, 8, x.date_heure_arrivee_prevue) > @heure)
        ORDER BY h.id_chauffeur;

        IF @id_car IS NOT NULL AND @id_chauffeur IS NOT NULL
        BEGIN TRY
            EXEC metier.p_programmer_depart @id_ligne = @id_ligne, @sens = @sens, @id_car = @id_car,
                 @id_chauffeur = @id_chauffeur, @date_heure_depart = @heure,
                 @id_depart_initial = @id_depart, @id_depart = @id_nouveau OUTPUT;
            SET @nb_supplementaires += 1;
        END TRY
        BEGIN CATCH
            SET @id_nouveau = NULL;
        END CATCH;

        SET @texte = CASE WHEN @id_nouveau IS NOT NULL
                          THEN CONCAT(N'Départ ', @id_depart, N' complet avant H-2 : départ supplémentaire ', @id_nouveau, N' programmé.')
                          ELSE CONCAT(N'Départ ', @id_depart, N' complet avant H-2 : aucun car ou chauffeur libre pour un départ supplémentaire.') END;

        INSERT INTO ops.ALERTE (type_alerte, message, id_depart, id_agence)
        VALUES ('DEPART_COMPLET', @texte, @id_depart, @id_agence);
        SET @nb_alertes += 1;

        FETCH NEXT FROM complets INTO @id_depart, @id_ligne, @sens, @heure, @id_agence;
    END;
    CLOSE complets;
    DEALLOCATE complets;
END;
GO

/* ---------------------------------------------------------------------
   metier.p_detecter_souffrance  (travail planifié chaque jour à 06 h 00)
   Règle   : RG14 - un colis ARRIVE et non retiré ouvre une alerte
                    COLIS_SOUFFRANCE à 30 jours ; à 60 jours, il passe à
                    RETOURNE (retour à l'expéditeur) avec une alerte
                    COLIS_RETOUR. Chaque alerte n'est ouverte qu'une fois.
   Entrées : @maintenant : vide = maintenant (autre date : db_owner, tests) ;
             @id_colis : vide = tous les colis ; sinon ce seul colis (tests,
             pour ne pas toucher aux autres colis en avançant la date)
   Sorties : @nb_souffrance, @nb_retours
   --------------------------------------------------------------------- */
CREATE OR ALTER PROCEDURE metier.p_detecter_souffrance
    @maintenant     DATETIME2(0) = NULL,
    @id_colis       INT          = NULL,
    @nb_souffrance  INT          = NULL OUTPUT,
    @nb_retours     INT          = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @jours_souffrance INT = 30, @jours_retour INT = 60;     -- RG14
    DECLARE @retours TABLE (id_colis INT PRIMARY KEY);

    IF @maintenant IS NOT NULL AND IS_ROLEMEMBER('db_owner') <> 1
        THROW 50000, N'Date de détection imposée : réservée aux tests (db_owner).', 1;
    SET @maintenant = ISNULL(@maintenant, SYSDATETIME());

    BEGIN TRY
        BEGIN TRANSACTION;

        /* 1. 60 jours : retour à l'expéditeur */
        INSERT INTO @retours (id_colis)
        SELECT id_colis FROM ops.COLIS WITH (UPDLOCK, HOLDLOCK)
        WHERE statut = 'ARRIVE' AND date_arrivee <= DATEADD(DAY, -@jours_retour, @maintenant)
          AND (@id_colis IS NULL OR id_colis = @id_colis);

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = 1;

        UPDATE c
        SET c.statut = 'RETOURNE', c.date_retour = @maintenant
        FROM ops.COLIS AS c
        JOIN @retours  AS r ON r.id_colis = c.id_colis;

        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;

        INSERT INTO ops.ALERTE (type_alerte, message, id_colis, id_agence)
        SELECT 'COLIS_RETOUR',
               CONCAT(N'Colis ', c.num_colis, N' non retiré depuis le ', FORMAT(c.date_arrivee, 'dd/MM/yyyy'),
                      N' : retourné à l''expéditeur.'),
               c.id_colis, c.id_agence_depot
        FROM ops.COLIS AS c
        JOIN @retours  AS r ON r.id_colis = c.id_colis;

        SET @nb_retours = @@ROWCOUNT;

        /* 2. 30 jours : colis en souffrance */
        INSERT INTO ops.ALERTE (type_alerte, message, id_colis, id_agence)
        SELECT 'COLIS_SOUFFRANCE',
               CONCAT(N'Colis ', c.num_colis, N' arrivé le ', FORMAT(c.date_arrivee, 'dd/MM/yyyy'),
                      N', non retiré depuis ', DATEDIFF(DAY, c.date_arrivee, @maintenant), N' jours.'),
               c.id_colis,
               (SELECT TOP (1) a.id_agence FROM ref.AGENCE AS a WHERE a.id_ville = c.id_ville_destination)
        FROM ops.COLIS AS c
        WHERE c.statut = 'ARRIVE'
          AND c.date_arrivee <= DATEADD(DAY, -@jours_souffrance, @maintenant)
          AND (@id_colis IS NULL OR c.id_colis = @id_colis)
          AND NOT EXISTS (SELECT 1 FROM ops.ALERTE AS x
                          WHERE x.id_colis = c.id_colis AND x.type_alerte = 'COLIS_SOUFFRANCE');

        SET @nb_souffrance = @@ROWCOUNT;

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0
            ROLLBACK TRANSACTION;
        EXEC sys.sp_set_session_context @key = N'metier.colis', @value = NULL;
        THROW;
    END CATCH;
END;
GO
