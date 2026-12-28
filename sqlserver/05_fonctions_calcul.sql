/* =====================================================================
   Fichier    : sqlserver/05_fonctions_calcul.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : fonctions de calcul de la couche métier
   Prérequis  : 01_creer_base.sql, 02_creer_schemas.sql, 03_creer_tables.sql
   Relançable : oui (CREATE OR ALTER)
   Montants   : INT en FCFA, comme dans le script 03
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   metier.fn_montant_rembourse
   Règle   : RG05 - remboursement selon le délai avant le départ
               plus de 24 h avant le départ  -> 80 % du prix payé
               de 2 h à 24 h avant le départ -> 50 % du prix payé
               moins de 2 h avant le départ  -> 0 %
   Test    : T05 (annulations à 30 h, 10 h, 1 h -> 80 %, 50 %, 0 %)
   Entrées : prix payé, date et heure du départ, date et heure de l'annulation
   Sortie  : montant remboursé en FCFA, arrondi au franc ;
             NULL si une entrée manque
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_montant_rembourse
(
    @prix_paye        INT,
    @date_depart      DATETIME2(0),
    @date_annulation  DATETIME2(0)
)
RETURNS INT
AS
BEGIN
    IF @prix_paye IS NULL OR @date_depart IS NULL OR @date_annulation IS NULL
        RETURN NULL;

    -- Délai entre l'annulation et le départ, en minutes
    DECLARE @minutes_avant INT = DATEDIFF(MINUTE, @date_annulation, @date_depart);
    DECLARE @taux DECIMAL(3, 2);

    IF @minutes_avant > 24 * 60          -- plus de 24 h
        SET @taux = 0.80;
    ELSE IF @minutes_avant >= 2 * 60     -- de 2 h à 24 h (bornes comprises)
        SET @taux = 0.50;
    ELSE                                 -- moins de 2 h, ou départ déjà passé
        SET @taux = 0.00;

    RETURN CAST(ROUND(@prix_paye * @taux, 0) AS INT);
END;
GO

/* ---------------------------------------------------------------------
   metier.fn_frais_magasinage
   Règle   : RG09 - magasinage de 200 FCFA par jour après 5 jours
             (les 5 premiers jours après l'arrivée sont gratuits)
   Test    : T09 (retrait à J+9 -> 4 jours payants x 200 = 800 FCFA)
   Entrées : date d'arrivée du colis à l'agence, date du retrait
   Sortie  : frais en FCFA ; 0 si le retrait a lieu dans les 5 jours ;
             NULL si une entrée manque
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_frais_magasinage
(
    @date_arrivee  DATE,
    @date_retrait  DATE
)
RETURNS INT
AS
BEGIN
    IF @date_arrivee IS NULL OR @date_retrait IS NULL
        RETURN NULL;

    DECLARE @jours_gratuits INT = 5;
    DECLARE @frais_par_jour INT = 200;
    DECLARE @jours_en_agence INT = DATEDIFF(DAY, @date_arrivee, @date_retrait);

    IF @jours_en_agence <= @jours_gratuits
        RETURN 0;

    RETURN (@jours_en_agence - @jours_gratuits) * @frais_par_jour;
END;
GO

/* ---------------------------------------------------------------------
   metier.fn_prix_billet
   Règle   : RG03 - prix selon la ligne et la classe, grille en vigueur
             à la date du départ (ref.TARIF_LIGNE, date_fin incluse,
             date_fin NULL = tarif toujours en vigueur)
   Test    : T01 (siège 14 vendu 5 000 FCFA sur Ngaoundéré-Garoua, classique,
             avant la hausse de 500 FCFA du 01/07/2026)
   Entrées : ligne, classe (CLASSIQUE ou VIP), date et heure du départ
   Sortie  : prix en FCFA ; NULL si aucun tarif ne couvre cette date
             (p_vendre_billet refusera alors la vente)
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_prix_billet
(
    @id_ligne     INT,
    @classe       VARCHAR(10),
    @date_depart  DATETIME2(0)
)
RETURNS INT
AS
BEGIN
    -- Le tarif dépend du jour du départ, pas de l'heure
    DECLARE @jour DATE = CAST(@date_depart AS DATE);
    DECLARE @prix INT;

    -- Si deux périodes se chevauchaient par erreur, on prend la plus récente
    SELECT TOP (1) @prix = t.prix
    FROM ref.TARIF_LIGNE AS t
    WHERE t.id_ligne   = @id_ligne
      AND t.classe     = @classe
      AND t.date_debut <= @jour
      AND (t.date_fin IS NULL OR t.date_fin >= @jour)
    ORDER BY t.date_debut DESC;

    RETURN @prix;
END;
GO

/* ---------------------------------------------------------------------
   metier.fn_sieges_libres
   Règle   : RG02 - billets <= places ; un billet ANNULE libère son siège
             (même convention que l'index uqx_billet_siege_depart)
             Places par classe (H07) : sièges 1 à nb_places_vip en VIP,
             le reste en classique.
   Tests   : T01, T02 (sert à p_vendre_billet et au plan des sièges)
   Entrées : départ ; classe (CLASSIQUE, VIP, ou NULL pour toutes les places)
   Sortie  : nombre de sièges encore libres ; NULL si le départ
             ou la classe n'existe pas
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_sieges_libres
(
    @id_depart  INT,
    @classe     VARCHAR(10)
)
RETURNS INT
AS
BEGIN
    IF @classe IS NOT NULL AND @classe NOT IN ('CLASSIQUE', 'VIP')
        RETURN NULL;

    DECLARE @places INT;

    -- Capacité du car affecté au départ, pour la classe demandée
    SELECT @places = CASE @classe
                         WHEN 'VIP'       THEN c.nb_places_vip
                         WHEN 'CLASSIQUE' THEN c.nb_places - c.nb_places_vip
                         ELSE c.nb_places
                     END
    FROM ops.DEPART AS d
    JOIN ref.CAR    AS c ON c.id_car = d.id_car
    WHERE d.id_depart = @id_depart;

    IF @places IS NULL      -- départ inconnu
        RETURN NULL;

    -- Sièges occupés : tous les billets sauf les annulés
    DECLARE @occupes INT =
    (
        SELECT COUNT(*)
        FROM ops.BILLET AS b
        WHERE b.id_depart = @id_depart
          AND b.statut   <> 'ANNULE'
          AND (@classe IS NULL OR b.classe = @classe)
    );

    RETURN @places - @occupes;
END;
GO

/* ---------------------------------------------------------------------
   metier.fn_tarif_colis
   Règle   : RG06 - prix d'un colis = forfait de la tranche de poids de la
                    ligne (grille en vigueur le jour du dépôt)
                    + 2 % de la valeur déclarée ; 50 kg au maximum.
             Tranches 0-5, 5-20 et 20-50 kg : minimum exclu, maximum
             inclus (un colis de 5 kg est dans la tranche 0-5).
   Test    : T06 (colis de 12 kg, valeur 100 000, Ngaoundéré-Yaoundé
             -> 5 000 + 2 000 = 7 000 FCFA)
   Entrées : ligne, poids en kg, valeur déclarée en FCFA, date du dépôt
   Sortie  : montant en FCFA, arrondi au franc ;
             NULL si le poids est hors de 0 à 50 kg ou sans tarif (la
             procédure d'enregistrement refusera alors le colis, 50004)
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_tarif_colis
(
    @id_ligne         INT,
    @poids_kg         DECIMAL(5,2),
    @valeur_declaree  INT,
    @date_depot       DATE
)
RETURNS INT
AS
BEGIN
    DECLARE @taux_valeur  DECIMAL(4,2) = 0.02;
    DECLARE @poids_max    DECIMAL(5,2) = 50;
    DECLARE @forfait      INT;

    IF @poids_kg IS NULL OR @poids_kg <= 0 OR @poids_kg > @poids_max
       OR @valeur_declaree IS NULL OR @valeur_declaree < 0 OR @date_depot IS NULL
        RETURN NULL;

    SELECT TOP (1) @forfait = t.forfait
    FROM ref.TARIF_COLIS AS t
    WHERE t.id_ligne = @id_ligne
      AND @poids_kg >  t.poids_min_kg
      AND @poids_kg <= t.poids_max_kg
      AND t.date_debut <= @date_depot
      AND (t.date_fin IS NULL OR t.date_fin >= @date_depot)
    ORDER BY t.date_debut DESC;

    IF @forfait IS NULL
        RETURN NULL;

    RETURN @forfait + CAST(ROUND(@valeur_declaree * @taux_valeur, 0) AS INT);
END;
GO
