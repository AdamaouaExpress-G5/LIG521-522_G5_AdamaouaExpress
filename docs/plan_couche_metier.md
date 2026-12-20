# Plan de la couche métier (membre 2)

Responsable : YANETI MONGLO Habib Joseph (yanetihabib5002-eng)

Ce fichier liste les objets que je dois programmer dans le SGBDR, la règle (RG) que chacun applique, le test (T) qui le vérifie et le jalon où il doit être prêt.

## Règle d'or

Toute la logique est dans la base. Le client léger appelle des procédures et lit des vues : aucun INSERT, UPDATE, DELETE ni calcul côté client.

## Matrice règle -> objet

| Objet | Type | Règles | Tests | Jalon |
|---|---|---|---|---|
| fn_prix_billet | Fonction | RG03 | T01 | L2 |
| fn_tarif_colis | Fonction | RG06 | T06 | L2 |
| fn_montant_rembourse | Fonction | RG05 | T05 | L2 |
| fn_frais_magasinage | Fonction | RG09 | T09 | L2 |
| fn_sieges_libres | Fonction | RG02 | T01, T02 | L2 |
| p_programmer_depart | Procédure | RG01 | T04 | L2 |
| p_vendre_billet | Procédure | RG02, RG03, RG04, RG10 | T01, T02, T03 | Revue 29/12 |
| p_annuler_billet | Procédure | RG05 | T05 | L2 |
| p_enregistrer_colis | Procédure | RG06 | T06, T07 | L2 |
| p_charger_colis | Procédure | RG07 | T07 | L2 |
| p_retirer_colis | Procédure | RG09 | T09 | L2 |
| p_cloturer_depart | Procédure | RG12 | | L2 |
| p_arreter_caisse | Procédure | RG15 | | L2 |
| p_surveiller_departs | Procédure | RG13 | | L2 |
| p_detecter_souffrance | Procédure | RG14 | | L2 |
| trg_statut_colis | Déclencheur | RG08 | T11 | L2 |
| trg_billet_immuable | Déclencheur | RG11 | T08 | L2 |
| trg_audit_tarif | Déclencheur | RG17 | | L2 |
| trg_audit_car | Déclencheur | RG17 | | L2 |
| 99_tests.sql | Script de tests | toutes | T01 à T11 | L2 |
| PKG_TRANSPORT | Package Oracle | RG03, RG05, RG11 | T01, T02, T03, T05, T08, T10 | L3 |
| Client léger (3 écrans) | Application | aucune (appels seulement) | | L4 |
| Rapprochement recette | Contrôle | | T12 | L4 |

## Codes d'erreur

| SQL Server | Oracle | Sens |
|---|---|---|
| 50001 | -20001 | Départ fermé |
| 50002 | -20002 | Siège indisponible |
| 50003 | -20003 | Car ou chauffeur indisponible |
| 50004 | -20004 | Colis refusé |
| 50005 | -20005 | Soute pleine |
| 50006 | -20006 | Retrait refusé |
| 50007 | -20007 | Statut interdit |
| 50008 | -20008 | Billet non annulable |
| 50009 | -20009 | Modification interdite |

## Ordre de travail

1. Avant la revue du 29/12 : fn_prix_billet, fn_sieges_libres, p_programmer_depart, p_vendre_billet et les tests T01 à T04.
2. Avant L2 (04/01) : le reste des fonctions, procédures et déclencheurs, puis 99_tests.sql complet (T01 à T11).
3. Avant L3 (10/01) : portage Oracle (PKG_TRANSPORT) et tests rejoués.
4. Avant L4 (16/01) : client léger et rapprochement T12.

## Dépendances

J'ai besoin des tables du chef (scripts de création, L1) pour tester. En attendant, j'écris les fonctions de calcul, qui dépendent seulement des tarifs.
