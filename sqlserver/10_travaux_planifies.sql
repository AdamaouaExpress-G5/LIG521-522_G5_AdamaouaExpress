/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 10 : travaux planifiés (SQL Server Agent)
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L2
   Prérequis : 06 (procédures), service SQL Server Agent démarré
               (édition Developer ou supérieure ; Express n'a pas d'Agent)
   Relançable : oui (chaque travail est supprimé puis recréé)
   ---------------------------------------------------------------------
   | Travail                          | Quand              | Procédure                     |
   |----------------------------------|--------------------|-------------------------------|
   | AdamaouaExpress - surveillance   | toutes les 30 min  | metier.p_surveiller_departs   |
   |   des départs (RG13)             |                    |                               |
   | AdamaouaExpress - colis en       | chaque jour, 06 h  | metier.p_detecter_souffrance  |
   |   souffrance (RG14)              |                    |                               |
   Un échec est inscrit dans l'historique du travail (msdb).
   ===================================================================== */
USE msdb;
GO

DECLARE @base SYSNAME = N'AdamaouaExpress';
DECLARE @travaux TABLE (nom SYSNAME, description NVARCHAR(512), commande NVARCHAR(200),
                        sous_type INT, intervalle INT, heure INT);
INSERT INTO @travaux VALUES
    (N'AdamaouaExpress - surveillance des départs',
     N'RG13 : alerte de remplissage faible à H-2, départ supplémentaire si un départ est complet.',
     N'EXEC metier.p_surveiller_departs;', 4, 30, 0),        -- toutes les 30 minutes
    (N'AdamaouaExpress - colis en souffrance',
     N'RG14 : alerte pour un colis non retiré à 30 jours, retour à l''expéditeur à 60 jours.',
     N'EXEC metier.p_detecter_souffrance;', 1, 0, 60000);    -- une fois, à 06:00:00

DECLARE @nom SYSNAME, @description NVARCHAR(512), @commande NVARCHAR(200),
        @sous_type INT, @intervalle INT, @heure INT, @id_travail UNIQUEIDENTIFIER;

DECLARE t CURSOR LOCAL FAST_FORWARD FOR SELECT nom, description, commande, sous_type, intervalle, heure FROM @travaux;
OPEN t;
FETCH NEXT FROM t INTO @nom, @description, @commande, @sous_type, @intervalle, @heure;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF EXISTS (SELECT 1 FROM msdb.dbo.sysjobs WHERE name = @nom)
        EXEC msdb.dbo.sp_delete_job @job_name = @nom, @delete_unused_schedule = 1;

    SET @id_travail = NULL;
    EXEC msdb.dbo.sp_add_job @job_name = @nom, @description = @description, @enabled = 1,
         @owner_login_name = N'sa', @job_id = @id_travail OUTPUT;

    EXEC msdb.dbo.sp_add_jobstep @job_id = @id_travail, @step_name = N'Exécuter la procédure',
         @subsystem = N'TSQL', @database_name = @base, @command = @commande,
         @retry_attempts = 1, @retry_interval = 5;

    EXEC msdb.dbo.sp_add_jobschedule @job_id = @id_travail, @name = @nom, @enabled = 1,
         @freq_type = 4, @freq_interval = 1,                 -- chaque jour
         @freq_subday_type = @sous_type, @freq_subday_interval = @intervalle,
         @active_start_time = @heure;

    EXEC msdb.dbo.sp_add_jobserver @job_id = @id_travail, @server_name = N'(local)';

    FETCH NEXT FROM t INTO @nom, @description, @commande, @sous_type, @intervalle, @heure;
END;
CLOSE t;
DEALLOCATE t;
GO

/* Contrôle : les deux travaux existent, actifs, avec leur planification */
SELECT j.name AS travail, j.enabled AS actif, s.freq_subday_type, s.freq_subday_interval,
       STUFF(STUFF(RIGHT(CONCAT('000000', s.active_start_time), 6), 5, 0, ':'), 3, 0, ':') AS a_partir_de
FROM msdb.dbo.sysjobs AS j
JOIN msdb.dbo.sysjobschedules AS js ON js.job_id = j.job_id
JOIN msdb.dbo.sysschedules AS s ON s.schedule_id = js.schedule_id
WHERE j.name LIKE N'AdamaouaExpress - %';

IF (SELECT COUNT(*) FROM msdb.dbo.sysjobs WHERE name LIKE N'AdamaouaExpress - %' AND enabled = 1) <> 2
    THROW 50000, N'10 - Les deux travaux planifiés ne sont pas créés.', 1;

PRINT N'10 - Travaux planifiés créés : surveillance des départs (30 min), colis en souffrance (06 h 00).';
IF NOT EXISTS (SELECT 1 FROM sys.dm_server_services WHERE servicename LIKE N'SQL Server Agent%' AND status_desc = N'Running')
    PRINT N'10 - Attention : le service SQL Server Agent est arrêté ; les travaux ne tourneront qu''une fois démarré.';
GO
