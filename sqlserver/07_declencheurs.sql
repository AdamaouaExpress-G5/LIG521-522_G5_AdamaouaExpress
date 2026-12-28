/* =====================================================================
   Fichier    : sqlserver/07_declencheurs.sql
   Auteur     : YANETI MONGLO Habib Joseph (membre 2, couche métier)
   Contenu    : déclencheurs de la couche métier
   Prérequis  : 01 à 06
   Relançable : oui (CREATE OR ALTER)
   Erreurs    : 50009 (modification interdite)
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

PRINT N'07 - déclencheurs créés.';
GO
