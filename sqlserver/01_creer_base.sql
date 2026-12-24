/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 01 : création de la base AdamaouaExpress (SQL Server 2022)
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L1 - Conception
   Ordre     : 01 -> 02 -> 03 -> 04 ... (installation de zéro, sans erreur)
   ---------------------------------------------------------------------
   Hypothèses (à valider par le groupe) :
   - H01 : le script part d'une instance vierge ; s'il trouve une base du même
           nom, il la supprime pour réinstaller de zéro (usage développement).
   - H02 : classement French_CI_AS pour des tris et comparaisons en français
           (accents conservés grâce aux colonnes NVARCHAR).
   - H03 : mode de récupération FULL, pour permettre plus tard la sauvegarde
           complète + différentielle (section 4.5 du cahier des charges).
   ===================================================================== */
USE master;
GO

IF DB_ID(N'AdamaouaExpress') IS NOT NULL
BEGIN
    ALTER DATABASE AdamaouaExpress SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE AdamaouaExpress;
END
GO

CREATE DATABASE AdamaouaExpress
    COLLATE French_CI_AS;
GO

ALTER DATABASE AdamaouaExpress SET RECOVERY FULL;
GO

PRINT N'01 - Base AdamaouaExpress créée.';
GO
