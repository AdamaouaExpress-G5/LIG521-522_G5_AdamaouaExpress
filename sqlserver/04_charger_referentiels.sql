/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 04 : chargement des référentiels (schéma ref)
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L1 (référentiels chargés), utilisé par la revue du 29/12
   Prérequis : 01_creer_base.sql, 02_creer_schemas.sql, 03_creer_tables.sql
   Relançable : oui. Chaque ligne est insérée seulement si sa clé métier
               (nom de ville, code agence, code ligne, immatriculation,
               matricule, ligne + classe + date de début...) n'existe pas.
               Rien n'est modifié ni supprimé : pas d'écriture parasite
               dans l'audit des tarifs et des cars (RG17).
   ---------------------------------------------------------------------
   Contenu : 8 villes, 6 agences, 8 lignes et leurs arrêts, 18 cars,
             26 chauffeurs (comme le cahier des charges), grille billets
             historisée (depuis le 01/12/2024, +500 FCFA au 01/07/2026),
             grille colis en 3 tranches de poids.
   Sert aux tests :
     T01 siège 14 en CLASSIQUE sur Ngaoundéré-Garoua : 5 000 FCFA pour un
         départ avant le 01/07/2026, 5 500 FCFA à partir du 01/07/2026
     T02 même siège revendu (cars de 70 places)
     T03 vente 10 min avant le départ (n'importe quelle ligne active)
     T04 chauffeur reparti 5 h après son arrivée (6 chauffeurs actifs)
     T06 colis de 12 kg sur Ngaoundéré-Yaoundé : forfait 5-20 kg = 5 000
     T07 colis pour Maroua sur Ngaoundéré-Yaoundé : Maroua n'est pas un
         arrêt de cette ligne
   Hypothèses de ce script (à confirmer avec la grille du cahier des
   charges, voir docs/MCD_MLD_L1.md) :
     H14 Les 8 lignes : 5 lignes tarifées par la grille du cahier des
         charges (Ngaoundéré-Garoua, Ngaoundéré-Yaoundé, Garoua-Maroua,
         Yaoundé-Douala, Ngaoundéré-Meiganga) et 3 lignes ajoutées par
         hypothèse, prix compris : Ngaoundéré-Maroua, Ngaoundéré-Bertoua,
         Ngaoundéré-Tibati. Durées et arrêts intermédiaires approchés.
     H15 Prix et distances des 5 lignes tarifées alignés sur la grille du
         cahier des charges (section VI), relue par Murphy sur la PR #12.
     H16 La grille démarre le 01/12/2024, début du jeu d'essai. La hausse
         de 500 FCFA du 01/07/2026 vaut pour les deux classes ; la grille
         colis ne change pas à cette date.
     H17 4 sièges par rangée et rangées 1 à 3 en VIP (RG03) : 12 places
         VIP par grand car (H07), aucune sur le minibus de 30 places.
     H18 6 agences (cahier des charges) : Ngaoundéré, Garoua, Maroua,
         Bertoua, Yaoundé, Douala. Meiganga et Tibati sont des arrêts
         sans agence : un colis ne peut pas y être retiré (RG07, 50004).
   Téléphones laissés à NULL : pas de numéro inventé qui pourrait exister.
   ===================================================================== */
USE AdamaouaExpress;
GO

SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
SET XACT_ABORT ON;      -- une erreur annule tout le chargement
GO

BEGIN TRANSACTION;

/* ---------------------------------------------------------------------
   1. VILLES
   -------------------------------------------------------------------- */
INSERT INTO ref.VILLE (nom_ville, region)
SELECT v.nom_ville, v.region
FROM (VALUES
    (N'Ngaoundéré', N'Adamaoua'),
    (N'Meiganga',   N'Adamaoua'),
    (N'Tibati',     N'Adamaoua'),
    (N'Garoua',     N'Nord'),
    (N'Maroua',     N'Extrême-Nord'),
    (N'Bertoua',    N'Est'),
    (N'Yaoundé',    N'Centre'),
    (N'Douala',     N'Littoral')
) AS v (nom_ville, region)
WHERE NOT EXISTS (SELECT 1 FROM ref.VILLE AS x WHERE x.nom_ville = v.nom_ville);

/* ---------------------------------------------------------------------
   2. AGENCES : 6, comme le cahier des charges. Meiganga et Tibati sont
      des arrêts sans agence (H18) : on n'y vend pas au guichet et on n'y
      retire pas de colis.
   --------------------------------------------------------------------- */
INSERT INTO ref.AGENCE (code_agence, nom_agence, id_ville, adresse)
SELECT a.code_agence, a.nom_agence, vi.id_ville, a.adresse
FROM (VALUES
    ('AG-NGA', N'Agence de Ngaoundéré (siège)', N'Ngaoundéré', N'Gare routière, Ngaoundéré'),
    ('AG-GAR', N'Agence de Garoua',             N'Garoua',     N'Gare routière, Garoua'),
    ('AG-MAR', N'Agence de Maroua',             N'Maroua',     N'Gare routière, Maroua'),
    ('AG-BER', N'Agence de Bertoua',            N'Bertoua',    N'Centre-ville, Bertoua'),
    ('AG-YDE', N'Agence de Yaoundé',            N'Yaoundé',    N'Gare routière, Yaoundé'),
    ('AG-DLA', N'Agence de Douala',             N'Douala',     N'Gare routière, Douala')
) AS a (code_agence, nom_agence, nom_ville, adresse)
JOIN ref.VILLE AS vi ON vi.nom_ville = a.nom_ville
WHERE NOT EXISTS (SELECT 1 FROM ref.AGENCE AS x WHERE x.code_agence = a.code_agence);

/* ---------------------------------------------------------------------
   3. LIGNES (H04 : chaque ligne est exploitée dans les deux sens)
   --------------------------------------------------------------------- */
INSERT INTO ref.LIGNE (code_ligne, libelle, id_ville_depart, id_ville_arrivee,
                       distance_km, duree_prevue_min)
SELECT l.code_ligne, l.libelle, vd.id_ville, va.id_ville, l.distance_km, l.duree_prevue_min
FROM (VALUES
    ('NGA-GAR', N'Ngaoundéré-Garoua',   N'Ngaoundéré', N'Garoua',  290,  300),
    ('NGA-MAR', N'Ngaoundéré-Maroua',   N'Ngaoundéré', N'Maroua',  500,  540),
    ('GAR-MAR', N'Garoua-Maroua',       N'Garoua',     N'Maroua',  210,  210),
    ('NGA-YDE', N'Ngaoundéré-Yaoundé',  N'Ngaoundéré', N'Yaoundé', 600,  660),
    ('NGA-BER', N'Ngaoundéré-Bertoua',  N'Ngaoundéré', N'Bertoua', 460,  480),
    ('NGA-MEI', N'Ngaoundéré-Meiganga', N'Ngaoundéré', N'Meiganga',150,  180),
    ('NGA-TIB', N'Ngaoundéré-Tibati',   N'Ngaoundéré', N'Tibati',  230,  270),
    ('YDE-DLA', N'Yaoundé-Douala',      N'Yaoundé',    N'Douala',  240,  240)
) AS l (code_ligne, libelle, ville_depart, ville_arrivee, distance_km, duree_prevue_min)
JOIN ref.VILLE AS vd ON vd.nom_ville = l.ville_depart
JOIN ref.VILLE AS va ON va.nom_ville = l.ville_arrivee
WHERE NOT EXISTS (SELECT 1 FROM ref.LIGNE AS x WHERE x.code_ligne = l.code_ligne);

/* ---------------------------------------------------------------------
   4. ARRÊTS (H06 : terminus compris). Sert à RG07 : un colis ne se
      charge que sur un départ dont la ligne dessert sa destination.
   --------------------------------------------------------------------- */
INSERT INTO ref.ARRET (id_ligne, id_ville, ordre, km_depuis_origine)
SELECT li.id_ligne, vi.id_ville, r.ordre, r.km
FROM (VALUES
    ('NGA-GAR', N'Ngaoundéré', 1,   0), ('NGA-GAR', N'Garoua',   2, 290),
    ('NGA-MAR', N'Ngaoundéré', 1,   0), ('NGA-MAR', N'Garoua',   2, 290), ('NGA-MAR', N'Maroua',  3, 500),
    ('GAR-MAR', N'Garoua',     1,   0), ('GAR-MAR', N'Maroua',   2, 210),
    ('NGA-YDE', N'Ngaoundéré', 1,   0), ('NGA-YDE', N'Tibati',   2, 230), ('NGA-YDE', N'Yaoundé', 3, 600),
    ('NGA-BER', N'Ngaoundéré', 1,   0), ('NGA-BER', N'Meiganga', 2, 150), ('NGA-BER', N'Bertoua', 3, 460),
    ('NGA-MEI', N'Ngaoundéré', 1,   0), ('NGA-MEI', N'Meiganga', 2, 150),
    ('NGA-TIB', N'Ngaoundéré', 1,   0), ('NGA-TIB', N'Tibati',   2, 230),
    ('YDE-DLA', N'Yaoundé',    1,   0), ('YDE-DLA', N'Douala',   2, 240)
) AS r (code_ligne, nom_ville, ordre, km)
JOIN ref.LIGNE AS li ON li.code_ligne = r.code_ligne
JOIN ref.VILLE AS vi ON vi.nom_ville  = r.nom_ville
WHERE NOT EXISTS (SELECT 1 FROM ref.ARRET AS x
                  WHERE x.id_ligne = li.id_ligne AND x.ordre = r.ordre);

/* ---------------------------------------------------------------------
   5. CARS
      Sièges 1 à nb_places_vip en VIP, le reste en classique (H07, H17).
      Le siège 14 de T01 est donc CLASSIQUE sur les cars de 60 et 70 places.
      AD-106-AX en maintenance : sert au refus de RG01 (car non DISPONIBLE)
      et à l'audit RG17 quand il repassera DISPONIBLE.
      AD-105-AX, minibus à petite soute : sert à dépasser la soute (RG07).
   --------------------------------------------------------------------- */
INSERT INTO ref.CAR (immatriculation, marque, modele, nb_places, nb_places_vip,
                     capacite_soute_kg, statut, id_agence_rattachement, date_mise_service)
SELECT c.immatriculation, c.marque, c.modele, c.nb_places, c.nb_places_vip,
       c.capacite_soute_kg, c.statut, ag.id_agence, c.date_mise_service
FROM (VALUES
    ('AD-101-AX', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-NGA', CAST('2023-03-01' AS DATE)),
    ('AD-102-AX', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-NGA', CAST('2023-03-01' AS DATE)),
    ('AD-103-AX', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-NGA', CAST('2024-01-15' AS DATE)),
    ('NO-204-BK', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-GAR', CAST('2022-09-10' AS DATE)),
    ('CE-305-CF', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-YDE', CAST('2024-06-01' AS DATE)),
    ('AD-105-AX', N'Toyota',    N'Coaster',  30,  0,  300.00, 'DISPONIBLE',     'AG-NGA', CAST('2021-05-20' AS DATE)),
    ('AD-106-AX', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'EN_MAINTENANCE', 'AG-NGA', CAST('2020-11-02' AS DATE)),
    -- 11 cars de plus pour atteindre les 18 du cahier des charges (jeu d'essai)
    ('AD-107-AX', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-NGA', CAST('2023-07-01' AS DATE)),
    ('AD-108-AX', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-NGA', CAST('2023-07-01' AS DATE)),
    ('AD-109-AX', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-NGA', CAST('2024-02-01' AS DATE)),
    ('NO-205-BK', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-GAR', CAST('2023-01-15' AS DATE)),
    ('NO-206-BK', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-GAR', CAST('2024-03-10' AS DATE)),
    ('EN-401-MR', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-MAR', CAST('2023-05-20' AS DATE)),
    ('ES-501-BT', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-BER', CAST('2023-09-01' AS DATE)),
    ('CE-306-CF', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-YDE', CAST('2022-12-01' AS DATE)),
    ('CE-307-CF', N'King Long', N'XMQ6127',  60, 12, 1200.00, 'DISPONIBLE',     'AG-YDE', CAST('2024-04-15' AS DATE)),
    ('LT-601-DL', N'Yutong',    N'ZK6122H',  70, 12, 1500.00, 'DISPONIBLE',     'AG-DLA', CAST('2023-02-01' AS DATE)),
    ('LT-602-DL', N'Toyota',    N'Coaster',  30,  0,  300.00, 'DISPONIBLE',     'AG-DLA', CAST('2022-06-01' AS DATE))
) AS c (immatriculation, marque, modele, nb_places, nb_places_vip,
        capacite_soute_kg, statut, code_agence, date_mise_service)
JOIN ref.AGENCE AS ag ON ag.code_agence = c.code_agence
WHERE NOT EXISTS (SELECT 1 FROM ref.CAR AS x WHERE x.immatriculation = c.immatriculation);

/* ---------------------------------------------------------------------
   6. CHAUFFEURS
      5 chauffeurs actifs (T04 a besoin d'au moins deux départs pour le
      même chauffeur) et 1 inactif pour le refus de RG01.
   --------------------------------------------------------------------- */
INSERT INTO ref.CHAUFFEUR (matricule, nom, prenom, numero_permis, id_agence, actif)
SELECT ch.matricule, ch.nom, ch.prenom, ch.numero_permis, ag.id_agence, ch.actif
FROM (VALUES
    ('CH-001', N'BELLO',    N'Ahmadou',  'PC-AD-2015-00101', 'AG-NGA', 1),
    ('CH-002', N'ABOUBAKAR', N'Moussa',  'PC-AD-2016-00102', 'AG-NGA', 1),
    ('CH-003', N'NGONO',    N'Paul',     'PC-CE-2014-00103', 'AG-YDE', 1),
    ('CH-004', N'HAMADOU',  N'Issa',     'PC-NO-2017-00104', 'AG-GAR', 1),
    ('CH-005', N'MBARGA',   N'Joseph',   'PC-AD-2018-00105', 'AG-NGA', 1),
    ('CH-006', N'DJIBRILLA', N'Oumarou', 'PC-AD-2012-00106', 'AG-NGA', 0),
    -- 20 chauffeurs de plus pour atteindre les 26 du cahier des charges :
    -- le jeu d'essai fait rouler plus de 12 départs par jour (RG01, 8 h de repos)
    ('CH-007', N'ALIOUM',    N'Saïdou',   'PC-AD-2015-00107', 'AG-NGA', 1),
    ('CH-008', N'OUSMANOU',  N'Hamidou',  'PC-AD-2016-00108', 'AG-NGA', 1),
    ('CH-009', N'NDJIDDA',   N'Abdou',    'PC-AD-2017-00109', 'AG-NGA', 1),
    ('CH-010', N'YAYA',      N'Mohamadou','PC-AD-2013-00110', 'AG-NGA', 1),
    ('CH-011', N'BOUBA',     N'Adamou',   'PC-AD-2019-00111', 'AG-NGA', 1),
    ('CH-012', N'SALI',      N'Ibrahim',  'PC-AD-2014-00112', 'AG-NGA', 1),
    ('CH-013', N'MOUSSA',    N'Daouda',   'PC-NO-2015-00113', 'AG-GAR', 1),
    ('CH-014', N'HAYATOU',   N'Bakari',   'PC-NO-2016-00114', 'AG-GAR', 1),
    ('CH-015', N'GAMBO',     N'Souley',   'PC-NO-2018-00115', 'AG-GAR', 1),
    ('CH-016', N'ABDOULAYE', N'Ali',      'PC-EN-2014-00116', 'AG-MAR', 1),
    ('CH-017', N'DAIROU',    N'Bouba',    'PC-EN-2017-00117', 'AG-MAR', 1),
    ('CH-018', N'MBALLA',    N'Pierre',   'PC-ES-2015-00118', 'AG-BER', 1),
    ('CH-019', N'NGOA',      N'Martin',   'PC-ES-2019-00119', 'AG-BER', 1),
    ('CH-020', N'ATANGANA',  N'Jean',     'PC-CE-2013-00120', 'AG-YDE', 1),
    ('CH-021', N'ESSOMBA',   N'Luc',      'PC-CE-2016-00121', 'AG-YDE', 1),
    ('CH-022', N'OWONA',     N'Thomas',   'PC-CE-2018-00122', 'AG-YDE', 1),
    ('CH-023', N'ONANA',     N'Simon',    'PC-CE-2014-00123', 'AG-YDE', 1),
    ('CH-024', N'EKWALLA',   N'Samuel',   'PC-LT-2015-00124', 'AG-DLA', 1),
    ('CH-025', N'NJOYA',     N'Ibrahim',  'PC-LT-2017-00125', 'AG-DLA', 1),
    ('CH-026', N'KOUM',      N'André',    'PC-LT-2019-00126', 'AG-DLA', 1)
) AS ch (matricule, nom, prenom, numero_permis, code_agence, actif)
JOIN ref.AGENCE AS ag ON ag.code_agence = ch.code_agence
WHERE NOT EXISTS (SELECT 1 FROM ref.CHAUFFEUR AS x WHERE x.matricule = ch.matricule);

/* ---------------------------------------------------------------------
   7. GRILLE BILLETS (RG03), historisée
      Période 1 : du 01/12/2024 au 30/06/2026 (date_fin incluse)
      Période 2 : à partir du 01/07/2026, +500 FCFA (date_fin NULL)
      Les deux périodes se suivent sans trou ni chevauchement.
      Grille du cahier des charges pour les 5 lignes tarifées (H15) ;
      NGA-MAR, NGA-BER et NGA-TIB : prix supposés (H14).
   --------------------------------------------------------------------- */
DECLARE @hausse INT = 500;

;WITH grille (code_ligne, prix_classique, prix_vip) AS (
    SELECT * FROM (VALUES
        ('NGA-GAR',  5000,  7000),
        ('NGA-MAR',  8000, 11000),
        ('GAR-MAR',  4000,  6000),
        ('NGA-YDE', 10000, 15000),
        ('NGA-BER',  7500, 10000),
        ('NGA-MEI',  3000,  4500),
        ('NGA-TIB',  4000,  5500),
        ('YDE-DLA',  4000,  6500)
    ) AS g (code_ligne, prix_classique, prix_vip)
),
tarifs (code_ligne, classe, prix, date_debut, date_fin) AS (
    SELECT code_ligne, 'CLASSIQUE', prix_classique,           CAST('2024-12-01' AS DATE), CAST('2026-06-30' AS DATE) FROM grille
    UNION ALL
    SELECT code_ligne, 'VIP',       prix_vip,                 CAST('2024-12-01' AS DATE), CAST('2026-06-30' AS DATE) FROM grille
    UNION ALL
    SELECT code_ligne, 'CLASSIQUE', prix_classique + @hausse, CAST('2026-07-01' AS DATE), CAST(NULL AS DATE)         FROM grille
    UNION ALL
    SELECT code_ligne, 'VIP',       prix_vip + @hausse,       CAST('2026-07-01' AS DATE), CAST(NULL AS DATE)         FROM grille
)
INSERT INTO ref.TARIF_LIGNE (id_ligne, classe, prix, date_debut, date_fin)
SELECT li.id_ligne, t.classe, t.prix, t.date_debut, t.date_fin
FROM tarifs AS t
JOIN ref.LIGNE AS li ON li.code_ligne = t.code_ligne
WHERE NOT EXISTS (SELECT 1 FROM ref.TARIF_LIGNE AS x
                  WHERE x.id_ligne = li.id_ligne AND x.classe = t.classe
                    AND x.date_debut = t.date_debut);

/* ---------------------------------------------------------------------
   8. GRILLE COLIS (RG06), par ligne et tranche de poids
      Tranches : 0-5, 5-20, 20-50 kg (minimum exclu, maximum inclus).
      Valable depuis le 01/12/2024, sans date de fin (H16).
      Grille du cahier des charges pour les 5 lignes tarifées (H15) ;
      NGA-MAR, NGA-BER et NGA-TIB : forfaits supposés (H14).
   --------------------------------------------------------------------- */
;WITH grille (code_ligne, f_0_5, f_5_20, f_20_50) AS (
    SELECT * FROM (VALUES
        ('NGA-GAR', 1500, 3000, 6000),
        ('NGA-MAR', 2000, 4000, 7500),
        ('GAR-MAR', 1500, 2500, 5000),
        ('NGA-YDE', 2500, 5000, 10000),
        ('NGA-BER', 2000, 4000, 7500),
        ('NGA-MEI', 1000, 2000, 4000),
        ('NGA-TIB', 1000, 2500, 4500),
        ('YDE-DLA', 1500, 3000, 6000)
    ) AS g (code_ligne, f_0_5, f_5_20, f_20_50)
),
tranches (code_ligne, poids_min_kg, poids_max_kg, forfait) AS (
    SELECT code_ligne, CAST( 0 AS DECIMAL(5,2)), CAST( 5 AS DECIMAL(5,2)), f_0_5   FROM grille
    UNION ALL
    SELECT code_ligne, CAST( 5 AS DECIMAL(5,2)), CAST(20 AS DECIMAL(5,2)), f_5_20  FROM grille
    UNION ALL
    SELECT code_ligne, CAST(20 AS DECIMAL(5,2)), CAST(50 AS DECIMAL(5,2)), f_20_50 FROM grille
)
INSERT INTO ref.TARIF_COLIS (id_ligne, poids_min_kg, poids_max_kg, forfait, date_debut, date_fin)
SELECT li.id_ligne, t.poids_min_kg, t.poids_max_kg, t.forfait, CAST('2024-12-01' AS DATE), NULL
FROM tranches AS t
JOIN ref.LIGNE AS li ON li.code_ligne = t.code_ligne
WHERE NOT EXISTS (SELECT 1 FROM ref.TARIF_COLIS AS x
                  WHERE x.id_ligne = li.id_ligne AND x.poids_min_kg = t.poids_min_kg
                    AND x.date_debut = CAST('2024-12-01' AS DATE));

COMMIT TRANSACTION;
GO

/* ---------------------------------------------------------------------
   9. CONTRÔLES : le script s'arrête (erreur 50000) si un chiffre attendu
      par les tests manque. Ce ne sont pas les codes métier 50001-50009.
   --------------------------------------------------------------------- */
DECLARE @nb_villes INT     = (SELECT COUNT(*) FROM ref.VILLE),
        @nb_lignes INT     = (SELECT COUNT(*) FROM ref.LIGNE),
        @nb_cars_dispo INT = (SELECT COUNT(*) FROM ref.CAR WHERE statut = 'DISPONIBLE'),
        @nb_chauffeurs INT = (SELECT COUNT(*) FROM ref.CHAUFFEUR WHERE actif = 1);

-- T01 : 5 000 FCFA la veille de la hausse, 5 500 le jour de la hausse
DECLARE @prix_t01_avant INT = (
    SELECT t.prix FROM ref.TARIF_LIGNE AS t JOIN ref.LIGNE AS l ON l.id_ligne = t.id_ligne
    WHERE l.code_ligne = 'NGA-GAR' AND t.classe = 'CLASSIQUE'
      AND t.date_debut <= '2026-06-30' AND (t.date_fin IS NULL OR t.date_fin >= '2026-06-30'));
DECLARE @prix_t01_apres INT = (
    SELECT t.prix FROM ref.TARIF_LIGNE AS t JOIN ref.LIGNE AS l ON l.id_ligne = t.id_ligne
    WHERE l.code_ligne = 'NGA-GAR' AND t.classe = 'CLASSIQUE'
      AND t.date_debut <= '2026-07-01' AND (t.date_fin IS NULL OR t.date_fin >= '2026-07-01'));

-- Jeu d'essai : un tarif existe dès le 01/12/2024 pour chaque ligne et chaque classe
DECLARE @lignes_sans_tarif_debut INT = (
    SELECT COUNT(*) FROM ref.LIGNE AS l CROSS JOIN (VALUES ('CLASSIQUE'), ('VIP')) AS c (classe)
    WHERE NOT EXISTS (SELECT 1 FROM ref.TARIF_LIGNE AS t
                      WHERE t.id_ligne = l.id_ligne AND t.classe = c.classe
                        AND t.date_debut <= '2024-12-01'
                        AND (t.date_fin IS NULL OR t.date_fin >= '2024-12-01')));

-- T06 : forfait de la tranche d'un colis de 12 kg sur Ngaoundéré-Yaoundé
DECLARE @forfait_t06 INT = (
    SELECT t.forfait FROM ref.TARIF_COLIS AS t JOIN ref.LIGNE AS l ON l.id_ligne = t.id_ligne
    WHERE l.code_ligne = 'NGA-YDE' AND 12 > t.poids_min_kg AND 12 <= t.poids_max_kg
      AND t.date_fin IS NULL);

-- T07 : Maroua ne doit pas être un arrêt de Ngaoundéré-Yaoundé
DECLARE @maroua_sur_nga_yde INT = (
    SELECT COUNT(*) FROM ref.ARRET AS a
    JOIN ref.LIGNE AS l ON l.id_ligne = a.id_ligne
    JOIN ref.VILLE AS v ON v.id_ville = a.id_ville
    WHERE l.code_ligne = 'NGA-YDE' AND v.nom_ville = N'Maroua');

-- Périodes de tarif qui se chevauchent (doit être 0)
DECLARE @chevauchements INT = (
    SELECT COUNT(*) FROM ref.TARIF_LIGNE AS a
    JOIN ref.TARIF_LIGNE AS b
      ON  b.id_ligne = a.id_ligne AND b.classe = a.classe
      AND b.id_tarif_ligne > a.id_tarif_ligne
      AND a.date_debut <= ISNULL(b.date_fin, '9999-12-31')
      AND b.date_debut <= ISNULL(a.date_fin, '9999-12-31'));

IF @nb_villes < 8 OR @nb_lignes < 8 OR @nb_cars_dispo < 2 OR @nb_chauffeurs < 2
   OR (SELECT COUNT(*) FROM ref.AGENCE) <> 6 OR (SELECT COUNT(*) FROM ref.CAR) <> 18
   OR ISNULL(@prix_t01_avant, 0) <> 5000 OR ISNULL(@prix_t01_apres, 0) <> 5500
   OR ISNULL(@forfait_t06, 0) <> 5000 OR @maroua_sur_nga_yde <> 0 OR @chevauchements <> 0
   OR @lignes_sans_tarif_debut <> 0
    THROW 50000, N'04 - Contrôle des référentiels en échec : voir les comptes ci-dessous.', 1;

DECLARE @nb_agences INT    = (SELECT COUNT(*) FROM ref.AGENCE),
        @nb_arrets INT     = (SELECT COUNT(*) FROM ref.ARRET),
        @nb_cars INT       = (SELECT COUNT(*) FROM ref.CAR),
        @nb_chauf_tous INT = (SELECT COUNT(*) FROM ref.CHAUFFEUR),
        @nb_tarifs INT     = (SELECT COUNT(*) FROM ref.TARIF_LIGNE),
        @nb_tarifs_colis INT = (SELECT COUNT(*) FROM ref.TARIF_COLIS);

PRINT CONCAT(N'04 - Référentiels chargés : ', @nb_villes, N' villes, ', @nb_agences, N' agences, ',
             @nb_lignes, N' lignes, ', @nb_arrets, N' arrêts, ', @nb_cars, N' cars, ',
             @nb_chauf_tous, N' chauffeurs, ', @nb_tarifs, N' tarifs billets, ',
             @nb_tarifs_colis, N' tarifs colis.');
PRINT CONCAT(N'     T01 : ', @prix_t01_avant, N' FCFA au 30/06/2026, ', @prix_t01_apres,
             N' FCFA au 01/07/2026 ; T06 : forfait ', @forfait_t06, N' FCFA.');
GO
