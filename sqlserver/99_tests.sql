/* =====================================================================
   Fichier    : sqlserver/99_tests.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : tests de recette de la couche métier
                T01 à T06 et T08 ; T07, T09 à T11 en L2
   Prérequis  : scripts 01 à 07, dont 04_charger_referentiels.sql
                (ligne NGA-GAR à 5 000 FCFA avant le 01/07/2026)
   Lancement  : en db_owner (les tests imposent des dates de vente et
                d'annulation passées)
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

/* =====================================================================
   T05 - Annulations à 30 h, 10 h, 1 h : 80 %, 50 %, 0 %
   Un départ de mai 2026 (billet à 5 000). On vend les sièges 15, 16 et
   17 une semaine avant, puis on les annule 30 h, 10 h et 1 h avant le
   départ (dates imposées, d'où le lancement en db_owner).
   Chaque lancement prend le jour suivant (02/05, 03/05...).
   ===================================================================== */
DECLARE @ligne INT = (SELECT id_ligne FROM ref.LIGNE WHERE code_ligne = 'NGA-GAR');
DECLARE @agence INT = (SELECT id_agence FROM ref.AGENCE WHERE code_agence = 'AG-NGA');
DECLARE @cas TABLE (ordre INT, heures INT, taux DECIMAL(3,2));
INSERT INTO @cas VALUES (1, 30, 0.80), (2, 10, 0.50), (3, 1, 0.00);

DECLARE @ordre INT = 1, @heures INT, @taux DECIMAL(3,2), @heure DATETIME2(0);
DECLARE @date_vente DATETIME2(0), @date_annulation DATETIME2(0), @siege SMALLINT;
DECLARE @car INT, @chauffeur INT, @depart INT, @depart_30h INT;
DECLARE @num VARCHAR(20), @num_30h VARCHAR(20), @prix INT, @rembourse INT, @err INT, @n INT;

SET @n = (SELECT COUNT(*) FROM ops.BILLET AS b JOIN ops.PASSAGER AS p ON p.id_passager = b.id_passager
          WHERE p.nom = N'ESSAI' AND p.telephone = '600000005') / 3;
SET @heure = DATEADD(DAY, @n % 25, CAST('2026-05-02 07:00' AS DATETIME2(0)));
SET @date_vente = DATEADD(DAY, -7, @heure);
EXEC #trouver_car_chauffeur @ligne, @heure, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @heure, @id_depart = @depart OUTPUT;
SET @depart_30h = @depart;

WHILE @ordre <= 3
BEGIN
    SELECT @heures = heures, @taux = taux FROM @cas WHERE ordre = @ordre;
    SET @siege = 14 + @ordre;
    SET @num = NULL; SET @rembourse = NULL;
    EXEC metier.p_vendre_billet @id_depart = @depart, @num_siege = @siege,
         @nom = N'ESSAI', @prenom = N'T05', @telephone = '600000005',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence, @date_vente = @date_vente,
         @num_billet = @num OUTPUT, @prix = @prix OUTPUT;

    SET @err = 0;
    SET @date_annulation = DATEADD(HOUR, -@heures, @heure);
    BEGIN TRY
        EXEC metier.p_annuler_billet @num_billet = @num, @date_annulation = @date_annulation,
             @montant_rembourse = @rembourse OUTPUT;
    END TRY
    BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;

    INSERT INTO #resultat VALUES ('T05', CONCAT(N'Annulation ', @heures, N' h avant (', CAST(@taux * 100 AS INT), N' % de ', @prix, N')'),
           ISNULL(CAST(@rembourse AS NVARCHAR(20)), CONCAT(N'erreur ', @err)),
           CAST(CAST(ROUND(@prix * @taux, 0) AS INT) AS NVARCHAR(20)),
           CASE WHEN @rembourse = CAST(ROUND(@prix * @taux, 0) AS INT) THEN 1 ELSE 0 END);

    SET @n = (SELECT ISNULL(SUM(montant), 0) FROM ops.ENCAISSEMENT
              WHERE type_operation = 'REMBOURSEMENT'
                AND id_billet = (SELECT id_billet FROM ops.BILLET WHERE num_billet = @num));
    INSERT INTO #resultat VALUES ('T05', CONCAT(N'Sortie de caisse ', @heures, N' h avant'),
           CAST(@n AS NVARCHAR(20)), CAST(-CAST(ROUND(@prix * @taux, 0) AS INT) AS NVARCHAR(20)),
           CASE WHEN @n = -CAST(ROUND(@prix * @taux, 0) AS INT) THEN 1 ELSE 0 END);

    IF @ordre = 1 SET @num_30h = @num;
    SET @ordre += 1;
END;

/* Le billet annulé ne s'annule pas deux fois (50008) */
SET @err = 0;
SET @date_annulation = DATEADD(HOUR, -20, @heure);
BEGIN TRY
    EXEC metier.p_annuler_billet @num_billet = @num_30h, @date_annulation = @date_annulation;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T05', N'Deuxième annulation du même billet',
       CONCAT(N'erreur ', @err), N'erreur 50008', CASE WHEN @err = 50008 THEN 1 ELSE 0 END);

/* Le siège annulé redevient libre : on le revend */
SET @err = 0; SET @num = NULL;
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = @depart_30h, @num_siege = 15,
         @nom = N'ESSAI', @prenom = N'T05 revente', @telephone = '600000006',
         @canal_vente = 'GUICHET', @id_agence_vente = @agence, @date_vente = @date_annulation,
         @num_billet = @num OUTPUT;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T05', N'Siège 15 revendu après annulation',
       ISNULL(@num, CONCAT(N'erreur ', @err)), CONCAT(N'B', FORMAT(@depart_30h, '000000'), N'-15-2'),
       CASE WHEN @num = CONCAT('B', FORMAT(@depart_30h, '000000'), '-15-2') THEN 1 ELSE 0 END);
GO

/* =====================================================================
   T06 - Colis de 12 kg, valeur 100 000 : 7 000 FCFA
   Ngaoundéré-Yaoundé, tranche 5-20 kg à 5 000 + 2 % de 100 000 = 2 000.
   Le test complet (enregistrement du colis) viendra avec
   p_enregistrer_colis ; ici, le calcul de metier.fn_tarif_colis.
   ===================================================================== */
DECLARE @ligne_yde INT = (SELECT id_ligne FROM ref.LIGNE WHERE code_ligne = 'NGA-YDE');
DECLARE @jour DATE = CAST(SYSDATETIME() AS DATE);
DECLARE @t INT;

SET @t = metier.fn_tarif_colis(@ligne_yde, 12, 100000, @jour);
INSERT INTO #resultat VALUES ('T06', N'Colis de 12 kg, valeur 100 000, Ngaoundéré-Yaoundé',
       ISNULL(CAST(@t AS NVARCHAR(20)), N'NULL'), N'7000', CASE WHEN @t = 7000 THEN 1 ELSE 0 END);

SET @t = metier.fn_tarif_colis(@ligne_yde, 5, 0, @jour);
INSERT INTO #resultat VALUES ('T06', N'Colis de 5 kg pile, sans valeur : tranche 0-5 kg',
       ISNULL(CAST(@t AS NVARCHAR(20)), N'NULL'), N'2500', CASE WHEN @t = 2500 THEN 1 ELSE 0 END);

SET @t = metier.fn_tarif_colis(@ligne_yde, 50.5, 0, @jour);
INSERT INTO #resultat VALUES ('T06', N'Colis de 50,5 kg : au-delà de 50 kg',
       ISNULL(CAST(@t AS NVARCHAR(20)), N'NULL'), N'NULL', CASE WHEN @t IS NULL THEN 1 ELSE 0 END);
GO

/* =====================================================================
   T08 - UPDATE direct sur BILLET : 50009
   Sur le billet T01 de ce lancement : un UPDATE du prix, un UPDATE du
   statut et un DELETE, faits hors des procédures, sont tous refusés.
   ===================================================================== */
DECLARE @id_billet INT = (SELECT MAX(b.id_billet) FROM ops.BILLET AS b
                          JOIN ops.PASSAGER AS p ON p.id_passager = b.id_passager
                          WHERE p.nom = N'ESSAI' AND p.telephone = '600000001');
DECLARE @err INT, @avant NVARCHAR(100), @apres NVARCHAR(100);
SET @avant = (SELECT CONCAT(statut, N' ', prix) FROM ops.BILLET WHERE id_billet = @id_billet);

SET @err = 0;
BEGIN TRY UPDATE ops.BILLET SET prix = 0 WHERE id_billet = @id_billet; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T08', N'UPDATE direct du prix d''un billet',
       CONCAT(N'erreur ', @err), N'erreur 50009', CASE WHEN @err = 50009 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY
    UPDATE ops.BILLET SET statut = 'ANNULE', date_annulation = SYSDATETIME(), montant_rembourse = 0
    WHERE id_billet = @id_billet;
END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T08', N'UPDATE direct du statut (annulation sans procédure)',
       CONCAT(N'erreur ', @err), N'erreur 50009', CASE WHEN @err = 50009 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY DELETE FROM ops.BILLET WHERE id_billet = @id_billet; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T08', N'DELETE direct d''un billet',
       CONCAT(N'erreur ', @err), N'erreur 50009', CASE WHEN @err = 50009 THEN 1 ELSE 0 END);

SET @apres = (SELECT CONCAT(statut, N' ', prix) FROM ops.BILLET WHERE id_billet = @id_billet);
INSERT INTO #resultat VALUES ('T08', N'Billet inchangé après les trois refus',
       ISNULL(@apres, N'supprimé'), @avant, CASE WHEN @apres = @avant THEN 1 ELSE 0 END);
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
