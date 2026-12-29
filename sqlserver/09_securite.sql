/* =====================================================================
   ADAMAOUA-EXPRESS - Groupe 5 - LIG 521/522
   Script 09 : sécurité (rôles, comptes, droits) et test T10
   Auteur    : ELOUNDOU MBANG Ferdinand Michel (Membre 1)
   Livrable  : L2
   Prérequis : 01 à 08 (les droits portent sur les procédures et les vues)
   Relançable : oui
   ---------------------------------------------------------------------
   Principe (règle d'or) : aucun compte applicatif ne lit ni n'écrit une
   table. Le guichet passe par les procédures du schéma metier et lit des
   vues ; les procédures, propriété de dbo comme les tables, y accèdent
   par chaînage de propriétaires.

   | Rôle          | Compte       | Droits                                    |
   |---------------|--------------|-------------------------------------------|
   | r_guichet     | APP_GUICHET  | vendre, annuler, colis ; vues du jour     |
   | r_chef_agence | CHEF_GAROUA  | r_guichet + départs, clôture, caisse,     |
   |               |              | alertes                                   |
   | r_direction   | DG_EXPRESS   | lecture de tout ; tarifs ; statut des cars|
   | r_bi_extract  | BI_EXTRACT   | lecture du seul schéma bi (Power BI)      |

   Mots de passe : aucun dans ce dépôt. Une connexion créée ici reçoit un
   mot de passe aléatoire, que personne ne connaît ; l'administrateur pose
   le vrai avec ALTER LOGIN (voir config.exemple). L'instance doit être en
   authentification mixte pour que ces connexions servent au client léger.
   ===================================================================== */
USE AdamaouaExpress;
GO

/* ---------------------------------------------------------------------
   1. Connexions (niveau instance) et utilisateurs de la base
   --------------------------------------------------------------------- */
DECLARE @compte SYSNAME, @sql NVARCHAR(400);
DECLARE comptes CURSOR LOCAL FAST_FORWARD FOR
    SELECT nom FROM (VALUES (N'APP_GUICHET'), (N'CHEF_GAROUA'), (N'DG_EXPRESS'), (N'BI_EXTRACT')) AS c (nom);
OPEN comptes;
FETCH NEXT FROM comptes INTO @compte;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF SUSER_ID(@compte) IS NULL
    BEGIN
        SET @sql = CONCAT(N'CREATE LOGIN ', QUOTENAME(@compte), N' WITH PASSWORD = ',
                          QUOTENAME(CONCAT(N'Ae!', REPLACE(CONVERT(NVARCHAR(36), NEWID()), N'-', N''), N'x9'), N''''),
                          N', DEFAULT_DATABASE = AdamaouaExpress, CHECK_POLICY = ON, CHECK_EXPIRATION = OFF;');
        EXEC sys.sp_executesql @sql;
    END;
    IF DATABASE_PRINCIPAL_ID(@compte) IS NULL
    BEGIN
        SET @sql = CONCAT(N'CREATE USER ', QUOTENAME(@compte), N' FOR LOGIN ', QUOTENAME(@compte),
                          N' WITH DEFAULT_SCHEMA = metier;');
        EXEC sys.sp_executesql @sql;
    END;
    FETCH NEXT FROM comptes INTO @compte;
END;
CLOSE comptes;
DEALLOCATE comptes;
GO

/* ---------------------------------------------------------------------
   2. Rôles
   --------------------------------------------------------------------- */
IF DATABASE_PRINCIPAL_ID(N'r_guichet') IS NULL     CREATE ROLE r_guichet;
IF DATABASE_PRINCIPAL_ID(N'r_chef_agence') IS NULL CREATE ROLE r_chef_agence;
IF DATABASE_PRINCIPAL_ID(N'r_direction') IS NULL   CREATE ROLE r_direction;
IF DATABASE_PRINCIPAL_ID(N'r_bi_extract') IS NULL  CREATE ROLE r_bi_extract;
GO

/* r_guichet : uniquement EXECUTE sur ses procédures et SELECT sur ses vues */
GRANT EXECUTE ON OBJECT::metier.p_vendre_billet     TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.p_annuler_billet    TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.p_enregistrer_colis TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.p_charger_colis     TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.p_retirer_colis     TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.fn_prix_billet      TO r_guichet;   -- afficher un prix
GRANT EXECUTE ON OBJECT::metier.fn_sieges_libres    TO r_guichet;
GRANT EXECUTE ON OBJECT::metier.fn_tarif_colis      TO r_guichet;
GRANT SELECT  ON OBJECT::metier.v_departs_du_jour   TO r_guichet;
GRANT SELECT  ON OBJECT::metier.v_colis_agence      TO r_guichet;
DENY  SELECT, INSERT, UPDATE, DELETE ON SCHEMA::ops TO r_guichet;
DENY  SELECT, INSERT, UPDATE, DELETE ON SCHEMA::ref TO r_guichet;

/* r_chef_agence : le guichet, plus l'exploitation de son agence */
IF IS_ROLEMEMBER(N'r_guichet', N'r_chef_agence') = 0
    ALTER ROLE r_guichet ADD MEMBER r_chef_agence;
GRANT EXECUTE ON OBJECT::metier.p_programmer_depart TO r_chef_agence;
GRANT EXECUTE ON OBJECT::metier.p_cloturer_depart   TO r_chef_agence;
GRANT EXECUTE ON OBJECT::metier.p_arreter_caisse    TO r_chef_agence;
GRANT SELECT  ON OBJECT::metier.v_alertes_ouvertes  TO r_chef_agence;

/* r_direction : lecture de tout, gestion des tarifs et du statut des cars
   (journalisées par trg_audit_tarif et trg_audit_car, RG17) */
GRANT SELECT ON SCHEMA::ref    TO r_direction;
GRANT SELECT ON SCHEMA::ops    TO r_direction;
GRANT SELECT ON SCHEMA::metier TO r_direction;
GRANT SELECT ON SCHEMA::bi     TO r_direction;
GRANT INSERT, UPDATE ON OBJECT::ref.TARIF_LIGNE TO r_direction;
GRANT INSERT, UPDATE ON OBJECT::ref.TARIF_COLIS TO r_direction;
GRANT UPDATE (statut) ON OBJECT::ref.CAR        TO r_direction;
GRANT EXECUTE ON OBJECT::metier.p_surveiller_departs TO r_direction;

/* r_bi_extract : le schéma bi seulement (vues v_bi_* de L3) */
GRANT SELECT ON SCHEMA::bi TO r_bi_extract;
DENY  SELECT ON SCHEMA::ops    TO r_bi_extract;
DENY  SELECT ON SCHEMA::ref    TO r_bi_extract;
DENY  SELECT ON SCHEMA::metier TO r_bi_extract;
GO

/* Comptes dans leurs rôles */
IF IS_ROLEMEMBER(N'r_guichet', N'APP_GUICHET') = 0     ALTER ROLE r_guichet     ADD MEMBER APP_GUICHET;
IF IS_ROLEMEMBER(N'r_chef_agence', N'CHEF_GAROUA') = 0 ALTER ROLE r_chef_agence ADD MEMBER CHEF_GAROUA;
IF IS_ROLEMEMBER(N'r_direction', N'DG_EXPRESS') = 0    ALTER ROLE r_direction   ADD MEMBER DG_EXPRESS;
IF IS_ROLEMEMBER(N'r_bi_extract', N'BI_EXTRACT') = 0   ALTER ROLE r_bi_extract  ADD MEMBER BI_EXTRACT;
GO

/* =====================================================================
   T10 - APP_GUICHET lit une table : erreur 229 (permission refusée)
   et contrôles des autres droits, joués sous chaque compte
   (EXECUTE AS USER), sans rien écrire.
   ===================================================================== */
SET NOCOUNT ON;
DECLARE @r TABLE (test VARCHAR(5), libelle NVARCHAR(120), obtenu NVARCHAR(60), attendu NVARCHAR(60));
DECLARE @err INT, @n INT;

-- T10 : le guichet lit la table des billets
SET @err = 0;
EXECUTE AS USER = N'APP_GUICHET';
BEGIN TRY SELECT @n = COUNT(*) FROM ops.BILLET; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'APP_GUICHET lit ops.BILLET', CONCAT(N'erreur ', @err), N'erreur 229');

SET @err = 0;
EXECUTE AS USER = N'APP_GUICHET';
BEGIN TRY UPDATE ref.TARIF_LIGNE SET prix = prix WHERE 1 = 0; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'APP_GUICHET modifie un tarif', CONCAT(N'erreur ', @err), N'erreur 229');

SET @err = 0;
EXECUTE AS USER = N'APP_GUICHET';
BEGIN TRY SELECT @n = COUNT(*) FROM metier.v_departs_du_jour; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'APP_GUICHET lit v_departs_du_jour', CONCAT(N'erreur ', @err), N'erreur 0');

-- Le guichet ne peut pas imposer une date de vente (réservé à db_owner) : 50000
SET @err = 0;
DECLARE @hier DATETIME2(0) = DATEADD(DAY, -1, SYSDATETIME());
EXECUTE AS USER = N'APP_GUICHET';
BEGIN TRY
    EXEC metier.p_vendre_billet @id_depart = 1, @num_siege = 1, @nom = N'ESSAI', @telephone = 'JE-0000000',
         @date_vente = @hier;
END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'APP_GUICHET antidate une vente', CONCAT(N'erreur ', @err), N'erreur 50000');

SET @err = 0;
EXECUTE AS USER = N'APP_GUICHET';
BEGIN TRY SELECT @n = COUNT(*) FROM metier.v_alertes_ouvertes; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'APP_GUICHET lit les alertes (chef seulement)', CONCAT(N'erreur ', @err), N'erreur 229');

SET @err = 0;
EXECUTE AS USER = N'CHEF_GAROUA';
BEGIN TRY SELECT @n = COUNT(*) FROM metier.v_alertes_ouvertes; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'CHEF_GAROUA lit les alertes', CONCAT(N'erreur ', @err), N'erreur 0');

SET @err = 0;
EXECUTE AS USER = N'BI_EXTRACT';
BEGIN TRY SELECT @n = COUNT(*) FROM ops.BILLET; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'BI_EXTRACT lit ops.BILLET', CONCAT(N'erreur ', @err), N'erreur 229');

SET @err = 0;
EXECUTE AS USER = N'DG_EXPRESS';
BEGIN TRY SELECT @n = COUNT(*) FROM ops.BILLET; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'DG_EXPRESS lit ops.BILLET', CONCAT(N'erreur ', @err), N'erreur 0');

SET @err = 0;
EXECUTE AS USER = N'DG_EXPRESS';
BEGIN TRY DELETE FROM ops.BILLET WHERE 1 = 0; END TRY BEGIN CATCH SET @err = ERROR_NUMBER(); END CATCH;
REVERT;
INSERT INTO @r VALUES ('T10', N'DG_EXPRESS supprime un billet', CONCAT(N'erreur ', @err), N'erreur 229');

SELECT test, libelle, obtenu, attendu, CASE WHEN obtenu = attendu THEN 'OK' ELSE 'ECHEC' END AS resultat FROM @r;

DECLARE @echecs INT = (SELECT COUNT(*) FROM @r WHERE obtenu <> attendu);
DECLARE @total INT = (SELECT COUNT(*) FROM @r);
PRINT CONCAT(N'09 - Sécurité : 4 rôles, 4 comptes ; T10 : ', @total - @echecs,
             N' contrôle(s) OK sur ', @total, N'.');
IF @echecs > 0
    THROW 50000, N'09 - T10 en échec : voir le tableau.', 1;
GO
