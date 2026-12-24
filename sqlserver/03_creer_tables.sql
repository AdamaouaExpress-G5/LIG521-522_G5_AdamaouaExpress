/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 03 : tables et contraintes d'intégrité (schémas ref et ops)
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L1 - Conception
   Prérequis : 01_creer_base.sql, 02_creer_schemas.sql
   ---------------------------------------------------------------------
   Conventions de nommage (proposition du Membre 1) :
     pk_<table>  clé primaire          fk_<table>_<cible>  clé étrangère
     uq_<table>_<colonnes>  unicité    ck_<table>_<règle>  contrôle
     df_<table>_<colonne>   défaut     ix_ / uqx_          index
   Montants en FCFA : INT (pas de centimes). Dates et heures : DATETIME2(0).
   Les règles qui portent sur plusieurs lignes ou plusieurs tables
   (chevauchement, repos, soute, ordre des statuts, immuabilité...) sont
   codées en L2 dans le schéma metier ; ce script pose seulement ce que
   le moteur peut garantir seul (clés, domaines, unicité, cohérence).
   Les hypothèses Hxx renvoient à docs/MCD_MLD_L1.md.
   ===================================================================== */
USE AdamaouaExpress;
GO

-- Options exigées par les index filtrés et les colonnes calculées (déjà actives dans SSMS).
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* =====================================================================
   SCHÉMA ref : RÉFÉRENTIELS
   ===================================================================== */

CREATE TABLE ref.VILLE (
    id_ville        INT IDENTITY(1,1) NOT NULL,
    nom_ville       NVARCHAR(60)      NOT NULL,
    region          NVARCHAR(40)      NULL,              -- H10
    CONSTRAINT pk_ville         PRIMARY KEY (id_ville),
    CONSTRAINT uq_ville_nom     UNIQUE (nom_ville)
);
GO

CREATE TABLE ref.AGENCE (
    id_agence       INT IDENTITY(1,1) NOT NULL,
    code_agence     VARCHAR(10)       NOT NULL,
    nom_agence      NVARCHAR(80)      NOT NULL,
    id_ville        INT               NOT NULL,
    adresse         NVARCHAR(150)     NULL,
    telephone       VARCHAR(20)       NULL,
    actif           BIT               NOT NULL CONSTRAINT df_agence_actif DEFAULT (1),
    CONSTRAINT pk_agence        PRIMARY KEY (id_agence),
    CONSTRAINT uq_agence_code   UNIQUE (code_agence),
    CONSTRAINT fk_agence_ville  FOREIGN KEY (id_ville) REFERENCES ref.VILLE (id_ville)
);
GO

/* Une ligne relie deux villes ; elle est exploitée dans les deux sens (H04). */
CREATE TABLE ref.LIGNE (
    id_ligne          INT IDENTITY(1,1) NOT NULL,
    code_ligne        VARCHAR(10)       NOT NULL,
    libelle           NVARCHAR(80)      NOT NULL,        -- ex. Ngaoundéré-Garoua
    id_ville_depart   INT               NOT NULL,
    id_ville_arrivee  INT               NOT NULL,
    distance_km       INT               NOT NULL,        -- KPI recette par km (H05)
    duree_prevue_min  INT               NOT NULL,        -- RG01 chevauchement (H05)
    active            BIT               NOT NULL CONSTRAINT df_ligne_active DEFAULT (1),
    CONSTRAINT pk_ligne               PRIMARY KEY (id_ligne),
    CONSTRAINT uq_ligne_code          UNIQUE (code_ligne),
    CONSTRAINT uq_ligne_libelle       UNIQUE (libelle),
    CONSTRAINT fk_ligne_ville_depart  FOREIGN KEY (id_ville_depart)  REFERENCES ref.VILLE (id_ville),
    CONSTRAINT fk_ligne_ville_arrivee FOREIGN KEY (id_ville_arrivee) REFERENCES ref.VILLE (id_ville),
    CONSTRAINT ck_ligne_villes        CHECK (id_ville_depart <> id_ville_arrivee),
    CONSTRAINT ck_ligne_distance      CHECK (distance_km > 0),
    CONSTRAINT ck_ligne_duree         CHECK (duree_prevue_min > 0)
);
GO

/* Villes desservies par une ligne, terminus compris (H06). Sert à RG07. */
CREATE TABLE ref.ARRET (
    id_arret           INT IDENTITY(1,1) NOT NULL,
    id_ligne           INT               NOT NULL,
    id_ville           INT               NOT NULL,
    ordre              TINYINT           NOT NULL,
    km_depuis_origine  INT               NULL,
    CONSTRAINT pk_arret          PRIMARY KEY (id_arret),
    CONSTRAINT fk_arret_ligne    FOREIGN KEY (id_ligne) REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT fk_arret_ville    FOREIGN KEY (id_ville) REFERENCES ref.VILLE (id_ville),
    CONSTRAINT uq_arret_ordre    UNIQUE (id_ligne, ordre),
    CONSTRAINT uq_arret_ville    UNIQUE (id_ligne, id_ville),
    CONSTRAINT ck_arret_ordre    CHECK (ordre >= 1),
    CONSTRAINT ck_arret_km       CHECK (km_depuis_origine IS NULL OR km_depuis_origine >= 0)
);
GO

/* Places VIP = sièges 1 à nb_places_vip, le reste en classique (H07). */
CREATE TABLE ref.CAR (
    id_car                  INT IDENTITY(1,1) NOT NULL,
    immatriculation         VARCHAR(15)       NOT NULL,
    marque                  NVARCHAR(40)      NOT NULL,
    modele                  NVARCHAR(40)      NULL,
    nb_places               SMALLINT          NOT NULL,
    nb_places_vip           SMALLINT          NOT NULL CONSTRAINT df_car_vip DEFAULT (0),
    capacite_soute_kg       DECIMAL(7,2)      NOT NULL,   -- RG07
    statut                  VARCHAR(15)       NOT NULL CONSTRAINT df_car_statut DEFAULT ('DISPONIBLE'),
    id_agence_rattachement  INT               NULL,
    date_mise_service       DATE              NULL,
    CONSTRAINT pk_car             PRIMARY KEY (id_car),
    CONSTRAINT uq_car_immat       UNIQUE (immatriculation),
    CONSTRAINT fk_car_agence      FOREIGN KEY (id_agence_rattachement) REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT ck_car_places      CHECK (nb_places BETWEEN 1 AND 100),
    CONSTRAINT ck_car_places_vip  CHECK (nb_places_vip BETWEEN 0 AND nb_places),
    CONSTRAINT ck_car_soute       CHECK (capacite_soute_kg > 0),
    CONSTRAINT ck_car_statut      CHECK (statut IN ('DISPONIBLE', 'EN_MAINTENANCE', 'HORS_SERVICE'))  -- RG01, RG17
);
GO

CREATE TABLE ref.CHAUFFEUR (
    id_chauffeur    INT IDENTITY(1,1) NOT NULL,
    matricule       VARCHAR(15)       NOT NULL,
    nom             NVARCHAR(60)      NOT NULL,
    prenom          NVARCHAR(60)      NULL,
    telephone       VARCHAR(20)       NULL,
    numero_permis   VARCHAR(30)       NOT NULL,
    id_agence       INT               NULL,
    actif           BIT               NOT NULL CONSTRAINT df_chauffeur_actif DEFAULT (1),
    CONSTRAINT pk_chauffeur         PRIMARY KEY (id_chauffeur),
    CONSTRAINT uq_chauffeur_matr    UNIQUE (matricule),
    CONSTRAINT uq_chauffeur_permis  UNIQUE (numero_permis),
    CONSTRAINT fk_chauffeur_agence  FOREIGN KEY (id_agence) REFERENCES ref.AGENCE (id_agence)
);
GO

/* Grille billets historisée : date_fin NULL = tarif en vigueur ; date_fin incluse.
   Non-chevauchement des périodes : contrôlé en L2 (metier). RG03, RG17. */
CREATE TABLE ref.TARIF_LIGNE (
    id_tarif_ligne  INT IDENTITY(1,1) NOT NULL,
    id_ligne        INT               NOT NULL,
    classe          VARCHAR(10)       NOT NULL,
    prix            INT               NOT NULL,
    date_debut      DATE              NOT NULL,
    date_fin        DATE              NULL,
    CONSTRAINT pk_tarif_ligne         PRIMARY KEY (id_tarif_ligne),
    CONSTRAINT fk_tarif_ligne_ligne   FOREIGN KEY (id_ligne) REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT uq_tarif_ligne_periode UNIQUE (id_ligne, classe, date_debut),
    CONSTRAINT ck_tarif_ligne_classe  CHECK (classe IN ('CLASSIQUE', 'VIP')),
    CONSTRAINT ck_tarif_ligne_prix    CHECK (prix > 0),
    CONSTRAINT ck_tarif_ligne_dates   CHECK (date_fin IS NULL OR date_fin >= date_debut)
);
GO

/* Grille colis par ligne et tranche de poids : poids_min exclu, poids_max inclus
   (0-5, 5-20, 20-50 kg). 50 kg maximum (RG06). Historisée comme TARIF_LIGNE (H08). */
CREATE TABLE ref.TARIF_COLIS (
    id_tarif_colis  INT IDENTITY(1,1) NOT NULL,
    id_ligne        INT               NOT NULL,
    poids_min_kg    DECIMAL(5,2)      NOT NULL,
    poids_max_kg    DECIMAL(5,2)      NOT NULL,
    forfait         INT               NOT NULL,
    date_debut      DATE              NOT NULL,
    date_fin        DATE              NULL,
    CONSTRAINT pk_tarif_colis          PRIMARY KEY (id_tarif_colis),
    CONSTRAINT fk_tarif_colis_ligne    FOREIGN KEY (id_ligne) REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT uq_tarif_colis_tranche  UNIQUE (id_ligne, poids_min_kg, date_debut),
    CONSTRAINT ck_tarif_colis_poids    CHECK (poids_min_kg >= 0 AND poids_max_kg > poids_min_kg AND poids_max_kg <= 50),
    CONSTRAINT ck_tarif_colis_forfait  CHECK (forfait > 0),
    CONSTRAINT ck_tarif_colis_dates    CHECK (date_fin IS NULL OR date_fin >= date_debut)
);
GO

/* =====================================================================
   SCHÉMA ops : OPÉRATIONS
   ===================================================================== */

/* Départ = ligne + sens + car + chauffeur à une date et une heure (RG01).
   Fin d'un départ = heure de départ + durée du trajet de la ligne ; elle est
   calculée par p_programmer_depart et stockée dans date_heure_arrivee_prevue.
   Chevauchement et repos de 8 h (depuis l'arrivée prévue du départ précédent) :
   contrôlés par metier.p_programmer_depart (50003). */
CREATE TABLE ops.DEPART (
    id_depart                 INT IDENTITY(1,1) NOT NULL,
    id_ligne                  INT               NOT NULL,
    sens                      VARCHAR(6)        NOT NULL CONSTRAINT df_depart_sens DEFAULT ('ALLER'),
    id_car                    INT               NOT NULL,
    id_chauffeur              INT               NOT NULL,
    date_heure_depart         DATETIME2(0)      NOT NULL,
    date_heure_arrivee_prevue DATETIME2(0)      NOT NULL,
    statut                    VARCHAR(10)       NOT NULL CONSTRAINT df_depart_statut DEFAULT ('PROGRAMME'),
    est_supplementaire        BIT               NOT NULL CONSTRAINT df_depart_suppl DEFAULT (0),
    id_depart_initial         INT               NULL,      -- RG13 : départ doublé
    date_cloture              DATETIME2(0)      NULL,      -- RG12
    date_creation             DATETIME2(0)      NOT NULL CONSTRAINT df_depart_creation DEFAULT (SYSDATETIME()),
    CONSTRAINT pk_depart            PRIMARY KEY (id_depart),
    CONSTRAINT fk_depart_ligne      FOREIGN KEY (id_ligne)          REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT fk_depart_car        FOREIGN KEY (id_car)            REFERENCES ref.CAR (id_car),
    CONSTRAINT fk_depart_chauffeur  FOREIGN KEY (id_chauffeur)      REFERENCES ref.CHAUFFEUR (id_chauffeur),
    CONSTRAINT fk_depart_initial    FOREIGN KEY (id_depart_initial) REFERENCES ops.DEPART (id_depart),
    CONSTRAINT ck_depart_sens       CHECK (sens IN ('ALLER', 'RETOUR')),
    CONSTRAINT ck_depart_statut     CHECK (statut IN ('PROGRAMME', 'CLOTURE', 'ANNULE')),
    CONSTRAINT ck_depart_horaire    CHECK (date_heure_arrivee_prevue > date_heure_depart),
    CONSTRAINT ck_depart_suppl      CHECK ((est_supplementaire = 0 AND id_depart_initial IS NULL)
                                        OR (est_supplementaire = 1 AND id_depart_initial IS NOT NULL)),
    CONSTRAINT ck_depart_cloture    CHECK ((statut = 'CLOTURE' AND date_cloture IS NOT NULL)
                                        OR (statut <> 'CLOTURE' AND date_cloture IS NULL))
);
GO
-- Garde-fou RG01 : un car ou un chauffeur ne part pas deux fois à la même heure.
CREATE UNIQUE INDEX uqx_depart_car_heure       ON ops.DEPART (id_car, date_heure_depart)       WHERE statut <> 'ANNULE';
CREATE UNIQUE INDEX uqx_depart_chauffeur_heure ON ops.DEPART (id_chauffeur, date_heure_depart) WHERE statut <> 'ANNULE';
GO

CREATE TABLE ops.PASSAGER (
    id_passager     INT IDENTITY(1,1) NOT NULL,
    nom             NVARCHAR(60)      NOT NULL,
    prenom          NVARCHAR(60)      NULL,
    telephone       VARCHAR(20)       NOT NULL,
    date_creation   DATETIME2(0)      NOT NULL CONSTRAINT df_passager_creation DEFAULT (SYSDATETIME()),
    CONSTRAINT pk_passager PRIMARY KEY (id_passager)
);
GO

/* Billet : un siège précis d'un départ (RG02), numéroté de 1 au nombre de places
   du car (borne haute contrôlée par p_vendre_billet), prix figé à la vente (RG03),
   immuable sauf annulation (RG11, trigger en L2), remboursement (RG05). */
CREATE TABLE ops.BILLET (
    id_billet           INT IDENTITY(1,1) NOT NULL,
    num_billet          VARCHAR(20)       NOT NULL,
    id_depart           INT               NOT NULL,
    id_passager         INT               NOT NULL,
    num_siege           SMALLINT          NOT NULL,
    classe              VARCHAR(10)       NOT NULL,
    prix                INT               NOT NULL,
    statut              VARCHAR(10)       NOT NULL CONSTRAINT df_billet_statut DEFAULT ('VALIDE'),
    canal_vente         VARCHAR(10)       NOT NULL CONSTRAINT df_billet_canal DEFAULT ('GUICHET'),
    id_agence_vente     INT               NULL,
    date_vente          DATETIME2(0)      NOT NULL CONSTRAINT df_billet_vente DEFAULT (SYSDATETIME()),
    date_annulation     DATETIME2(0)      NULL,
    montant_rembourse   INT               NULL,
    CONSTRAINT pk_billet             PRIMARY KEY (id_billet),
    CONSTRAINT uq_billet_num         UNIQUE (num_billet),
    CONSTRAINT fk_billet_depart      FOREIGN KEY (id_depart)       REFERENCES ops.DEPART (id_depart),
    CONSTRAINT fk_billet_passager    FOREIGN KEY (id_passager)     REFERENCES ops.PASSAGER (id_passager),
    CONSTRAINT fk_billet_agence      FOREIGN KEY (id_agence_vente) REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT ck_billet_siege       CHECK (num_siege >= 1),
    CONSTRAINT ck_billet_classe      CHECK (classe IN ('CLASSIQUE', 'VIP')),
    CONSTRAINT ck_billet_prix        CHECK (prix >= 0),
    CONSTRAINT ck_billet_statut      CHECK (statut IN ('VALIDE', 'ANNULE', 'EMBARQUE', 'ABSENT')),
    CONSTRAINT ck_billet_canal       CHECK (canal_vente IN ('GUICHET', 'WEB', 'ANDROID')),
    CONSTRAINT ck_billet_guichet     CHECK (canal_vente <> 'GUICHET' OR id_agence_vente IS NOT NULL),
    CONSTRAINT ck_billet_annulation  CHECK ((statut = 'ANNULE' AND date_annulation IS NOT NULL AND montant_rembourse IS NOT NULL)
                                         OR (statut <> 'ANNULE' AND date_annulation IS NULL AND montant_rembourse IS NULL)),
    CONSTRAINT ck_billet_rembourse   CHECK (montant_rembourse IS NULL OR montant_rembourse BETWEEN 0 AND prix)
);
GO
-- RG02 : un siège n'est vendu qu'une fois par départ (un billet annulé libère le siège).
CREATE UNIQUE INDEX uqx_billet_siege_depart ON ops.BILLET (id_depart, num_siege) WHERE statut <> 'ANNULE';
GO

/* Colis : tarif par ligne et tranche + 2 % de la valeur (RG06), chargé sur un départ
   (RG07), statuts dans l'ordre (RG08, trigger en L2), retrait par code (RG09). */
CREATE TABLE ops.COLIS (
    id_colis                INT IDENTITY(1,1) NOT NULL,
    num_colis               VARCHAR(20)       NOT NULL,
    code_retrait            VARCHAR(10)       NOT NULL,
    id_agence_depot         INT               NOT NULL,
    id_ligne                INT               NOT NULL,      -- ligne choisie au dépôt (tarif) (H09)
    id_ville_destination    INT               NOT NULL,
    expediteur_nom          NVARCHAR(80)      NOT NULL,
    expediteur_telephone    VARCHAR(20)       NOT NULL,
    destinataire_nom        NVARCHAR(80)      NOT NULL,
    destinataire_telephone  VARCHAR(20)       NOT NULL,
    poids_kg                DECIMAL(5,2)      NOT NULL,
    valeur_declaree         INT               NOT NULL CONSTRAINT df_colis_valeur DEFAULT (0),
    montant                 INT               NOT NULL,
    statut                  VARCHAR(10)       NOT NULL CONSTRAINT df_colis_statut DEFAULT ('ENREGISTRE'),
    id_depart               INT               NULL,
    date_enregistrement     DATETIME2(0)      NOT NULL CONSTRAINT df_colis_enreg DEFAULT (SYSDATETIME()),
    date_chargement         DATETIME2(0)      NULL,
    date_arrivee            DATETIME2(0)      NULL,
    date_retrait            DATETIME2(0)      NULL,
    date_retour             DATETIME2(0)      NULL,
    frais_magasinage        INT               NULL,
    id_agence_retrait       INT               NULL,
    CONSTRAINT pk_colis                PRIMARY KEY (id_colis),
    CONSTRAINT uq_colis_num            UNIQUE (num_colis),
    CONSTRAINT fk_colis_agence_depot   FOREIGN KEY (id_agence_depot)      REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT fk_colis_ligne          FOREIGN KEY (id_ligne)             REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT fk_colis_ville_dest     FOREIGN KEY (id_ville_destination) REFERENCES ref.VILLE (id_ville),
    CONSTRAINT fk_colis_depart         FOREIGN KEY (id_depart)            REFERENCES ops.DEPART (id_depart),
    CONSTRAINT fk_colis_agence_retrait FOREIGN KEY (id_agence_retrait)    REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT ck_colis_poids          CHECK (poids_kg > 0 AND poids_kg <= 50),          -- RG06
    CONSTRAINT ck_colis_valeur         CHECK (valeur_declaree >= 0),
    CONSTRAINT ck_colis_montant        CHECK (montant >= 0),
    CONSTRAINT ck_colis_statut         CHECK (statut IN ('ENREGISTRE', 'CHARGE', 'ARRIVE', 'RETIRE', 'RETOURNE')),
    CONSTRAINT ck_colis_charge         CHECK (statut = 'ENREGISTRE' OR id_depart IS NOT NULL),
    CONSTRAINT ck_colis_retire         CHECK (statut <> 'RETIRE' OR (date_retrait IS NOT NULL AND id_agence_retrait IS NOT NULL)),
    CONSTRAINT ck_colis_dates          CHECK (date_retrait IS NULL OR date_retrait >= date_enregistrement),
    CONSTRAINT ck_colis_magasinage     CHECK (frais_magasinage IS NULL OR frais_magasinage >= 0)
);
GO

/* Manifeste figé à la clôture du départ (RG12) : un seul par départ (H11). */
CREATE TABLE ops.MANIFESTE (
    id_manifeste        INT IDENTITY(1,1) NOT NULL,
    id_depart           INT               NOT NULL,
    date_generation     DATETIME2(0)      NOT NULL CONSTRAINT df_manifeste_date DEFAULT (SYSDATETIME()),
    nb_places           SMALLINT          NOT NULL,
    nb_billets_valides  SMALLINT          NOT NULL,
    nb_absents          SMALLINT          NOT NULL,
    nb_colis            INT               NOT NULL,
    poids_colis_kg      DECIMAL(8,2)      NOT NULL,
    recette_billets     INT               NOT NULL,
    recette_colis       INT               NOT NULL,
    taux_remplissage    DECIMAL(5,2)      NOT NULL,     -- en %
    CONSTRAINT pk_manifeste         PRIMARY KEY (id_manifeste),
    CONSTRAINT uq_manifeste_depart  UNIQUE (id_depart),
    CONSTRAINT fk_manifeste_depart  FOREIGN KEY (id_depart) REFERENCES ops.DEPART (id_depart),
    CONSTRAINT ck_manifeste_nombres CHECK (nb_places > 0 AND nb_billets_valides >= 0 AND nb_absents >= 0
                                           AND nb_billets_valides + nb_absents <= nb_places AND nb_colis >= 0),
    CONSTRAINT ck_manifeste_montants CHECK (recette_billets >= 0 AND recette_colis >= 0 AND poids_colis_kg >= 0),
    CONSTRAINT ck_manifeste_taux    CHECK (taux_remplissage BETWEEN 0 AND 100)
);
GO

/* Arrêté de caisse journalier par agence (RG15) ; écart calculé par le moteur. */
CREATE TABLE ops.ARRETE_CAISSE (
    id_arrete           INT IDENTITY(1,1) NOT NULL,
    id_agence           INT               NOT NULL,
    date_caisse         DATE              NOT NULL,
    montant_theorique   INT               NOT NULL,     -- somme des encaissements du jour
    montant_compte      INT               NOT NULL,     -- espèces comptées
    ecart               AS (montant_compte - montant_theorique) PERSISTED,
    date_arrete         DATETIME2(0)      NOT NULL CONSTRAINT df_arrete_date DEFAULT (SYSDATETIME()),
    arrete_par          NVARCHAR(128)     NOT NULL CONSTRAINT df_arrete_par DEFAULT (SUSER_SNAME()),
    CONSTRAINT pk_arrete_caisse        PRIMARY KEY (id_arrete),
    CONSTRAINT uq_arrete_agence_jour   UNIQUE (id_agence, date_caisse),
    CONSTRAINT fk_arrete_agence        FOREIGN KEY (id_agence) REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT ck_arrete_compte        CHECK (montant_compte >= 0)
);
GO

/* Encaissement : tout mouvement de caisse. Remboursement en montant négatif (H12). */
CREATE TABLE ops.ENCAISSEMENT (
    id_encaissement     INT IDENTITY(1,1) NOT NULL,
    id_agence           INT               NULL,          -- NULL pour une vente web/Android (H13)
    type_operation      VARCHAR(15)       NOT NULL,
    montant             INT               NOT NULL,
    mode_paiement       VARCHAR(15)       NOT NULL CONSTRAINT df_encaissement_mode DEFAULT ('ESPECES'),
    id_billet           INT               NULL,
    id_colis            INT               NULL,
    id_arrete           INT               NULL,          -- rempli par p_arreter_caisse
    date_encaissement   DATETIME2(0)      NOT NULL CONSTRAINT df_encaissement_date DEFAULT (SYSDATETIME()),
    utilisateur         NVARCHAR(128)     NOT NULL CONSTRAINT df_encaissement_user DEFAULT (SUSER_SNAME()),
    CONSTRAINT pk_encaissement         PRIMARY KEY (id_encaissement),
    CONSTRAINT fk_encaissement_agence  FOREIGN KEY (id_agence) REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT fk_encaissement_billet  FOREIGN KEY (id_billet) REFERENCES ops.BILLET (id_billet),
    CONSTRAINT fk_encaissement_colis   FOREIGN KEY (id_colis)  REFERENCES ops.COLIS (id_colis),
    CONSTRAINT fk_encaissement_arrete  FOREIGN KEY (id_arrete) REFERENCES ops.ARRETE_CAISSE (id_arrete),
    CONSTRAINT ck_encaissement_type    CHECK (type_operation IN ('VENTE_BILLET', 'REMBOURSEMENT', 'COLIS', 'MAGASINAGE')),
    CONSTRAINT ck_encaissement_mode    CHECK (mode_paiement IN ('ESPECES', 'MOBILE_MONEY', 'CARTE')),
    CONSTRAINT ck_encaissement_signe   CHECK ((type_operation = 'REMBOURSEMENT' AND montant < 0)
                                           OR (type_operation <> 'REMBOURSEMENT' AND montant > 0)),
    CONSTRAINT ck_encaissement_objet   CHECK ((type_operation IN ('VENTE_BILLET', 'REMBOURSEMENT') AND id_billet IS NOT NULL AND id_colis IS NULL)
                                           OR (type_operation IN ('COLIS', 'MAGASINAGE')         AND id_colis IS NOT NULL AND id_billet IS NULL))
);
GO

/* Objectif mensuel de recette par ligne (RG16) : unique ligne x mois. */
CREATE TABLE ops.OBJECTIF_LIGNE (
    id_objectif       INT IDENTITY(1,1) NOT NULL,
    id_ligne          INT               NOT NULL,
    annee             SMALLINT          NOT NULL,
    mois              TINYINT           NOT NULL,
    montant_objectif  INT               NOT NULL,
    CONSTRAINT pk_objectif_ligne       PRIMARY KEY (id_objectif),
    CONSTRAINT uq_objectif_ligne_mois  UNIQUE (id_ligne, annee, mois),
    CONSTRAINT fk_objectif_ligne       FOREIGN KEY (id_ligne) REFERENCES ref.LIGNE (id_ligne),
    CONSTRAINT ck_objectif_annee       CHECK (annee BETWEEN 2024 AND 2100),
    CONSTRAINT ck_objectif_mois        CHECK (mois BETWEEN 1 AND 12),
    CONSTRAINT ck_objectif_montant     CHECK (montant_objectif > 0)
);
GO

/* Alertes : remplissage (RG13), colis en souffrance ou retour (RG14), écart (RG15). */
CREATE TABLE ops.ALERTE (
    id_alerte        INT IDENTITY(1,1) NOT NULL,
    type_alerte      VARCHAR(20)       NOT NULL,
    message          NVARCHAR(300)     NOT NULL,
    id_depart        INT               NULL,
    id_colis         INT               NULL,
    id_arrete        INT               NULL,
    id_agence        INT               NULL,
    date_alerte      DATETIME2(0)      NOT NULL CONSTRAINT df_alerte_date DEFAULT (SYSDATETIME()),
    statut           VARCHAR(10)       NOT NULL CONSTRAINT df_alerte_statut DEFAULT ('OUVERTE'),
    date_traitement  DATETIME2(0)      NULL,
    CONSTRAINT pk_alerte          PRIMARY KEY (id_alerte),
    CONSTRAINT fk_alerte_depart   FOREIGN KEY (id_depart) REFERENCES ops.DEPART (id_depart),
    CONSTRAINT fk_alerte_colis    FOREIGN KEY (id_colis)  REFERENCES ops.COLIS (id_colis),
    CONSTRAINT fk_alerte_arrete   FOREIGN KEY (id_arrete) REFERENCES ops.ARRETE_CAISSE (id_arrete),
    CONSTRAINT fk_alerte_agence   FOREIGN KEY (id_agence) REFERENCES ref.AGENCE (id_agence),
    CONSTRAINT ck_alerte_type     CHECK (type_alerte IN ('REMPLISSAGE_FAIBLE', 'DEPART_COMPLET',
                                                         'COLIS_SOUFFRANCE', 'COLIS_RETOUR', 'ECART')),
    CONSTRAINT ck_alerte_statut   CHECK (statut IN ('OUVERTE', 'TRAITEE')),
    CONSTRAINT ck_alerte_cible    CHECK (id_depart IS NOT NULL OR id_colis IS NOT NULL OR id_arrete IS NOT NULL),
    CONSTRAINT ck_alerte_traite   CHECK ((statut = 'OUVERTE' AND date_traitement IS NULL)
                                      OR (statut = 'TRAITEE' AND date_traitement IS NOT NULL))
);
GO

/* Journal : rejets avec motif (RG10) et audit tarifs / statut de car (RG17). */
CREATE TABLE ops.JOURNAL_AUDIT (
    id_journal       BIGINT IDENTITY(1,1) NOT NULL,
    date_evenement   DATETIME2(3)         NOT NULL CONSTRAINT df_journal_date DEFAULT (SYSDATETIME()),
    utilisateur      NVARCHAR(128)        NOT NULL CONSTRAINT df_journal_user DEFAULT (SUSER_SNAME()),
    type_evenement   VARCHAR(20)          NOT NULL,
    objet            NVARCHAR(128)        NOT NULL,     -- procédure ou table concernée
    cle_concernee    NVARCHAR(50)         NULL,
    code_erreur      INT                  NULL,         -- 50001 à 50009
    motif            NVARCHAR(400)        NULL,
    ancienne_valeur  NVARCHAR(400)        NULL,
    nouvelle_valeur  NVARCHAR(400)        NULL,
    CONSTRAINT pk_journal_audit     PRIMARY KEY (id_journal),
    CONSTRAINT ck_journal_type      CHECK (type_evenement IN ('REJET', 'MODIF_TARIF', 'MODIF_STATUT_CAR')),
    CONSTRAINT ck_journal_rejet     CHECK (type_evenement <> 'REJET' OR (code_erreur IS NOT NULL AND motif IS NOT NULL)),
    CONSTRAINT ck_journal_code      CHECK (code_erreur IS NULL OR code_erreur BETWEEN 50001 AND 50009)
);
GO

PRINT N'03 - 18 tables et leurs contraintes créées (8 ref, 10 ops).';
GO
