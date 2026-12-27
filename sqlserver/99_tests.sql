/* =====================================================================
   Fichier    : sqlserver/99_tests.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : tests de recette de la couche métier
                T01 à T04 (revue technique du 29/12) ; T05 à T11 en L2
   Prérequis  : scripts 01 à 06, dont 04_charger_referentiels.sql
                (ligne NGA-GAR à 5 000 FCFA avant le 01/07/2026)
   Lancement  : en db_owner (les tests imposent une date de vente passée)
   Relançable : oui. Chaque lancement crée ses propres départs, sur un car
                et un chauffeur libres à l'heure choisie ; rien n'est
                supprimé (un billet est immuable, RG11).
   Lecture    : chaque test affiche OK ou ECHEC, puis le total.
   ===================================================================== */
USE AdamaouaExpress;
GO
SET NOCOUNT ON;
GO

IF OBJECT_ID('tempdb..#resultat') IS NOT NULL DROP TABLE #resultat;
CREATE TABLE #resultat (test VARCHAR(5), libelle NVARCHAR(120), obtenu NVARCHAR(120),
                        attendu NVARCHAR(120), ok BIT);
GO

/* ---------------------------------------------------------------------
   Outil : un car DISPONIBLE et un chauffeur actif libres de @debut à
   @fin (8 h de repos comprises pour le chauffeur)
   --------------------------------------------------------------------- */
DROP PROCEDURE IF EXISTS #trouver_car_chauffeur;
GO
CREATE PROCEDURE #trouver_car_chauffeur
    @id_ligne INT, @debut DATETIME2(0),
    @id_car INT OUTPUT, @id_chauffeur INT OUTPUT
AS
BEGIN
    DECLARE @fin DATETIME2(0) = DATEADD(MINUTE,
        (SELECT duree_prevue_min FROM ref.LIGNE WHERE id_ligne = @id_ligne), @debut);

    SELECT TOP (1) @id_car = c.id_car
    FROM ref.CAR AS c
    WHERE c.statut = 'DISPONIBLE' AND c.nb_places >= 20
      AND NOT EXISTS (SELECT 1 FROM ops.DEPART AS d
                      WHERE d.id_car = c.id_car AND d.statut <> 'ANNULE'
                        AND d.date_heure_depart < @fin AND d.date_heure_arrivee_prevue > @debut)
    ORDER BY c.id_car;

    SELECT TOP (1) @id_chauffeur = h.id_chauffeur
    FROM ref.CHAUFFEUR AS h
    WHERE h.actif = 1
      AND NOT EXISTS (SELECT 1 FROM ops.DEPART AS d
                      WHERE d.id_chauffeur = h.id_chauffeur AND d.statut <> 'ANNULE'
                        AND d.date_heure_depart < DATEADD(HOUR, 8, @fin)
                        AND DATEADD(HOUR, 8, d.date_heure_arrivee_prevue) > @debut)
    ORDER BY h.id_chauffeur;

    IF @id_car IS NULL OR @id_chauffeur IS NULL
        THROW 50000, N'Tests : aucun car ou chauffeur libre à cette heure.', 1;
END;
GO

DECLARE @ligne INT = (SELECT id_ligne FROM ref.LIGNE WHERE code_ligne = 'NGA-GAR');
DECLARE @agence INT = (SELECT id_agence FROM ref.AGENCE WHERE code_agence = 'AG-NGA');
DECLARE @car INT, @chauffeur INT, @depart_juin INT, @depart_futur INT, @depart_h10 INT;
DECLARE @id_billet INT, @num_billet VARCHAR(20), @prix INT, @err INT, @n INT;
DECLARE @heure DATETIME2(0), @date_vente DATETIME2(0), @rejets_avant INT;

/* =====================================================================
   T01 - Vente du siège 14 : billet VALIDE à 5 000, encaissement
   Le départ a lieu en juin 2026, avant la hausse de 500 FCFA du
   01/07/2026 (RG03 : grille du jour du départ), et la vente 5 jours avant.
   Chaque lancement prend le jour suivant (02/06, 03/06...).
   ===================================================================== */
SET @n = (SELECT COUNT(*) FROM ops.BILLET AS b JOIN ops.PASSAGER AS p ON p.id_passager = b.id_passager
          WHERE p.nom = N'ESSAI' AND p.telephone = '600000001' AND b.date_vente < '2026-07-01');
SET @heure = DATEADD(DAY, @n % 25, CAST('2026-06-02 07:00' AS DATETIME2(0)));
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne, @heure, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @heure, @id_depart = @depart_juin OUTPUT;

SET @err = 0;
SET @date_vente = DATEADD(DAY, -5, @heure);
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = @depart_juin, @num_siege = 14,
         @nom = N'ESSAI', @prenom = N'T01', @telephone = '600000001',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence,
         @date_vente = @date_vente,
         @id_billet = @id_billet OUTPUT, @num_billet = @num_billet OUTPUT, @prix = @prix OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

INSERT INTO #resultat
SELECT 'T01', CONCAT(N'Siège 14, départ du ', FORMAT(@heure, 'dd/MM/yyyy'), N' : billet'),
       ISNULL(CONCAT(b.statut, N' ', b.classe, N' ', b.prix), CONCAT(N'erreur ', @err)),
       N'VALIDE CLASSIQUE 5000',
       CASE WHEN b.statut = 'VALIDE' AND b.classe = 'CLASSIQUE' AND b.prix = 5000 THEN 1 ELSE 0 END
FROM (SELECT 1 AS x) AS un
LEFT JOIN ops.BILLET AS b ON b.id_billet = @id_billet;

INSERT INTO #resultat
SELECT 'T01', N'Encaissement de la vente',
       ISNULL(CONCAT(e.type_operation, N' ', e.montant, N' agence ', e.id_agence), N'aucun'),
       CONCAT(N'VENTE_BILLET 5000 agence ', @agence),
       CASE WHEN e.type_operation = 'VENTE_BILLET' AND e.montant = 5000 AND e.id_agence = @agence THEN 1 ELSE 0 END
FROM (SELECT 1 AS x) AS un
LEFT JOIN ops.ENCAISSEMENT AS e ON e.id_billet = @id_billet;

/* T01 bis - même siège, départ après le 01/07/2026, vente sans date :
   c'est le cas du guichet, au prix d'aujourd'hui (5 000 + 500) */
SET @heure = DATEADD(HOUR, 7, CAST(DATEADD(DAY, 3, CAST(SYSDATETIME() AS DATE)) AS DATETIME2(0)));
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne, @heure, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @heure, @id_depart = @depart_futur OUTPUT;

SET @err = 0; SET @prix = NULL;
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = @depart_futur, @num_siege = 14,
         @nom = N'ESSAI', @prenom = N'T01 bis', @telephone = '600000001',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence,
         @prix = @prix OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

INSERT INTO #resultat VALUES ('T01', N'Siège 14, départ après le 01/07/2026 : prix',
       ISNULL(CAST(@prix AS NVARCHAR(20)), CONCAT(N'erreur ', @err)), N'5500',
       CASE WHEN @prix = 5500 THEN 1 ELSE 0 END);

/* =====================================================================
   T02 - Même siège revendu : 50002, rejet journalisé
   ===================================================================== */
SET @heure = (SELECT date_heure_depart FROM ops.DEPART WHERE id_depart = @depart_juin);
SET @rejets_avant = (SELECT COUNT(*) FROM ops.JOURNAL_AUDIT
                     WHERE objet = N'metier.p_vendre_billet' AND code_erreur = 50002);
SET @err = 0;
SET @date_vente = DATEADD(DAY, -4, @heure);
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = @depart_juin, @num_siege = 14,
         @nom = N'ESSAI', @prenom = N'T02', @telephone = '600000002',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence,
         @date_vente = @date_vente;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

INSERT INTO #resultat VALUES ('T02', N'Siège 14 revendu sur le même départ',
       CONCAT(N'erreur ', @err), N'erreur 50002', CASE WHEN @err = 50002 THEN 1 ELSE 0 END);

SET @n = (SELECT COUNT(*) FROM ops.JOURNAL_AUDIT
          WHERE objet = N'metier.p_vendre_billet' AND code_erreur = 50002) - @rejets_avant;
INSERT INTO #resultat VALUES ('T02', N'Rejet noté dans ops.JOURNAL_AUDIT',
       CONCAT(@n, N' ligne(s)'), N'1 ligne(s)', CASE WHEN @n = 1 THEN 1 ELSE 0 END);

SET @n = (SELECT COUNT(*) FROM ops.BILLET WHERE id_depart = @depart_juin AND num_siege = 14);
INSERT INTO #resultat VALUES ('T02', N'Billets sur le siège 14 après le refus',
       CAST(@n AS NVARCHAR(10)), N'1', CASE WHEN @n = 1 THEN 1 ELSE 0 END);

/* =====================================================================
   T03 - Vente à H-10 min : 50001
   Un vrai départ dans 10 min, vendu sans date imposée, comme au guichet.
   ===================================================================== */
SET @heure = DATEADD(MINUTE, 10, CAST(SYSDATETIME() AS DATETIME2(0)));
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne, @heure, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @heure, @id_depart = @depart_h10 OUTPUT;

SET @err = 0;
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = @depart_h10, @num_siege = 20,
         @nom = N'ESSAI', @prenom = N'T03', @telephone = '600000003',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

INSERT INTO #resultat VALUES ('T03', N'Vente 10 min avant le départ',
       CONCAT(N'erreur ', @err), N'erreur 50001', CASE WHEN @err = 50001 THEN 1 ELSE 0 END);

SET @n = (SELECT COUNT(*) FROM ops.BILLET WHERE id_depart = @depart_h10);
INSERT INTO #resultat VALUES ('T03', N'Billets créés sur ce départ',
       CAST(@n AS NVARCHAR(10)), N'0', CASE WHEN @n = 0 THEN 1 ELSE 0 END);

/* =====================================================================
   T04 - Chauffeur avec 5 h de repos : 50003
   Il arrive à Garoua 5 h après son départ ; on le reprogramme 5 h après
   son arrivée, sur un autre car.
   ===================================================================== */
DECLARE @depart_t04 INT, @arrivee DATETIME2(0), @autre_car INT;
SET @heure = DATEADD(HOUR, 6, CAST(DATEADD(DAY, 5, CAST(SYSDATETIME() AS DATE)) AS DATETIME2(0)));
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne, @heure, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @heure, @id_depart = @depart_t04 OUTPUT;

SET @arrivee = (SELECT date_heure_arrivee_prevue FROM ops.DEPART WHERE id_depart = @depart_t04);
SET @autre_car = (SELECT TOP (1) c.id_car FROM ref.CAR AS c
                  WHERE c.statut = 'DISPONIBLE' AND c.id_car <> @car
                    AND NOT EXISTS (SELECT 1 FROM ops.DEPART AS d
                                    WHERE d.id_car = c.id_car AND d.statut <> 'ANNULE'
                                      AND d.date_heure_depart < DATEADD(HOUR, 11, @arrivee)
                                      AND d.date_heure_arrivee_prevue > DATEADD(HOUR, 5, @arrivee))
                  ORDER BY c.id_car);

SET @err = -1;      -- reste -1 si aucun autre car n'est libre
IF @autre_car IS NOT NULL
BEGIN TRY
    DECLARE @inutile INT;
    SET @heure = DATEADD(HOUR, 5, @arrivee);
    EXEC metier.p_programmer_depart @id_ligne = @ligne, @sens = 'RETOUR', @id_car = @autre_car,
         @id_chauffeur = @chauffeur, @date_heure_depart = @heure, @id_depart = @inutile OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

INSERT INTO #resultat VALUES ('T04', N'Chauffeur reprogrammé 5 h après son arrivée',
       CONCAT(N'erreur ', @err), N'erreur 50003', CASE WHEN @err = 50003 THEN 1 ELSE 0 END);
GO

/* ---------------------------------------------------------------------
   Résultats
   --------------------------------------------------------------------- */
SELECT test, libelle, obtenu, attendu, CASE ok WHEN 1 THEN 'OK' ELSE 'ECHEC' END AS resultat
FROM #resultat;

DECLARE @total INT = (SELECT COUNT(*) FROM #resultat);
DECLARE @echecs INT = (SELECT COUNT(*) FROM #resultat WHERE ok = 0);
PRINT CONCAT(N'99 - ', @total - @echecs, N' contrôle(s) OK sur ', @total, N'.');
IF @echecs > 0
    PRINT CONCAT(N'99 - ', @echecs, N' ECHEC(S) : voir le tableau.');
GO
DROP PROCEDURE IF EXISTS #trouver_car_chauffeur;
GO
