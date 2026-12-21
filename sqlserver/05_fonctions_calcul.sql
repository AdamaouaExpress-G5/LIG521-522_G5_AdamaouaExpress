/* =====================================================================
   Fichier    : sqlserver/05_fonctions_calcul.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : fonctions de calcul qui ne lisent aucune table
   Prérequis  : le schéma metier existe (script de création du chef)
   Relançable : oui (CREATE OR ALTER)
   ===================================================================== */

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
    @prix_paye        DECIMAL(12, 0),
    @date_depart      DATETIME2(0),
    @date_annulation  DATETIME2(0)
)
RETURNS DECIMAL(12, 0)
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

    RETURN ROUND(@prix_paye * @taux, 0);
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
