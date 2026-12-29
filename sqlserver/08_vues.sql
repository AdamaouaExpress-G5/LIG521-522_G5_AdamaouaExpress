/* =====================================================================
   Fichier    : sqlserver/08_vues.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : vues de travail des agences (schéma metier)
                v_departs_du_jour  : guichet, départs du jour et places
                v_colis_agence     : guichet, colis à charger ou à remettre
                v_alertes_ouvertes : chef d'agence et direction
   Prérequis  : 01 à 07
   Relançable : oui (CREATE OR ALTER)
   Sécurité   : le guichet ne lit pas les tables, seulement ces vues
                (droits dans 09_securite.sql). Le code de retrait d'un
                colis n'y figure pas : p_retirer_colis le vérifie.
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   metier.v_departs_du_jour
   Départs d'aujourd'hui, avec leur remplissage et leurs places libres
   (metier.fn_sieges_libres), et si la vente est encore ouverte (RG04).
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW metier.v_departs_du_jour
AS
SELECT d.id_depart,
       l.code_ligne,
       l.libelle                                          AS ligne,
       d.sens,
       CASE WHEN d.sens = 'ALLER' THEN vd.nom_ville ELSE va.nom_ville END AS ville_depart,
       CASE WHEN d.sens = 'ALLER' THEN va.nom_ville ELSE vd.nom_ville END AS ville_arrivee,
       d.date_heure_depart,
       d.date_heure_arrivee_prevue,
       c.immatriculation,
       CONCAT(h.nom, N' ', h.prenom)                     AS chauffeur,
       d.statut,
       d.est_supplementaire,
       c.nb_places,
       c.nb_places - metier.fn_sieges_libres(d.id_depart, NULL)          AS places_vendues,
       metier.fn_sieges_libres(d.id_depart, 'CLASSIQUE')                 AS libres_classique,
       metier.fn_sieges_libres(d.id_depart, 'VIP')                       AS libres_vip,
       CAST(100.0 * (c.nb_places - metier.fn_sieges_libres(d.id_depart, NULL)) / c.nb_places
            AS DECIMAL(5,2))                                             AS taux_remplissage,
       CASE WHEN d.statut = 'PROGRAMME'
             AND SYSDATETIME() < DATEADD(MINUTE, -15, d.date_heure_depart)
            THEN 1 ELSE 0 END                                            AS vente_ouverte
FROM ops.DEPART      AS d
JOIN ref.LIGNE       AS l  ON l.id_ligne = d.id_ligne
JOIN ref.VILLE       AS vd ON vd.id_ville = l.id_ville_depart
JOIN ref.VILLE       AS va ON va.id_ville = l.id_ville_arrivee
JOIN ref.CAR         AS c  ON c.id_car = d.id_car
JOIN ref.CHAUFFEUR   AS h  ON h.id_chauffeur = d.id_chauffeur
WHERE d.date_heure_depart >= CAST(CAST(SYSDATETIME() AS DATE) AS DATETIME2(0))
  AND d.date_heure_depart <  DATEADD(DAY, 1, CAST(CAST(SYSDATETIME() AS DATE) AS DATETIME2(0)));
GO

/* ---------------------------------------------------------------------
   metier.v_colis_agence
   Colis en cours, vus par chaque agence : DEPOT (à charger, encore
   ENREGISTRE) ou RETRAIT (ARRIVE à son agence de destination), avec les
   jours d'attente et le magasinage dû aujourd'hui (RG09).
   Filtrer sur code_agence pour une agence.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW metier.v_colis_agence
AS
SELECT a.code_agence,
       'DEPOT'                       AS role_agence,
       c.num_colis, c.statut, l.code_ligne,
       vdst.nom_ville                AS ville_destination,
       c.expediteur_nom, c.destinataire_nom, c.destinataire_telephone,
       c.poids_kg, c.montant,
       c.date_enregistrement, c.date_arrivee,
       DATEDIFF(DAY, c.date_enregistrement, SYSDATETIME()) AS jours_attente,
       0                             AS magasinage_du
FROM ops.COLIS  AS c
JOIN ref.AGENCE AS a    ON a.id_agence = c.id_agence_depot
JOIN ref.LIGNE  AS l    ON l.id_ligne = c.id_ligne
JOIN ref.VILLE  AS vdst ON vdst.id_ville = c.id_ville_destination
WHERE c.statut = 'ENREGISTRE'
UNION ALL
SELECT a.code_agence,
       'RETRAIT',
       c.num_colis, c.statut, l.code_ligne,
       vdst.nom_ville,
       c.expediteur_nom, c.destinataire_nom, c.destinataire_telephone,
       c.poids_kg, c.montant,
       c.date_enregistrement, c.date_arrivee,
       DATEDIFF(DAY, c.date_arrivee, SYSDATETIME()),
       metier.fn_frais_magasinage(CAST(c.date_arrivee AS DATE), CAST(SYSDATETIME() AS DATE))
FROM ops.COLIS  AS c
JOIN ref.AGENCE AS a    ON a.id_ville = c.id_ville_destination
JOIN ref.LIGNE  AS l    ON l.id_ligne = c.id_ligne
JOIN ref.VILLE  AS vdst ON vdst.id_ville = c.id_ville_destination
WHERE c.statut = 'ARRIVE';
GO

/* ---------------------------------------------------------------------
   metier.v_alertes_ouvertes
   Alertes à traiter (RG13 à RG15), la plus récente d'abord dans l'usage
   (ORDER BY date_alerte DESC), avec l'agence et l'objet concerné.
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW metier.v_alertes_ouvertes
AS
SELECT al.id_alerte,
       al.type_alerte,
       al.date_alerte,
       ag.code_agence,
       ag.nom_agence,
       al.message,
       al.id_depart,
       c.num_colis,
       ar.date_caisse,
       ar.ecart,
       DATEDIFF(HOUR, al.date_alerte, SYSDATETIME()) AS heures_ouverte
FROM ops.ALERTE             AS al
LEFT JOIN ref.AGENCE        AS ag ON ag.id_agence = al.id_agence
LEFT JOIN ops.COLIS         AS c  ON c.id_colis = al.id_colis
LEFT JOIN ops.ARRETE_CAISSE AS ar ON ar.id_arrete = al.id_arrete
WHERE al.statut = 'OUVERTE';
GO

PRINT N'08 - vues v_departs_du_jour, v_colis_agence et v_alertes_ouvertes créées.';
GO
