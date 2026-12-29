/* =====================================================================
   Fichier    : sqlserver/07_declencheurs.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : déclencheurs de la couche métier : trg_billet_immuable,
                trg_statut_colis (RG08, RG11), trg_audit_tarif,
                trg_audit_tarif_colis et trg_audit_car (RG17)
   Prérequis  : 01 à 06
   Relançable : oui (CREATE OR ALTER)
   Erreurs    : 50007 (statut interdit), 50009 (modification interdite)
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   ops.trg_billet_immuable
   Règle   : RG11 - un billet est immuable ; une erreur se corrige en
                    l'annulant (metier.p_annuler_billet), jamais par un
                    UPDATE ou un DELETE direct.
   Test    : T08 (UPDATE direct sur BILLET -> 50009)
   Fonctionnement : déclencheur INSTEAD OF, qui décide avant toute
   écriture (un AFTER DELETE arriverait trop tard : la clé étrangère de
   ops.ENCAISSEMENT refuserait d'abord la suppression avec l'erreur 547).
     - DELETE : toujours refusé ;
     - UPDATE : refusé, sauf s'il vient d'une procédure métier. Avant son
       UPDATE, la procédure pose la marque de session 'metier.billet'
       (sp_set_session_context) et l'enlève juste après ;
     - même dans une procédure, seuls le statut, la date d'annulation et
       le montant remboursé peuvent changer, et seulement d'un billet
       VALIDE vers ANNULE (p_annuler_billet), EMBARQUE ou ABSENT
       (p_cloturer_depart, RG12) ;
     - si tout est permis, le déclencheur fait lui-même l'UPDATE de ces
       trois colonnes.
   Journal : un refus du déclencheur annule toute la transaction ; une
             ligne écrite ici dans ops.JOURNAL_AUDIT serait annulée avec
             elle. Le refus est donc renvoyé à l'appelant (50009) sans
             trace dans le journal.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER ops.trg_billet_immuable
ON ops.BILLET
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    -- DELETE : aucune ligne dans inserted
    IF NOT EXISTS (SELECT 1 FROM inserted)
        THROW 50009, N'Modification interdite : un billet ne se supprime pas, il s''annule (RG11).', 1;

    IF ISNULL(CAST(SESSION_CONTEXT(N'metier.billet') AS INT), 0) <> 1
        THROW 50009, N'Modification interdite : UPDATE direct sur un billet ; passer par metier.p_annuler_billet (RG11).', 1;

    -- Colonnes figées à la vente
    IF EXISTS (SELECT 1
               FROM inserted AS i
               JOIN deleted  AS d ON d.id_billet = i.id_billet
               WHERE i.num_billet      <> d.num_billet
                  OR i.id_depart       <> d.id_depart
                  OR i.id_passager     <> d.id_passager
                  OR i.num_siege       <> d.num_siege
                  OR i.classe          <> d.classe
                  OR i.prix            <> d.prix
                  OR i.canal_vente     <> d.canal_vente
                  OR ISNULL(i.id_agence_vente, -1) <> ISNULL(d.id_agence_vente, -1)
                  OR i.date_vente      <> d.date_vente)
        THROW 50009, N'Modification interdite : les données de vente d''un billet sont figées (RG11).', 1;

    -- Seuls passages permis : VALIDE -> ANNULE, EMBARQUE ou ABSENT
    IF EXISTS (SELECT 1
               FROM inserted AS i
               JOIN deleted  AS d ON d.id_billet = i.id_billet
               WHERE NOT (d.statut = 'VALIDE' AND i.statut IN ('ANNULE', 'EMBARQUE', 'ABSENT')))
        THROW 50009, N'Modification interdite : seul un billet VALIDE peut être annulé, embarqué ou déclaré absent (RG11).', 1;

    -- Tout est permis : on applique la modification (les contraintes de la
    -- table, dont ck_billet_annulation, restent vérifiées)
    UPDATE b
    SET b.statut            = i.statut,
        b.date_annulation   = i.date_annulation,
        b.montant_rembourse = i.montant_rembourse
    FROM ops.BILLET AS b
    JOIN inserted   AS i ON i.id_billet = b.id_billet;
END;
GO

/* ---------------------------------------------------------------------
   ops.trg_statut_colis
   Règles  : RG08 - les statuts d'un colis se suivent dans l'ordre, sans
                    retour en arrière :
                    ENREGISTRE -> CHARGE -> ARRIVE -> RETIRE ou RETOURNE ;
             RG11 - un colis est immuable : seules les procédures métier le
                    font avancer (marque de session 'metier.colis') ; les
                    données de dépôt (poids, prix, personnes) sont figées.
   Test    : T11 (colis RETIRE remis à CHARGE -> 50007)
   Ordre des contrôles : le statut d'abord (50007), puis l'origine de la
   modification et les colonnes figées (50009). DELETE : toujours 50009.
   Journal : comme trg_billet_immuable, le refus est renvoyé à l'appelant
             sans trace (elle serait annulée avec la transaction).
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER ops.trg_statut_colis
ON ops.COLIS
INSTEAD OF UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM deleted)
        RETURN;

    IF NOT EXISTS (SELECT 1 FROM inserted)
        THROW 50009, N'Modification interdite : un colis ne se supprime pas (RG11).', 1;

    -- RG08 : passages permis (ou statut inchangé)
    IF EXISTS (SELECT 1
               FROM inserted AS i
               JOIN deleted  AS d ON d.id_colis = i.id_colis
               WHERE i.statut <> d.statut
                 AND NOT (   (d.statut = 'ENREGISTRE' AND i.statut = 'CHARGE')
                          OR (d.statut = 'CHARGE'     AND i.statut = 'ARRIVE')
                          OR (d.statut = 'ARRIVE'     AND i.statut IN ('RETIRE', 'RETOURNE'))))
        THROW 50007, N'Statut interdit : un colis avance ENREGISTRE, CHARGE, ARRIVE puis RETIRE ou RETOURNE, sans retour en arrière (RG08).', 1;

    IF ISNULL(CAST(SESSION_CONTEXT(N'metier.colis') AS INT), 0) <> 1
        THROW 50009, N'Modification interdite : UPDATE direct sur un colis ; passer par les procédures colis (RG11).', 1;

    IF EXISTS (SELECT 1
               FROM inserted AS i
               JOIN deleted  AS d ON d.id_colis = i.id_colis
               WHERE i.num_colis <> d.num_colis OR i.code_retrait <> d.code_retrait
                  OR i.id_agence_depot <> d.id_agence_depot OR i.id_ligne <> d.id_ligne
                  OR i.id_ville_destination <> d.id_ville_destination
                  OR i.expediteur_nom <> d.expediteur_nom OR i.expediteur_telephone <> d.expediteur_telephone
                  OR i.destinataire_nom <> d.destinataire_nom OR i.destinataire_telephone <> d.destinataire_telephone
                  OR i.poids_kg <> d.poids_kg OR i.valeur_declaree <> d.valeur_declaree
                  OR i.montant <> d.montant OR i.date_enregistrement <> d.date_enregistrement)
        THROW 50009, N'Modification interdite : les données de dépôt d''un colis sont figées (RG11).', 1;

    UPDATE c
    SET c.statut            = i.statut,
        c.id_depart         = i.id_depart,
        c.date_chargement   = i.date_chargement,
        c.date_arrivee      = i.date_arrivee,
        c.date_retrait      = i.date_retrait,
        c.date_retour       = i.date_retour,
        c.frais_magasinage  = i.frais_magasinage,
        c.id_agence_retrait = i.id_agence_retrait
    FROM ops.COLIS AS c
    JOIN inserted  AS i ON i.id_colis = c.id_colis;
END;
GO

/* ---------------------------------------------------------------------
   ref.trg_audit_tarif  (sur les deux grilles : billets et colis)
   Règle   : RG17 - toute création, modification ou suppression d'un tarif
                    est journalisée (MODIF_TARIF), avec l'ancienne et la
                    nouvelle valeur et l'utilisateur.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER ref.trg_audit_tarif
ON ref.TARIF_LIGNE
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, ancienne_valeur, nouvelle_valeur)
    SELECT 'MODIF_TARIF', N'ref.TARIF_LIGNE',
           CONCAT(N'tarif=', COALESCE(i.id_tarif_ligne, d.id_tarif_ligne)),
           CASE WHEN d.id_tarif_ligne IS NOT NULL
                THEN CONCAT(N'ligne ', d.id_ligne, N' ', d.classe, N' ', d.prix, N' FCFA du ',
                            FORMAT(d.date_debut, 'dd/MM/yyyy'), N' au ', ISNULL(FORMAT(d.date_fin, 'dd/MM/yyyy'), N'...')) END,
           CASE WHEN i.id_tarif_ligne IS NOT NULL
                THEN CONCAT(N'ligne ', i.id_ligne, N' ', i.classe, N' ', i.prix, N' FCFA du ',
                            FORMAT(i.date_debut, 'dd/MM/yyyy'), N' au ', ISNULL(FORMAT(i.date_fin, 'dd/MM/yyyy'), N'...')) END
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id_tarif_ligne = i.id_tarif_ligne;
END;
GO

CREATE OR ALTER TRIGGER ref.trg_audit_tarif_colis
ON ref.TARIF_COLIS
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, ancienne_valeur, nouvelle_valeur)
    SELECT 'MODIF_TARIF', N'ref.TARIF_COLIS',
           CONCAT(N'tarif=', COALESCE(i.id_tarif_colis, d.id_tarif_colis)),
           CASE WHEN d.id_tarif_colis IS NOT NULL
                THEN CONCAT(N'ligne ', d.id_ligne, N' ', d.poids_min_kg, N'-', d.poids_max_kg, N' kg ', d.forfait,
                            N' FCFA du ', FORMAT(d.date_debut, 'dd/MM/yyyy'), N' au ', ISNULL(FORMAT(d.date_fin, 'dd/MM/yyyy'), N'...')) END,
           CASE WHEN i.id_tarif_colis IS NOT NULL
                THEN CONCAT(N'ligne ', i.id_ligne, N' ', i.poids_min_kg, N'-', i.poids_max_kg, N' kg ', i.forfait,
                            N' FCFA du ', FORMAT(i.date_debut, 'dd/MM/yyyy'), N' au ', ISNULL(FORMAT(i.date_fin, 'dd/MM/yyyy'), N'...')) END
    FROM inserted AS i
    FULL OUTER JOIN deleted AS d ON d.id_tarif_colis = i.id_tarif_colis;
END;
GO

/* ---------------------------------------------------------------------
   ref.trg_audit_car
   Règle   : RG17 - tout changement de statut d'un car (DISPONIBLE,
                    EN_MAINTENANCE, HORS_SERVICE...) est journalisé
                    (MODIF_STATUT_CAR), avec l'ancien et le nouveau statut.
   --------------------------------------------------------------------- */
CREATE OR ALTER TRIGGER ref.trg_audit_car
ON ref.CAR
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT UPDATE(statut)
        RETURN;

    INSERT INTO ops.JOURNAL_AUDIT (type_evenement, objet, cle_concernee, ancienne_valeur, nouvelle_valeur)
    SELECT 'MODIF_STATUT_CAR', N'ref.CAR', i.immatriculation, d.statut, i.statut
    FROM inserted AS i
    JOIN deleted  AS d ON d.id_car = i.id_car
    WHERE i.statut <> d.statut;
END;
GO

PRINT N'07 - déclencheurs créés.';
GO
