/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 02 : création des schémas ref, ops, metier, bi
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L1 - Conception
   ---------------------------------------------------------------------
   ref    : référentiels (villes, agences, lignes, cars, chauffeurs, tarifs)
   ops    : données d'exploitation (départs, billets, colis, caisse, alertes)
   metier : fonctions, procédures et déclencheurs de la couche métier (L2)
   bi     : vues d'extraction lues par BI_EXTRACT (L3)
   CREATE SCHEMA doit être seul dans son lot, d'où l'EXEC dynamique.
   ===================================================================== */
USE AdamaouaExpress;
GO

IF SCHEMA_ID(N'ref')    IS NULL EXEC (N'CREATE SCHEMA ref    AUTHORIZATION dbo;');
IF SCHEMA_ID(N'ops')    IS NULL EXEC (N'CREATE SCHEMA ops    AUTHORIZATION dbo;');
IF SCHEMA_ID(N'metier') IS NULL EXEC (N'CREATE SCHEMA metier AUTHORIZATION dbo;');
IF SCHEMA_ID(N'bi')     IS NULL EXEC (N'CREATE SCHEMA bi     AUTHORIZATION dbo;');
GO

PRINT N'02 - Schémas ref, ops, metier et bi créés.';
GO
