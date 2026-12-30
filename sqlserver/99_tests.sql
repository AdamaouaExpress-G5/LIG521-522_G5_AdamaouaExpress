/* =====================================================================
   Fichier    : sqlserver/99_tests.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : tests de recette de la couche métier
                T01 à T09 et T11, plus les règles RG07 à RG17 et les vues ;
                T10 (sécurité) est dans 09_securite.sql
   Prérequis  : scripts 01 à 08, dont 04_charger_referentiels.sql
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

/* =====================================================================
   Scénario colis, clôture, caisse et surveillance (L2)
   Un jour J du 01 au 18/12/2026, après la période du jeu d'essai (dont
   les caisses sont déjà arrêtées), différent à chaque lancement :
   - départ 1 : Ngaoundéré-Yaoundé à J 10 h, 2 billets (sièges 20 et 21),
     2 colis pour Yaoundé (12 kg et 5 kg) ;
   - départ 2 : minibus de 30 places et 300 kg de soute, Ngaoundéré-Garoua
     à J 20 h (6 h plus tard à chaque tour des 18 jours) : 6 colis de
     50 kg puis un 7e (soute pleine), 30 billets (départ complet) ;
   - départ 3 : Ngaoundéré-Garoua à J+1 7 h, sans billet (remplissage faible).
   ===================================================================== */
DECLARE @ligne_yde INT = (SELECT id_ligne FROM ref.LIGNE WHERE code_ligne = 'NGA-YDE');
DECLARE @ligne_gar INT = (SELECT id_ligne FROM ref.LIGNE WHERE code_ligne = 'NGA-GAR');
DECLARE @ag_nga INT = (SELECT id_agence FROM ref.AGENCE WHERE code_agence = 'AG-NGA');
DECLARE @ag_yde INT = (SELECT id_agence FROM ref.AGENCE WHERE code_agence = 'AG-YDE');
DECLARE @v_yde INT = (SELECT id_ville FROM ref.VILLE WHERE nom_ville = N'Yaoundé');
DECLARE @v_gar INT = (SELECT id_ville FROM ref.VILLE WHERE nom_ville = N'Garoua');
DECLARE @v_mar INT = (SELECT id_ville FROM ref.VILLE WHERE nom_ville = N'Maroua');
DECLARE @v_tib INT = (SELECT id_ville FROM ref.VILLE WHERE nom_ville = N'Tibati');
DECLARE @minibus INT = (SELECT id_car FROM ref.CAR WHERE immatriculation = 'AD-105-AX');
DECLARE @n INT = (SELECT COUNT(*) FROM ops.COLIS WHERE expediteur_nom = N'ESSAI COLIS' AND poids_kg = 12);
DECLARE @j DATETIME2(0) = DATEADD(DAY, @n % 18, CAST('2026-12-01 08:00' AS DATETIME2(0)));
DECLARE @car INT, @chauffeur INT, @dep1 INT, @dep2 INT, @dep3 INT, @h DATETIME2(0), @d DATETIME2(0);
DECLARE @err INT, @i INT, @id INT, @num VARCHAR(20), @code VARCHAR(10), @montant INT, @prix INT;
DECLARE @c1 VARCHAR(20), @code1 VARCHAR(10), @c2 VARCHAR(20), @id_c2 INT, @frais INT, @taux DECIMAL(5,2);
DECLARE @arrivee DATETIME2(0), @theo INT, @ecart INT, @obtenu NVARCHAR(120), @k INT, @k2 INT;

/* Départ 1 : Ngaoundéré-Yaoundé à J 10 h, 2 billets vendus la veille */
SET @h = DATEADD(HOUR, 2, @j);
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne_yde, @h, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne_yde, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @h, @id_depart = @dep1 OUTPUT;
SET @d = DATEADD(DAY, -1, @j);
EXEC metier.p_vendre_billet @id_depart = @dep1, @num_siege = 20, @nom = N'ESSAI', @prenom = N'Embarqué',
     @telephone = '600000020', @id_agence_vente = @ag_nga, @date_vente = @d;
EXEC metier.p_vendre_billet @id_depart = @dep1, @num_siege = 21, @nom = N'ESSAI', @prenom = N'Absent',
     @telephone = '600000021', @id_agence_vente = @ag_nga, @date_vente = @d;

/* T07 - colis pour Maroua sur Ngaoundéré-Yaoundé : 50004 */
SET @err = 0;
BEGIN TRY
    EXEC metier.p_enregistrer_colis @id_agence_depot = @ag_nga, @id_ligne = @ligne_yde, @id_ville_destination = @v_mar,
         @expediteur_nom = N'ESSAI COLIS', @expediteur_telephone = '600000100',
         @destinataire_nom = N'ESSAI DEST', @destinataire_telephone = '600000101',
         @poids_kg = 3, @date_enregistrement = @j;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T07', N'Colis pour Maroua sur Ngaoundéré-Yaoundé',
       CONCAT(N'erreur ', @err), N'erreur 50004', CASE WHEN @err = 50004 THEN 1 ELSE 0 END);
INSERT INTO #resultat SELECT 'T07', N'Refus T07 écrit dans le journal',
       CONCAT(COUNT(*), N' ligne(s)'), N'au moins 1', CASE WHEN COUNT(*) >= 1 THEN 1 ELSE 0 END
FROM ops.JOURNAL_AUDIT WHERE objet = N'metier.p_enregistrer_colis' AND code_erreur = 50004 AND motif LIKE N'%Maroua%';

SET @err = 0;
BEGIN TRY
    EXEC metier.p_enregistrer_colis @id_agence_depot = @ag_nga, @id_ligne = @ligne_yde, @id_ville_destination = @v_tib,
         @expediteur_nom = N'ESSAI COLIS', @expediteur_telephone = '600000100',
         @destinataire_nom = N'ESSAI DEST', @destinataire_telephone = '600000101',
         @poids_kg = 3, @date_enregistrement = @j;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG07', N'Colis pour Tibati (arrêt sans agence de retrait)',
       CONCAT(N'erreur ', @err), N'erreur 50004', CASE WHEN @err = 50004 THEN 1 ELSE 0 END);

/* T06 complet : colis de 12 kg, valeur 100 000 -> 7 000, encaissé */
EXEC metier.p_enregistrer_colis @id_agence_depot = @ag_nga, @id_ligne = @ligne_yde, @id_ville_destination = @v_yde,
     @expediteur_nom = N'ESSAI COLIS', @expediteur_telephone = '600000100',
     @destinataire_nom = N'ESSAI DEST', @destinataire_telephone = '600000101',
     @poids_kg = 12, @valeur_declaree = 100000, @date_enregistrement = @j,
     @num_colis = @c1 OUTPUT, @code_retrait = @code1 OUTPUT, @montant = @montant OUTPUT;
INSERT INTO #resultat SELECT 'T06', N'Colis de 12 kg enregistré : statut, prix, encaissement',
       CONCAT(c.statut, N' ', c.montant, N' / encaissé ', e.montant), N'ENREGISTRE 7000 / encaissé 7000',
       CASE WHEN c.statut = 'ENREGISTRE' AND c.montant = 7000 AND e.montant = 7000 THEN 1 ELSE 0 END
FROM ops.COLIS AS c LEFT JOIN ops.ENCAISSEMENT AS e ON e.id_colis = c.id_colis AND e.type_operation = 'COLIS'
WHERE c.num_colis = @c1;

EXEC metier.p_enregistrer_colis @id_agence_depot = @ag_nga, @id_ligne = @ligne_yde, @id_ville_destination = @v_yde,
     @expediteur_nom = N'ESSAI COLIS', @expediteur_telephone = '600000100',
     @destinataire_nom = N'ESSAI OUBLI', @destinataire_telephone = '600000102',
     @poids_kg = 5, @date_enregistrement = @j, @id_colis = @id_c2 OUTPUT, @num_colis = @c2 OUTPUT;

/* RG07 et RG08 : chargement sur le départ 1 */
SET @d = DATEADD(MINUTE, 30, @j);
EXEC metier.p_charger_colis @num_colis = @c1, @id_depart = @dep1, @date_chargement = @d;
EXEC metier.p_charger_colis @num_colis = @c2, @id_depart = @dep1, @date_chargement = @d;
INSERT INTO #resultat SELECT 'RG07', N'Deux colis chargés sur le départ 1',
       CONCAT(COUNT(*), N' CHARGE'), N'2 CHARGE', CASE WHEN COUNT(*) = 2 THEN 1 ELSE 0 END
FROM ops.COLIS WHERE id_depart = @dep1 AND statut = 'CHARGE';

SET @err = 0;
BEGIN TRY EXEC metier.p_charger_colis @num_colis = @c1, @id_depart = @dep1, @date_chargement = @d; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG08', N'Recharger un colis déjà CHARGE',
       CONCAT(N'erreur ', @err), N'erreur 50007', CASE WHEN @err = 50007 THEN 1 ELSE 0 END);

/* Départ 2 : minibus (300 kg de soute) sur Ngaoundéré-Garoua à J 20 h */
SET @h = DATEADD(HOUR, 12 + 6 * (@n / 18), @j);
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne_gar, @h, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne_gar, @id_car = @minibus, @id_chauffeur = @chauffeur,
     @date_heure_depart = @h, @id_depart = @dep2 OUTPUT;

SET @i = 1; SET @d = DATEADD(HOUR, 11, @j);
WHILE @i <= 7
BEGIN
    SET @num = NULL;
    EXEC metier.p_enregistrer_colis @id_agence_depot = @ag_nga, @id_ligne = @ligne_gar, @id_ville_destination = @v_gar,
         @expediteur_nom = N'ESSAI SOUTE', @expediteur_telephone = '600000103',
         @destinataire_nom = N'ESSAI DEST', @destinataire_telephone = '600000101',
         @poids_kg = 50, @date_enregistrement = @j, @num_colis = @num OUTPUT;
    SET @err = 0;
    BEGIN TRY EXEC metier.p_charger_colis @num_colis = @num, @id_depart = @dep2, @date_chargement = @d; END TRY
    BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
    SET @i += 1;
END;
INSERT INTO #resultat VALUES ('RG07', N'7e colis de 50 kg sur une soute de 300 kg',
       CONCAT(N'erreur ', @err), N'erreur 50005', CASE WHEN @err = 50005 THEN 1 ELSE 0 END);

/* RG12 : clôture du départ 1 à H-5 min, siège 21 absent */
SET @d = DATEADD(MINUTE, 115, @j);
EXEC metier.p_cloturer_depart @id_depart = @dep1, @sieges_absents = '21', @date_cloture = @d,
     @taux_remplissage = @taux OUTPUT;
INSERT INTO #resultat SELECT 'RG12', N'Clôture : départ, manifeste, billets',
       CONCAT(d.statut, N' / ', m.nb_billets_valides, N' embarqué, ', m.nb_absents, N' absent, ',
              m.nb_colis, N' colis, ', m.poids_colis_kg, N' kg'),
       N'CLOTURE / 1 embarqué, 1 absent, 2 colis, 17.00 kg',
       CASE WHEN d.statut = 'CLOTURE' AND m.nb_billets_valides = 1 AND m.nb_absents = 1
                 AND m.nb_colis = 2 AND m.poids_colis_kg = 17 THEN 1 ELSE 0 END
FROM ops.DEPART AS d LEFT JOIN ops.MANIFESTE AS m ON m.id_depart = d.id_depart
WHERE d.id_depart = @dep1;
INSERT INTO #resultat SELECT 'RG12', N'Remplissage du manifeste (2 billets / places)',
       CAST(@taux AS NVARCHAR(20)), CAST(CAST(200.0 / c.nb_places AS DECIMAL(5,2)) AS NVARCHAR(20)),
       CASE WHEN @taux = CAST(200.0 / c.nb_places AS DECIMAL(5,2)) THEN 1 ELSE 0 END
FROM ops.DEPART AS d JOIN ref.CAR AS c ON c.id_car = d.id_car WHERE d.id_depart = @dep1;

SET @err = 0;
BEGIN TRY EXEC metier.p_cloturer_depart @id_depart = @dep1, @date_cloture = @d; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG12', N'Clôturer deux fois le même départ',
       CONCAT(N'erreur ', @err), N'erreur 50001', CASE WHEN @err = 50001 THEN 1 ELSE 0 END);

SET @arrivee = (SELECT date_heure_arrivee_prevue FROM ops.DEPART WHERE id_depart = @dep1);
INSERT INTO #resultat SELECT 'RG08', N'Colis du départ clos : ARRIVE à l''heure prévue',
       CONCAT(COUNT(*), N' ARRIVE'), N'2 ARRIVE', CASE WHEN COUNT(*) = 2 THEN 1 ELSE 0 END
FROM ops.COLIS WHERE id_depart = @dep1 AND statut = 'ARRIVE' AND date_arrivee = @arrivee;

/* T09 - retrait à J+9 : 800 FCFA ; refus avec un faux code ou ailleurs */
SET @d = DATEADD(DAY, 9, @arrivee);
SET @err = 0;
BEGIN TRY EXEC metier.p_retirer_colis @num_colis = @c1, @code_retrait = 'FAUX', @id_agence_retrait = @ag_yde, @date_retrait = @d; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG09', N'Retrait avec un faux code',
       CONCAT(N'erreur ', @err), N'erreur 50006', CASE WHEN @err = 50006 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY EXEC metier.p_retirer_colis @num_colis = @c1, @code_retrait = @code1, @id_agence_retrait = @ag_nga, @date_retrait = @d; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG09', N'Retrait à Ngaoundéré d''un colis pour Yaoundé',
       CONCAT(N'erreur ', @err), N'erreur 50006', CASE WHEN @err = 50006 THEN 1 ELSE 0 END);

EXEC metier.p_retirer_colis @num_colis = @c1, @code_retrait = @code1, @id_agence_retrait = @ag_yde,
     @date_retrait = @d, @frais_magasinage = @frais OUTPUT;
INSERT INTO #resultat SELECT 'T09', N'Retrait 9 jours après l''arrivée : magasinage',
       CONCAT(c.statut, N' ', c.frais_magasinage, N' / encaissé ', e.montant), N'RETIRE 800 / encaissé 800',
       CASE WHEN c.statut = 'RETIRE' AND c.frais_magasinage = 800 AND e.montant = 800 THEN 1 ELSE 0 END
FROM ops.COLIS AS c LEFT JOIN ops.ENCAISSEMENT AS e ON e.id_colis = c.id_colis AND e.type_operation = 'MAGASINAGE'
WHERE c.num_colis = @c1;

/* T11 - colis RETIRE remis à CHARGE : 50007 */
SET @err = 0;
BEGIN TRY UPDATE ops.COLIS SET statut = 'CHARGE' WHERE num_colis = @c1; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T11', N'UPDATE d''un colis RETIRE vers CHARGE',
       CONCAT(N'erreur ', @err), N'erreur 50007', CASE WHEN @err = 50007 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY EXEC metier.p_charger_colis @num_colis = @c1, @id_depart = @dep2; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('T11', N'Recharger par la procédure un colis RETIRE',
       CONCAT(N'erreur ', @err), N'erreur 50007', CASE WHEN @err = 50007 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY UPDATE ops.COLIS SET poids_kg = 1 WHERE num_colis = @c2; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG11', N'UPDATE direct du poids d''un colis',
       CONCAT(N'erreur ', @err), N'erreur 50009', CASE WHEN @err = 50009 THEN 1 ELSE 0 END);

SET @err = 0;
BEGIN TRY DELETE FROM ops.COLIS WHERE num_colis = @c2; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG11', N'DELETE direct d''un colis',
       CONCAT(N'erreur ', @err), N'erreur 50009', CASE WHEN @err = 50009 THEN 1 ELSE 0 END);

/* RG14 - colis non retiré : alerte à 30 jours, retour à 60 jours */
SET @d = DATEADD(DAY, 31, @arrivee);
EXEC metier.p_detecter_souffrance @maintenant = @d, @id_colis = @id_c2;
SET @k = (SELECT COUNT(*) FROM ops.ALERTE WHERE id_colis = @id_c2 AND type_alerte = 'COLIS_SOUFFRANCE');
EXEC metier.p_detecter_souffrance @maintenant = @d, @id_colis = @id_c2;
SET @k2 = (SELECT COUNT(*) FROM ops.ALERTE WHERE id_colis = @id_c2 AND type_alerte = 'COLIS_SOUFFRANCE');
INSERT INTO #resultat VALUES ('RG14', N'Colis non retiré à 31 jours : une alerte, sans doublon',
       CONCAT(@k, N' puis ', @k2), N'1 puis 1', CASE WHEN @k = 1 AND @k2 = 1 THEN 1 ELSE 0 END);

SET @d = DATEADD(DAY, 61, @arrivee);
EXEC metier.p_detecter_souffrance @maintenant = @d, @id_colis = @id_c2;
INSERT INTO #resultat SELECT 'RG14', N'Colis non retiré à 61 jours : retour à l''expéditeur',
       CONCAT(c.statut, N' / ', (SELECT COUNT(*) FROM ops.ALERTE WHERE id_colis = c.id_colis AND type_alerte = 'COLIS_RETOUR'), N' alerte'),
       N'RETOURNE / 1 alerte',
       CASE WHEN c.statut = 'RETOURNE'
                 AND (SELECT COUNT(*) FROM ops.ALERTE WHERE id_colis = c.id_colis AND type_alerte = 'COLIS_RETOUR') = 1
            THEN 1 ELSE 0 END
FROM ops.COLIS AS c WHERE c.id_colis = @id_c2;

/* RG15 - arrêté de caisse au jour J, 6 000 FCFA de trop, dans la première
   agence dont la caisse de ce jour n'est pas encore arrêtée */
DECLARE @jour_caisse DATE = CAST(@j AS DATE);
DECLARE @ag_caisse INT = (SELECT MIN(a.id_agence) FROM ref.AGENCE AS a
                          WHERE NOT EXISTS (SELECT 1 FROM ops.ARRETE_CAISSE AS x
                                            WHERE x.id_agence = a.id_agence AND x.date_caisse = @jour_caisse));
SET @theo = ISNULL((SELECT SUM(montant) FROM ops.ENCAISSEMENT
                    WHERE id_agence = @ag_caisse AND mode_paiement = 'ESPECES' AND id_arrete IS NULL
                      AND date_encaissement >= @jour_caisse AND date_encaissement < DATEADD(DAY, 1, @jour_caisse)), 0);
SET @montant = @theo + 6000;
EXEC metier.p_arreter_caisse @id_agence = @ag_caisse, @date_caisse = @jour_caisse, @montant_compte = @montant,
     @montant_theorique = @theo OUTPUT, @ecart = @ecart OUTPUT;
INSERT INTO #resultat SELECT 'RG15', N'Arrêté avec 6 000 FCFA de trop : écart et alerte ECART',
       CONCAT(a.ecart, N' / ', (SELECT COUNT(*) FROM ops.ALERTE WHERE id_arrete = a.id_arrete AND type_alerte = 'ECART'), N' alerte'),
       N'6000 / 1 alerte',
       CASE WHEN a.ecart = 6000
                 AND (SELECT COUNT(*) FROM ops.ALERTE WHERE id_arrete = a.id_arrete AND type_alerte = 'ECART') = 1
            THEN 1 ELSE 0 END
FROM (SELECT 1 AS x) AS un
LEFT JOIN ops.ARRETE_CAISSE AS a ON a.id_agence = @ag_caisse AND a.date_caisse = @jour_caisse;

SET @err = 0;
BEGIN TRY EXEC metier.p_arreter_caisse @id_agence = @ag_caisse, @date_caisse = @jour_caisse, @montant_compte = 0; END TRY
BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
INSERT INTO #resultat VALUES ('RG15', N'Arrêter deux fois la même caisse',
       CONCAT(N'erreur ', @err), N'erreur 50007', CASE WHEN @err = 50007 THEN 1 ELSE 0 END);

/* RG13 - départ complet avant H-2 : alerte et départ supplémentaire */
SET @i = 1; SET @d = DATEADD(DAY, -1, @j);
WHILE @i <= 30
BEGIN
    EXEC metier.p_vendre_billet @id_depart = @dep2, @num_siege = @i, @nom = N'ESSAI', @prenom = N'Complet',
         @telephone = '600000030', @id_agence_vente = @ag_nga, @date_vente = @d;
    SET @i += 1;
END;
SET @d = DATEADD(HOUR, -5, (SELECT date_heure_depart FROM ops.DEPART WHERE id_depart = @dep2));
EXEC metier.p_surveiller_departs @maintenant = @d;
INSERT INTO #resultat SELECT 'RG13', N'Minibus complet à H-5 : alerte et départ supplémentaire',
       CONCAT((SELECT COUNT(*) FROM ops.ALERTE WHERE id_depart = @dep2 AND type_alerte = 'DEPART_COMPLET'), N' alerte / ',
              (SELECT COUNT(*) FROM ops.DEPART WHERE id_depart_initial = @dep2 AND est_supplementaire = 1), N' départ'),
       N'1 alerte / 1 départ',
       CASE WHEN (SELECT COUNT(*) FROM ops.ALERTE WHERE id_depart = @dep2 AND type_alerte = 'DEPART_COMPLET') = 1
             AND (SELECT COUNT(*) FROM ops.DEPART WHERE id_depart_initial = @dep2 AND est_supplementaire = 1) = 1
            THEN 1 ELSE 0 END;

/* RG13 - départ 3 vide à H-1 : alerte de remplissage faible, une seule fois */
SET @h = DATEADD(HOUR, 23, @j);
SET @car = NULL; SET @chauffeur = NULL;
EXEC #trouver_car_chauffeur @ligne_gar, @h, @car OUTPUT, @chauffeur OUTPUT;
EXEC metier.p_programmer_depart @id_ligne = @ligne_gar, @id_car = @car, @id_chauffeur = @chauffeur,
     @date_heure_depart = @h, @id_depart = @dep3 OUTPUT;
SET @d = DATEADD(HOUR, -1, @h);
EXEC metier.p_surveiller_departs @maintenant = @d;
EXEC metier.p_surveiller_departs @maintenant = @d;
INSERT INTO #resultat SELECT 'RG13', N'Départ vide à H-1 : alerte de remplissage faible, sans doublon',
       CONCAT(COUNT(*), N' alerte'), N'1 alerte', CASE WHEN COUNT(*) = 1 THEN 1 ELSE 0 END
FROM ops.ALERTE WHERE id_depart = @dep3 AND type_alerte = 'REMPLISSAGE_FAIBLE';
GO

/* =====================================================================
   RG17 - audit des tarifs et des statuts de car
   Un tarif est augmenté de 1 FCFA puis remis ; le car en maintenance
   AD-106-AX repasse DISPONIBLE puis EN_MAINTENANCE : 2 lignes chacun.
   ===================================================================== */
DECLARE @debut BIGINT = ISNULL((SELECT MAX(id_journal) FROM ops.JOURNAL_AUDIT), 0);
DECLARE @tarif INT = (SELECT MAX(id_tarif_ligne) FROM ref.TARIF_LIGNE);
DECLARE @k INT, @k2 INT;

UPDATE ref.TARIF_LIGNE SET prix = prix + 1 WHERE id_tarif_ligne = @tarif;
UPDATE ref.TARIF_LIGNE SET prix = prix - 1 WHERE id_tarif_ligne = @tarif;
SET @k = (SELECT COUNT(*) FROM ops.JOURNAL_AUDIT
          WHERE id_journal > @debut AND type_evenement = 'MODIF_TARIF' AND cle_concernee = CONCAT(N'tarif=', @tarif)
            AND ancienne_valeur IS NOT NULL AND nouvelle_valeur IS NOT NULL AND utilisateur IS NOT NULL);
INSERT INTO #resultat VALUES ('RG17', N'Tarif modifié puis remis : journalisé avec avant et après',
       CONCAT(@k, N' ligne(s)'), N'2 ligne(s)', CASE WHEN @k = 2 THEN 1 ELSE 0 END);

UPDATE ref.CAR SET statut = 'DISPONIBLE'     WHERE immatriculation = 'AD-106-AX';
UPDATE ref.CAR SET statut = 'EN_MAINTENANCE' WHERE immatriculation = 'AD-106-AX';
UPDATE ref.CAR SET marque = marque           WHERE immatriculation = 'AD-106-AX';   -- pas de changement de statut
SET @k2 = (SELECT COUNT(*) FROM ops.JOURNAL_AUDIT
           WHERE id_journal > @debut AND type_evenement = 'MODIF_STATUT_CAR' AND cle_concernee = 'AD-106-AX');
INSERT INTO #resultat VALUES ('RG17', N'Car remis en service puis en maintenance : journalisé',
       CONCAT(@k2, N' ligne(s)'), N'2 ligne(s)', CASE WHEN @k2 = 2 THEN 1 ELSE 0 END);

/* Vues : elles s'ouvrent et montrent ce que les tables contiennent */
SET @k  = (SELECT COUNT(*) FROM metier.v_alertes_ouvertes);
SET @k2 = (SELECT COUNT(*) FROM ops.ALERTE WHERE statut = 'OUVERTE');
INSERT INTO #resultat VALUES ('VUES', N'v_alertes_ouvertes : toutes les alertes ouvertes',
       CONCAT(@k, N' alertes'), CONCAT(@k2, N' alertes'), CASE WHEN @k = @k2 AND @k > 0 THEN 1 ELSE 0 END);

SET @k  = (SELECT COUNT(*) FROM metier.v_colis_agence WHERE role_agence = 'RETRAIT');
SET @k2 = (SELECT COUNT(*) FROM ops.COLIS WHERE statut = 'ARRIVE');
INSERT INTO #resultat VALUES ('VUES', N'v_colis_agence : colis arrivés à remettre',
       CONCAT(@k, N' colis'), CONCAT(@k2, N' colis'), CASE WHEN @k = @k2 THEN 1 ELSE 0 END);

SET @k  = (SELECT COUNT(*) FROM metier.v_departs_du_jour);
SET @k2 = (SELECT COUNT(*) FROM ops.DEPART WHERE CAST(date_heure_depart AS DATE) = CAST(SYSDATETIME() AS DATE));
INSERT INTO #resultat VALUES ('VUES', N'v_departs_du_jour : départs d''aujourd''hui',
       CONCAT(@k, N' départs'), CONCAT(@k2, N' départs'), CASE WHEN @k = @k2 THEN 1 ELSE 0 END);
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
