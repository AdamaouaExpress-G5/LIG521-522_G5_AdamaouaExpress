/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 11 : jeu d'essai (metier.p_generer_jeu_essai)
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L2
   Prérequis : 01 à 10 (référentiels du script 04 : 6 agences, 18 cars,
               26 chauffeurs, grilles depuis le 01/12/2024)
   Relançable : oui. La procédure vide d'abord les données d'exploitation
               (schéma ops) puis les regénère : même graine, mêmes données.
   ---------------------------------------------------------------------
   Ce que la procédure produit, du 01/12/2024 au 30/11/2026 :
     - 13 équipes (un car et un chauffeur) affectées aux 8 lignes ; chaque
       équipe fait un départ par jour, aller un jour, retour le lendemain,
       à heure fixe : 13 x 730 = 9 490 départs, plus les départs
       supplémentaires des jours où un départ est complet (RG13) ;
     - les billets : remplissage moyen de 55 à 85 %, avec des pointes aux
       fêtes de fin d'année, aux grandes vacances et à la rentrée ; 70 % au
       guichet, 20 % sur le web, 10 % sur Android ; environ 4 % annulés et
       remboursés selon RG05 (fn_montant_rembourse), 5 % d'absents ;
     - environ 60 000 colis, sur les départs qui relient deux agences ;
       environ 3 % non retirés : alerte à 30 jours, retour à 60 jours (RG14) ;
       magasinage au-delà de 5 jours (RG09) ;
     - les manifestes de tous les départs (RG12), les arrêtés de caisse
       de chaque agence et de chaque jour, dont 12 avec un écart de plus de
       5 000 FCFA et leur alerte (RG15) ;
     - les objectifs mensuels de chaque ligne (RG16) ;
     - les alertes de remplissage faible et de départ complet (RG13).
   Tirage : metier.fn_alea(graine, clé) % m, un nombre tiré du hachage
   SHA-256 de la graine et de la clé. Aucun NEWID() ni RAND() :
   la même graine redonne exactement les mêmes données.
   Personnes : noms courants et téléphones fictifs au format 'JE-0000123',
   qui ne peuvent appartenir à personne.
   « Aujourd'hui » du jeu d'essai = @date_fin : les colis arrivés depuis
   moins de 60 jours à cette date ne sont pas encore retournés.
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   metier.fn_alea : nombre « au hasard » mais reproductible, de 0 à
   4 294 967 295, tiré des 4 premiers octets du SHA-256 de la graine et
   de la clé. CHECKSUM, plus rapide, répartit mal les petits modulos.
   --------------------------------------------------------------------- */
CREATE OR ALTER FUNCTION metier.fn_alea (@graine INT, @cle NVARCHAR(200))
RETURNS BIGINT
WITH SCHEMABINDING
AS
BEGIN
    RETURN CAST(SUBSTRING(HASHBYTES('SHA2_256', CONCAT(@graine, N'#', @cle)), 1, 4) AS BIGINT);
END;
GO

CREATE OR ALTER PROCEDURE metier.p_generer_jeu_essai
    @graine      INT  = 2026,
    @date_debut  DATE = '2024-12-01',
    @date_fin    DATE = '2026-11-30'
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    DECLARE @nb_jours INT = DATEDIFF(DAY, @date_debut, @date_fin) + 1;
    DECLARE @fin_dt DATETIME2(0) = DATEADD(DAY, 1, CAST(@date_fin AS DATETIME2(0)));
    DECLARE @sql NVARCHAR(400), @max_colis INT;

    IF IS_ROLEMEMBER('db_owner') <> 1
        THROW 50000, N'Jeu d''essai : réservé à un db_owner (il vide le schéma ops).', 1;
    IF @date_fin >= CAST(SYSDATETIME() AS DATE) OR @nb_jours < 30
        THROW 50000, N'Jeu d''essai : une période passée d''au moins 30 jours.', 1;

    BEGIN TRANSACTION;

    /* -----------------------------------------------------------------
       0. On vide les données d'exploitation. Les déclencheurs
          d'immuabilité sont coupés le temps du ménage, dans la
          transaction : une erreur les remet en place.
       ----------------------------------------------------------------- */
    DISABLE TRIGGER ops.trg_billet_immuable ON ops.BILLET;
    DISABLE TRIGGER ops.trg_statut_colis ON ops.COLIS;

    DELETE FROM ops.ALERTE;
    DELETE FROM ops.ENCAISSEMENT;
    DELETE FROM ops.MANIFESTE;
    DELETE FROM ops.BILLET;
    DELETE FROM ops.COLIS;
    DELETE FROM ops.ARRETE_CAISSE;
    DELETE FROM ops.OBJECTIF_LIGNE;
    DELETE FROM ops.DEPART WHERE est_supplementaire = 1;
    DELETE FROM ops.DEPART;
    DELETE FROM ops.PASSAGER;
    DELETE FROM ops.JOURNAL_AUDIT WHERE type_evenement = 'REJET';

    ENABLE TRIGGER ops.trg_billet_immuable ON ops.BILLET;
    ENABLE TRIGGER ops.trg_statut_colis ON ops.COLIS;

    -- Les numéros repartent de 1 (seulement sur les tables déjà utilisées)
    DECLARE @t SYSNAME;
    DECLARE tables_ops CURSOR LOCAL FAST_FORWARD FOR
        SELECT QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name)
        FROM sys.identity_columns AS ic
        JOIN sys.objects AS o ON o.object_id = ic.object_id
        WHERE SCHEMA_NAME(o.schema_id) = N'ops' AND ic.last_value IS NOT NULL
          AND o.name <> N'JOURNAL_AUDIT';
    OPEN tables_ops;
    FETCH NEXT FROM tables_ops INTO @t;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        DBCC CHECKIDENT (@t, RESEED, 0) WITH NO_INFOMSGS;
        FETCH NEXT FROM tables_ops INTO @t;
    END;
    CLOSE tables_ops;
    DEALLOCATE tables_ops;

    /* Nombres de 1 à 100 000 */
    CREATE TABLE #n (k INT NOT NULL PRIMARY KEY);
    INSERT INTO #n (k)
    SELECT TOP (100000) ROW_NUMBER() OVER (ORDER BY (SELECT NULL))
    FROM sys.all_objects AS a CROSS JOIN sys.all_objects AS b;

    /* -----------------------------------------------------------------
       1. Les 13 équipes : un grand car disponible et un chauffeur actif,
          affectés à une ligne, à heure fixe. Rang impair : aller les
          jours pairs ; rang pair : l'inverse. Chaque sens a donc au
          moins un départ par jour sur les lignes à deux équipes ou plus.
       ----------------------------------------------------------------- */
    CREATE TABLE #equipe (num INT PRIMARY KEY, id_ligne INT, rang INT, minutes INT,
                          id_car INT, id_chauffeur INT);

    INSERT INTO #equipe (num, id_ligne, rang, minutes)
    SELECT ROW_NUMBER() OVER (ORDER BY e.code_ligne, e.rang), l.id_ligne, e.rang,
           390 + (e.rang - 1) * 120          -- 06 h 30, 08 h 30, 10 h 30
    FROM (VALUES ('NGA-GAR', 1), ('NGA-GAR', 2), ('NGA-GAR', 3),
                 ('NGA-YDE', 1), ('NGA-YDE', 2),
                 ('NGA-MAR', 1), ('NGA-MAR', 2),
                 ('YDE-DLA', 1), ('YDE-DLA', 2),
                 ('NGA-BER', 1), ('GAR-MAR', 1), ('NGA-MEI', 1), ('NGA-TIB', 1)) AS e (code_ligne, rang)
    JOIN ref.LIGNE AS l ON l.code_ligne = e.code_ligne;

    UPDATE q
    SET q.id_car = c.id_car, q.id_chauffeur = h.id_chauffeur
    FROM #equipe AS q
    JOIN (SELECT id_car, ROW_NUMBER() OVER (ORDER BY id_car) AS r
          FROM ref.CAR WHERE statut = 'DISPONIBLE' AND nb_places >= 60) AS c ON c.r = q.num
    JOIN (SELECT id_chauffeur, ROW_NUMBER() OVER (ORDER BY id_chauffeur) AS r
          FROM ref.CHAUFFEUR WHERE actif = 1) AS h ON h.r = q.num;

    IF EXISTS (SELECT 1 FROM #equipe WHERE id_car IS NULL OR id_chauffeur IS NULL)
        THROW 50000, N'Jeu d''essai : il faut au moins 13 grands cars disponibles et 13 chauffeurs actifs (script 04).', 1;

    /* -----------------------------------------------------------------
       2. Départs réguliers, tous passés donc clos (RG12)
       ----------------------------------------------------------------- */
    INSERT INTO ops.DEPART (id_ligne, sens, id_car, id_chauffeur, date_heure_depart,
                            date_heure_arrivee_prevue, statut, date_cloture, date_creation)
    SELECT q.id_ligne,
           CASE WHEN (j.k + q.rang) % 2 = 1 THEN 'ALLER' ELSE 'RETOUR' END,
           q.id_car, q.id_chauffeur, x.dep,
           DATEADD(MINUTE, l.duree_prevue_min, x.dep),
           'CLOTURE', DATEADD(MINUTE, -10, x.dep), DATEADD(DAY, -30, x.dep)
    FROM #equipe AS q
    JOIN ref.LIGNE AS l ON l.id_ligne = q.id_ligne
    CROSS JOIN (SELECT k - 1 AS k FROM #n WHERE k <= @nb_jours) AS j
    CROSS APPLY (SELECT DATEADD(MINUTE, q.minutes, CAST(DATEADD(DAY, j.k, @date_debut) AS DATETIME2(0))) AS dep) AS x
    ORDER BY x.dep, q.num;          -- numéros dans l'ordre : ils servent au tirage

    /* -----------------------------------------------------------------
       3. Remplissage visé de chaque départ, en %
          base 45 à 80 ; fêtes (15/12 - 05/01) +20 ; rentrée (20/08 -
          10/09) +15 ; juillet-août +5 ; vendredi et dimanche +5 ;
          un départ sur 60 presque vide (15 à 29 %) ; plafond 100.
       ----------------------------------------------------------------- */
    CREATE TABLE #dep (id_depart INT PRIMARY KEY, id_ligne INT, sens VARCHAR(6), depart DATETIME2(0),
                       arrivee DATETIME2(0), nb_places SMALLINT, nb_vip SMALLINT,
                       agence_dep INT, agence_arr INT, ville_arr INT, taux INT, est_suppl BIT);

    INSERT INTO #dep (id_depart, id_ligne, sens, depart, arrivee, nb_places, nb_vip,
                      agence_dep, agence_arr, ville_arr, taux, est_suppl)
    SELECT d.id_depart, d.id_ligne, d.sens, d.date_heure_depart, d.date_heure_arrivee_prevue,
           c.nb_places, c.nb_places_vip, ad.id_agence, aa.id_agence, v.ville_arr,
           CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, 2)) % 60 = 0
                THEN 15 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, 3)) % 15
                ELSE (SELECT MIN(x) FROM (VALUES (100), (
                        45 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, 1)) % 36
                        + CASE WHEN (MONTH(d.date_heure_depart) = 12 AND DAY(d.date_heure_depart) >= 15)
                                 OR (MONTH(d.date_heure_depart) = 1 AND DAY(d.date_heure_depart) <= 5) THEN 20
                               WHEN (MONTH(d.date_heure_depart) = 8 AND DAY(d.date_heure_depart) >= 20)
                                 OR (MONTH(d.date_heure_depart) = 9 AND DAY(d.date_heure_depart) <= 10) THEN 15
                               WHEN MONTH(d.date_heure_depart) IN (7, 8) THEN 5
                               ELSE 0 END
                        + CASE WHEN DATEDIFF(DAY, '19000101', d.date_heure_depart) % 7 IN (4, 6) THEN 5 ELSE 0 END
                      )) AS m (x)) END,
           0
    FROM ops.DEPART AS d
    JOIN ref.CAR    AS c ON c.id_car = d.id_car
    JOIN ref.LIGNE  AS l ON l.id_ligne = d.id_ligne
    CROSS APPLY (SELECT CASE WHEN d.sens = 'ALLER' THEN l.id_ville_depart ELSE l.id_ville_arrivee END AS ville_dep,
                        CASE WHEN d.sens = 'ALLER' THEN l.id_ville_arrivee ELSE l.id_ville_depart END AS ville_arr) AS v
    OUTER APPLY (SELECT TOP (1) id_agence FROM ref.AGENCE WHERE id_ville = v.ville_dep ORDER BY id_agence) AS ad
    OUTER APPLY (SELECT TOP (1) id_agence FROM ref.AGENCE WHERE id_ville = v.ville_arr ORDER BY id_agence) AS aa;

    /* -----------------------------------------------------------------
       4. RG13 : un départ complet reçoit un départ supplémentaire une
          heure plus tard, sur un des deux grands cars de réserve, avec un
          chauffeur de réserve (un jour sur deux, pour son repos) ; deux
          au plus par jour, les autres restent sans renfort.
       ----------------------------------------------------------------- */
    CREATE TABLE #suppl (id_depart_initial INT PRIMARY KEY, id_car INT, id_chauffeur INT);

    INSERT INTO #suppl (id_depart_initial, id_car, id_chauffeur)
    SELECT p.id_depart, c.id_car, h.id_chauffeur
    FROM (SELECT d.id_depart,
                 ROW_NUMBER() OVER (PARTITION BY CAST(d.depart AS DATE) ORDER BY d.depart, d.id_depart) AS r,
                 DATEDIFF(DAY, @date_debut, d.depart) % 2 AS parite
          FROM #dep AS d WHERE d.taux >= 100) AS p
    JOIN (SELECT id_car, ROW_NUMBER() OVER (ORDER BY id_car) AS r
          FROM ref.CAR
          WHERE statut = 'DISPONIBLE' AND nb_places >= 60
            AND id_car NOT IN (SELECT id_car FROM #equipe)) AS c ON c.r = p.r
    JOIN (SELECT id_chauffeur, ROW_NUMBER() OVER (ORDER BY id_chauffeur) AS r
          FROM ref.CHAUFFEUR
          WHERE actif = 1 AND id_chauffeur NOT IN (SELECT id_chauffeur FROM #equipe)) AS h
      ON h.r = p.r + 2 * p.parite
    WHERE p.r <= 2;

    INSERT INTO ops.DEPART (id_ligne, sens, id_car, id_chauffeur, date_heure_depart,
                            date_heure_arrivee_prevue, statut, est_supplementaire,
                            id_depart_initial, date_cloture, date_creation)
    SELECT d.id_ligne, d.sens, s.id_car, s.id_chauffeur,
           DATEADD(HOUR, 1, d.depart), DATEADD(HOUR, 1, d.arrivee),
           'CLOTURE', 1, d.id_depart, DATEADD(MINUTE, 50, d.depart), DATEADD(DAY, -2, d.depart)
    FROM #suppl AS s
    JOIN #dep   AS d ON d.id_depart = s.id_depart_initial
    ORDER BY d.depart, d.id_depart;

    INSERT INTO #dep (id_depart, id_ligne, sens, depart, arrivee, nb_places, nb_vip,
                      agence_dep, agence_arr, ville_arr, taux, est_suppl)
    SELECT n.id_depart, n.id_ligne, n.sens, n.date_heure_depart, n.date_heure_arrivee_prevue,
           c.nb_places, c.nb_places_vip, i.agence_dep, i.agence_arr, i.ville_arr,
           50 + metier.fn_alea(@graine, CONCAT_WS('|', n.id_depart, 1)) % 41, 1
    FROM ops.DEPART AS n
    JOIN ref.CAR    AS c ON c.id_car = n.id_car
    JOIN #dep       AS i ON i.id_depart = n.id_depart_initial
    WHERE n.est_supplementaire = 1;

    /* -----------------------------------------------------------------
       5. Passagers : 50 000 personnes fictives
       ----------------------------------------------------------------- */
    INSERT INTO ops.PASSAGER (nom, prenom, telephone, date_creation)
    SELECT nm.nom, pr.prenom, CONCAT('JE-', RIGHT(CONCAT('0000000', n.k), 7)),
           CAST(@date_debut AS DATETIME2(0))
    FROM #n AS n
    JOIN (VALUES (0, N'BELLO'), (1, N'ABOUBAKAR'), (2, N'NGONO'), (3, N'HAMADOU'), (4, N'MBARGA'),
                 (5, N'ALIOU'), (6, N'ATANGANA'), (7, N'OUMAROU'), (8, N'ESSOMBA'), (9, N'MOUSSA'),
                 (10, N'NJOYA'), (11, N'ONANA'), (12, N'DJIBRILLA'), (13, N'MBALLA'), (14, N'YAYA'),
                 (15, N'FOUDA'), (16, N'BOUBA'), (17, N'NANA'), (18, N'TCHOUPO'), (19, N'ADAMOU')) AS nm (i, nom)
      ON nm.i = n.k % 20
    JOIN (VALUES (0, N'Aïssatou'), (1, N'Jean'), (2, N'Fadimatou'), (3, N'Paul'), (4, N'Hawa'),
                 (5, N'Ibrahim'), (6, N'Marie'), (7, N'Moussa'), (8, N'Rachel'), (9, N'Ousmanou'),
                 (10, N'Brigitte'), (11, N'Saïdou'), (12, N'Christine'), (13, N'Abdou'), (14, N'Esther'),
                 (15, N'Hamidou'), (16, N'Pauline'), (17, N'Issa'), (18, N'Ramatou'), (19, N'Joseph')) AS pr (i, prenom)
      ON pr.i = (n.k / 20) % 20
    WHERE n.k <= 50000
    ORDER BY n.k;

    /* -----------------------------------------------------------------
       6. Billets : sièges 1 à n (n = places x remplissage) ; classe du
          siège (H07), prix de la grille du jour du départ (RG03) ;
          vendus de 30 min à 7 jours avant ; 4 % annulés (RG05),
          5 % d'absents, les autres embarqués.
       ----------------------------------------------------------------- */
    INSERT INTO ops.BILLET (num_billet, id_depart, id_passager, num_siege, classe, prix, statut,
                            canal_vente, id_agence_vente, date_vente, date_annulation, montant_rembourse)
    SELECT CONCAT('B', RIGHT(CONCAT('000000', d.id_depart), 6), '-', RIGHT(CONCAT('00', s.k), 2), '-1'),
           d.id_depart,
           1 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 1)) % 50000,
           s.k, b.classe, t.prix,
           CASE WHEN a.annule = 1 THEN 'ANNULE'
                WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 5)) % 100 < 5 THEN 'ABSENT'
                ELSE 'EMBARQUE' END,
           b.canal,
           CASE WHEN b.canal = 'GUICHET' THEN ISNULL(d.agence_dep, d.agence_arr) END,
           b.vente,
           CASE WHEN a.annule = 1 THEN a.date_annulation END,
           -- RG05, même calcul que metier.fn_montant_rembourse (vérifié à la fin) :
           -- écrit ici, il laisse SQL Server répartir la requête sur plusieurs cœurs
           CASE WHEN a.annule = 1
                THEN CAST(ROUND(t.prix * CASE WHEN DATEDIFF(MINUTE, a.date_annulation, d.depart) > 1440 THEN 0.80
                                              WHEN DATEDIFF(MINUTE, a.date_annulation, d.depart) >= 120 THEN 0.50
                                              ELSE 0.00 END, 0) AS INT) END
    FROM #dep AS d
    JOIN #n   AS s ON s.k <= d.nb_places * d.taux / 100
    CROSS APPLY (SELECT CASE WHEN s.k <= d.nb_vip THEN 'VIP' ELSE 'CLASSIQUE' END AS classe,
                        CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 2)) % 10 < 7 THEN 'GUICHET'
                             WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 2)) % 10 < 9 THEN 'WEB'
                             ELSE 'ANDROID' END AS canal,
                        DATEADD(MINUTE, -30 - metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 3)) % 10080, d.depart) AS vente) AS b
    CROSS APPLY (SELECT CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 4)) % 100 < 4 THEN 1 ELSE 0 END AS annule,
                        DATEADD(MINUTE, metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 6))
                                        % (DATEDIFF(MINUTE, b.vente, d.depart) - 5), b.vente) AS date_annulation) AS a
    JOIN ref.TARIF_LIGNE AS t
      ON t.id_ligne = d.id_ligne AND t.classe = b.classe
     AND t.date_debut <= CAST(d.depart AS DATE)
     AND (t.date_fin IS NULL OR t.date_fin >= CAST(d.depart AS DATE))
    ORDER BY d.depart, d.id_depart, s.k;

    /* Encaissements des billets : vente, puis remboursement des annulés
       Guichet : espèces 8 fois sur 10, sinon mobile money ;
       web et Android : mobile money ou carte. */
    INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement, id_billet,
                                  date_encaissement, utilisateur)
    SELECT b.id_agence_vente, o.type_operation,
           CASE o.type_operation WHEN 'VENTE_BILLET' THEN b.prix ELSE -b.montant_rembourse END,
           CASE WHEN b.canal_vente = 'GUICHET'
                THEN CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', b.id_billet, 7)) % 10 < 8 THEN 'ESPECES' ELSE 'MOBILE_MONEY' END
                ELSE CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', b.id_billet, 7)) % 10 < 7 THEN 'MOBILE_MONEY' ELSE 'CARTE' END END,
           b.id_billet,
           CASE o.type_operation WHEN 'VENTE_BILLET' THEN b.date_vente ELSE b.date_annulation END,
           N'jeu_essai'
    FROM ops.BILLET AS b
    JOIN (VALUES ('VENTE_BILLET'), ('REMBOURSEMENT')) AS o (type_operation)
      ON o.type_operation = 'VENTE_BILLET' OR (b.statut = 'ANNULE' AND b.montant_rembourse > 0)
    WHERE b.prix > 0
    ORDER BY b.id_billet, o.type_operation DESC;

    /* -----------------------------------------------------------------
       7. Colis : 4 à 12 par départ reliant deux agences, de l'agence du
          départ vers celle du terminus ; déposés 1 h à 2 jours avant,
          chargés 30 min avant, arrivés à l'heure prévue. 97 % retirés
          dans les 13 jours, les autres non retirés (RG14).
       ----------------------------------------------------------------- */
    INSERT INTO ops.COLIS (num_colis, code_retrait, id_agence_depot, id_ligne, id_ville_destination,
                           expediteur_nom, expediteur_telephone, destinataire_nom, destinataire_telephone,
                           poids_kg, valeur_declaree, montant, statut, id_depart, date_enregistrement,
                           date_chargement, date_arrivee, date_retrait, date_retour, frais_magasinage,
                           id_agence_retrait)
    SELECT CONCAT('C', RIGHT(CONCAT('0000000', ROW_NUMBER() OVER (ORDER BY d.depart, d.id_depart, s.k)), 7)),
           RIGHT(CONCAT('000000', metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 11)) % 1000000), 6),
           d.agence_dep, d.id_ligne, d.ville_arr,
           CONCAT(e.nom, N' ', e.prenom), e.telephone,
           CONCAT(r.nom, N' ', r.prenom), r.telephone,
           p.poids, p.valeur,
           metier.fn_tarif_colis(d.id_ligne, p.poids, p.valeur, CAST(p.depot AS DATE)),
           st.statut, d.id_depart, p.depot, DATEADD(MINUTE, -30, d.depart), d.arrivee,
           CASE WHEN st.statut = 'RETIRE' THEN st.retrait END,
           CASE WHEN st.statut = 'RETOURNE' THEN DATEADD(DAY, 60, d.arrivee) END,
           CASE WHEN st.statut = 'RETIRE'
                THEN metier.fn_frais_magasinage(CAST(d.arrivee AS DATE), CAST(st.retrait AS DATE)) END,
           CASE WHEN st.statut = 'RETIRE' THEN d.agence_arr END
    FROM #dep AS d
    JOIN #n   AS s ON s.k <= 4 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, 10)) % 9
    JOIN ops.PASSAGER AS e ON e.id_passager = 1 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 12)) % 50000
    JOIN ops.PASSAGER AS r ON r.id_passager = 1 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 13)) % 50000
    CROSS APPLY (SELECT CAST(CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 14)) % 100 < 50
                                  THEN 0.5 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 15)) % 450 / 100.0
                                  WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 14)) % 100 < 85
                                  THEN 5.0 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 15)) % 1500 / 100.0
                                  ELSE 20.0 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 15)) % 3000 / 100.0 END
                             AS DECIMAL(5,2)) AS poids,
                        CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 16)) % 3 = 0 THEN 0
                             ELSE (1 + metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 17)) % 40) * 5000 END AS valeur,
                        -- 1 h à 2 jours avant, jamais avant le début de la grille colis
                        DATEADD(MINUTE, -60 - metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 18))
                                % (SELECT MIN(x) FROM (VALUES (2880),
                                     (DATEDIFF(MINUTE, CAST(@date_debut AS DATETIME2(0)), d.depart) - 60)) AS m (x)),
                                d.depart) AS depot) AS p
    CROSS APPLY (SELECT DATEADD(MINUTE, metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 19)) % 18720, d.arrivee) AS retrait) AS w
    CROSS APPLY (SELECT CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', d.id_depart, s.k, 20)) % 100 < 3
                             THEN CASE WHEN DATEADD(DAY, 60, d.arrivee) < @fin_dt THEN 'RETOURNE' ELSE 'ARRIVE' END
                             WHEN w.retrait < @fin_dt THEN 'RETIRE'
                             ELSE 'ARRIVE' END AS statut,
                        w.retrait) AS st
    WHERE d.agence_dep IS NOT NULL AND d.agence_arr IS NOT NULL AND d.est_suppl = 0
    ORDER BY d.depart, d.id_depart, s.k;

    SET @max_colis = (SELECT COUNT(*) FROM ops.COLIS);
    SET @sql = CONCAT(N'ALTER SEQUENCE metier.seq_num_colis RESTART WITH ', @max_colis + 1, N';');
    EXEC sys.sp_executesql @sql;

    INSERT INTO ops.ENCAISSEMENT (id_agence, type_operation, montant, mode_paiement, id_colis,
                                  date_encaissement, utilisateur)
    SELECT c.id_agence_depot, 'COLIS', c.montant,
           CASE WHEN metier.fn_alea(@graine, CONCAT_WS('|', c.id_colis, 21)) % 100 < 85 THEN 'ESPECES' ELSE 'MOBILE_MONEY' END,
           c.id_colis, c.date_enregistrement, N'jeu_essai'
    FROM ops.COLIS AS c
    UNION ALL
    SELECT c.id_agence_retrait, 'MAGASINAGE', c.frais_magasinage, 'ESPECES', c.id_colis, c.date_retrait, N'jeu_essai'
    FROM ops.COLIS AS c
    WHERE c.frais_magasinage > 0
    ORDER BY 6, 2;                  -- par date, puis colis avant magasinage

    /* -----------------------------------------------------------------
       8. Manifestes (RG12) : remplissage = billets non annulés / places
       ----------------------------------------------------------------- */
    INSERT INTO ops.MANIFESTE (id_depart, date_generation, nb_places, nb_billets_valides, nb_absents,
                               nb_colis, poids_colis_kg, recette_billets, recette_colis, taux_remplissage)
    SELECT d.id_depart, DATEADD(MINUTE, -10, d.depart), d.nb_places,
           ISNULL(b.embarques, 0), ISNULL(b.absents, 0), ISNULL(c.nb, 0), ISNULL(c.poids, 0),
           ISNULL(b.recette, 0), ISNULL(c.recette, 0),
           CAST(100.0 * (ISNULL(b.embarques, 0) + ISNULL(b.absents, 0)) / d.nb_places AS DECIMAL(5,2))
    FROM #dep AS d
    LEFT JOIN (SELECT id_depart,
                      SUM(CASE WHEN statut = 'EMBARQUE' THEN 1 ELSE 0 END) AS embarques,
                      SUM(CASE WHEN statut = 'ABSENT' THEN 1 ELSE 0 END)   AS absents,
                      SUM(CASE WHEN statut <> 'ANNULE' THEN prix ELSE 0 END) AS recette
               FROM ops.BILLET GROUP BY id_depart) AS b ON b.id_depart = d.id_depart
    LEFT JOIN (SELECT id_depart, COUNT(*) AS nb, SUM(poids_kg) AS poids, SUM(montant) AS recette
               FROM ops.COLIS GROUP BY id_depart) AS c ON c.id_depart = d.id_depart;

    /* -----------------------------------------------------------------
       9. Arrêtés de caisse (RG15) : chaque agence, chaque jour où elle a
          encaissé des espèces. Compté = théorique, sauf 12 jours (un tous
          les 61 jours, à tour de rôle dans les agences) avec un écart de
          5 500 à 20 400 FCFA, et quelques petits écarts sans alerte.
       ----------------------------------------------------------------- */
    INSERT INTO ops.ARRETE_CAISSE (id_agence, date_caisse, montant_theorique, montant_compte,
                                   date_arrete, arrete_par)
    SELECT j.id_agence, j.jour, j.theorique,
           j.theorique + CASE
               WHEN DATEDIFF(DAY, @date_debut, j.jour) % 61 = 17
                    AND j.rang_agence = (DATEDIFF(DAY, @date_debut, j.jour) / 61) % 6 + 1
                    THEN CASE WHEN j.theorique > 30000 AND metier.fn_alea(@graine, CONCAT_WS('|', j.id_agence, j.jour, 1)) % 2 = 0
                              THEN -1 ELSE 1 END
                         * (5500 + metier.fn_alea(@graine, CONCAT_WS('|', j.id_agence, j.jour, 2)) % 150 * 100)
               WHEN metier.fn_alea(@graine, CONCAT_WS('|', j.id_agence, j.jour, 3)) % 50 = 0 AND j.theorique > 5000
                    THEN -(100 + metier.fn_alea(@graine, CONCAT_WS('|', j.id_agence, j.jour, 4)) % 40 * 100)
               ELSE 0 END,
           DATEADD(HOUR, 20, CAST(j.jour AS DATETIME2(0))),
           CONCAT(N'chef_', LOWER(j.code_agence))
    FROM (SELECT e.id_agence, a.code_agence, CAST(e.date_encaissement AS DATE) AS jour,
                 SUM(e.montant) AS theorique,
                 DENSE_RANK() OVER (ORDER BY e.id_agence) AS rang_agence
          FROM ops.ENCAISSEMENT AS e
          JOIN ref.AGENCE AS a ON a.id_agence = e.id_agence
          WHERE e.mode_paiement = 'ESPECES' AND e.date_encaissement < @fin_dt
          GROUP BY e.id_agence, a.code_agence, CAST(e.date_encaissement AS DATE)) AS j
    ORDER BY j.jour, j.id_agence;

    UPDATE e
    SET e.id_arrete = a.id_arrete
    FROM ops.ENCAISSEMENT AS e
    JOIN ops.ARRETE_CAISSE AS a
      ON a.id_agence = e.id_agence AND a.date_caisse = CAST(e.date_encaissement AS DATE)
    WHERE e.mode_paiement = 'ESPECES';

    /* -----------------------------------------------------------------
       10. Alertes : traitées si elles ont plus de 15 jours à @date_fin,
           ouvertes sinon (les plus récentes restent à traiter).
       ----------------------------------------------------------------- */
    INSERT INTO ops.ALERTE (type_alerte, message, id_depart, id_colis, id_arrete, id_agence,
                            date_alerte, statut, date_traitement)
    SELECT x.type_alerte, x.message, x.id_depart, x.id_colis, x.id_arrete, x.id_agence, x.date_alerte,
           CASE WHEN x.date_alerte < DATEADD(DAY, -15, @fin_dt) THEN 'TRAITEE' ELSE 'OUVERTE' END,
           CASE WHEN x.date_alerte < DATEADD(DAY, -15, @fin_dt) THEN DATEADD(DAY, 1, x.date_alerte) END
    FROM (
        -- RG13 : remplissage faible à H-2
        SELECT 'REMPLISSAGE_FAIBLE' AS type_alerte,
               CONCAT(N'Départ ', d.id_depart, N' rempli à ', m.taux_remplissage, N' % à H-2.') AS message,
               d.id_depart, CAST(NULL AS INT) AS id_colis, CAST(NULL AS INT) AS id_arrete,
               ISNULL(d.agence_dep, d.agence_arr) AS id_agence, DATEADD(HOUR, -2, d.depart) AS date_alerte
        FROM #dep AS d JOIN ops.MANIFESTE AS m ON m.id_depart = d.id_depart
        WHERE m.taux_remplissage < 30
        UNION ALL
        -- RG13 : départ complet avant H-2
        SELECT 'DEPART_COMPLET',
               CASE WHEN s.id_depart IS NOT NULL
                    THEN CONCAT(N'Départ ', d.id_depart, N' complet avant H-2 : départ supplémentaire ', s.id_depart, N' programmé.')
                    ELSE CONCAT(N'Départ ', d.id_depart, N' complet avant H-2 : aucun car ou chauffeur libre pour un départ supplémentaire.') END,
               d.id_depart, NULL, NULL, ISNULL(d.agence_dep, d.agence_arr), DATEADD(HOUR, -6, d.depart)
        FROM #dep AS d
        LEFT JOIN ops.DEPART AS s ON s.id_depart_initial = d.id_depart
        WHERE d.taux >= 100 AND d.est_suppl = 0
        UNION ALL
        -- RG14 : colis non retiré depuis 30 jours
        SELECT 'COLIS_SOUFFRANCE',
               CONCAT(N'Colis ', c.num_colis, N' arrivé le ', CONVERT(CHAR(10), c.date_arrivee, 103), N', non retiré depuis 30 jours.'),
               NULL, c.id_colis, NULL, c.id_agence_depot, DATEADD(DAY, 30, c.date_arrivee)
        FROM ops.COLIS AS c
        WHERE c.statut IN ('ARRIVE', 'RETOURNE') AND DATEADD(DAY, 30, c.date_arrivee) < @fin_dt
        UNION ALL
        -- RG14 : retour à l'expéditeur à 60 jours
        SELECT 'COLIS_RETOUR',
               CONCAT(N'Colis ', c.num_colis, N' non retiré depuis le ', CONVERT(CHAR(10), c.date_arrivee, 103), N' : retourné à l''expéditeur.'),
               NULL, c.id_colis, NULL, c.id_agence_depot, c.date_retour
        FROM ops.COLIS AS c
        WHERE c.statut = 'RETOURNE'
        UNION ALL
        -- RG15 : écart de caisse de plus de 5 000 FCFA
        SELECT 'ECART',
               CONCAT(N'Écart de caisse de ', a.ecart, N' FCFA le ', CONVERT(CHAR(10), a.date_caisse, 103),
                      N' (théorique ', a.montant_theorique, N', compté ', a.montant_compte, N').'),
               NULL, NULL, a.id_arrete, a.id_agence, a.date_arrete
        FROM ops.ARRETE_CAISSE AS a
        WHERE ABS(a.ecart) > 5000
    ) AS x;

    /* -----------------------------------------------------------------
       11. RG16 : objectif mensuel de chaque ligne. Fixé par la direction
           autour de la recette billets du mois (entre -8 % et +10 %,
           arrondi à 10 000 FCFA) : certains mois sont atteints, d'autres
           non. Décembre 2026 : recette de décembre 2025 + 5 %.
       ----------------------------------------------------------------- */
    INSERT INTO ops.OBJECTIF_LIGNE (id_ligne, annee, mois, montant_objectif)
    SELECT r.id_ligne, r.annee, r.mois,
           CAST(ROUND(CAST(r.recette AS BIGINT) * (92 + metier.fn_alea(@graine, CONCAT_WS('|', r.id_ligne, r.annee, r.mois)) % 19) / 100.0, -4) AS INT)
    FROM (SELECT d.id_ligne, YEAR(d.depart) AS annee, MONTH(d.depart) AS mois, SUM(m.recette_billets) AS recette
          FROM #dep AS d JOIN ops.MANIFESTE AS m ON m.id_depart = d.id_depart
          GROUP BY d.id_ligne, YEAR(d.depart), MONTH(d.depart)) AS r
    WHERE r.recette > 0;

    INSERT INTO ops.OBJECTIF_LIGNE (id_ligne, annee, mois, montant_objectif)
    SELECT o.id_ligne, YEAR(DATEADD(MONTH, 1, @date_fin)), MONTH(DATEADD(MONTH, 1, @date_fin)),
           CAST(ROUND(o.montant_objectif * 1.05, -4) AS INT)
    FROM ops.OBJECTIF_LIGNE AS o
    WHERE o.annee = YEAR(DATEADD(MONTH, -11, @date_fin)) AND o.mois = MONTH(DATEADD(MONTH, -11, @date_fin));

    COMMIT TRANSACTION;
END;
GO

/* ---------------------------------------------------------------------
   Lancement et contrôles du cahier des charges
   --------------------------------------------------------------------- */
DECLARE @debut DATETIME2(3) = SYSDATETIME();
EXEC metier.p_generer_jeu_essai @graine = 2026;

DECLARE @departs INT  = (SELECT COUNT(*) FROM ops.DEPART),
        @suppl INT    = (SELECT COUNT(*) FROM ops.DEPART WHERE est_supplementaire = 1),
        @billets INT  = (SELECT COUNT(*) FROM ops.BILLET),
        @colis INT    = (SELECT COUNT(*) FROM ops.COLIS),
        @annules DECIMAL(5,2) = (SELECT 100.0 * SUM(CASE WHEN statut = 'ANNULE' THEN 1 ELSE 0 END) / COUNT(*) FROM ops.BILLET),
        @remplissage DECIMAL(5,2) = (SELECT AVG(taux_remplissage) FROM ops.MANIFESTE),
        @non_retires DECIMAL(5,2) = (SELECT 100.0 * SUM(CASE WHEN statut IN ('ARRIVE', 'RETOURNE')
                                                              AND date_arrivee < '2026-10-31' THEN 1 ELSE 0 END)
                                            / NULLIF(SUM(CASE WHEN date_arrivee < '2026-10-31' THEN 1 ELSE 0 END), 0) FROM ops.COLIS),
        @ecarts INT   = (SELECT COUNT(*) FROM ops.ARRETE_CAISSE WHERE ABS(ecart) > 5000),
        @objectifs INT = (SELECT COUNT(*) FROM ops.OBJECTIF_LIGNE);

DECLARE @rembourse_faux INT = (SELECT COUNT(*) FROM ops.BILLET AS b JOIN ops.DEPART AS d ON d.id_depart = b.id_depart
                               WHERE b.statut = 'ANNULE'
                                 AND b.montant_rembourse <> metier.fn_montant_rembourse(b.prix, d.date_heure_depart, b.date_annulation));
PRINT CONCAT(N'11 - Jeu d''essai : ', @departs, N' départs (dont ', @suppl, N' supplémentaires), ',
             @billets, N' billets, ', @colis, N' colis, ', @objectifs, N' objectifs mensuels.');
PRINT CONCAT(N'     annulations ', @annules, N' %, remplissage moyen ', @remplissage, N' %, colis non retirés ',
             @non_retires, N' %, ', @ecarts, N' écarts de caisse > 5 000 FCFA ; ',
             DATEDIFF(SECOND, @debut, SYSDATETIME()), N' s.');

IF @departs < 9000 OR @billets < 300000 OR @colis < 60000 OR @ecarts < 8
   OR @annules NOT BETWEEN 3 AND 5 OR @remplissage NOT BETWEEN 55 AND 85 OR @rembourse_faux <> 0
    THROW 50000, N'11 - Le jeu d''essai ne respecte pas les volumes du cahier des charges.', 1;
GO
