# Journal de bord - G5 ADAMAOUA-EXPRESS

Membres : ELOUNDOU MBANG Ferdinand Michel (chef, `Ferdinand-Michel`),
YANETI MONGLO Habib Joseph (membre 2, couche métier, `yanetihabib5002-eng`),
GNONGO SOCK Murphy Analka (membre 3, règles, recette et Power BI, `sockplateforme-afk`).
Adjoint : YANETI MONGLO Habib Joseph.

## Semaine 1 (16 au 20/12/2026)

| Date | Membre | Travail fait | Difficultés | Décisions |
|---|---|---|---|---|
| 16/12 | Ferdinand | Organisation et dépôt privé, jalons L0 à L5, `.gitignore`, journal de bord, fiche de cadrage, README des dossiers ; PR #1 | | Travail par branches et PR relues |
| 19/12 | Murphy | Reformulation de RG01 et RG02 (PR #6) ; relecture et approbation de la PR #1 | | |
| 20/12 | Habib | Plan de la couche métier : chaque règle reliée à son objet, son test et son jalon (PR #7, issue #3 fermée) | | |
| 20/12 | Ferdinand | Relecture de la PR #7 ; fusion des PR #1 et #7 ; étiquette et release L0 | Étiquette L0 posée vers 23 h, après l'heure limite de 20 h | Poser les étiquettes plus tôt le jour du jalon |

## Semaine 2 (21 au 27/12/2026)

| Date | Membre | Travail fait | Difficultés | Décisions |
|---|---|---|---|---|
| 21/12 | Habib | `fn_montant_rembourse` (RG05) et `fn_frais_magasinage` (RG09), testées (T05, T09) ; PR #8 ; relecture de la PR #6 | | |
| 23/12 | Murphy | Reformulation de RG03 à RG17 et dictionnaire de données ; relecture de la PR #8 | | |
| 23/12 | Ferdinand | Fusion des PR #6 et #8 | | |
| 24/12 | Ferdinand | Scripts 01 à 03 (base, schémas, 18 tables et contraintes), MCD et MLD brouillon ; PR #9 fusionnée ; étiquette et release L1 | Étiquette L1 posée le 24/12, après l'heure limite du 23/12 à 20 h | |
| 24/12 | Murphy | Relecture et approbation des PR #9 et #10 | | |
| 24/12 | Habib | `fn_prix_billet` (RG03) et `fn_sieges_libres` (RG02) ; script 05 aligné sur le script 03 (`USE`, montants en INT) ; PR #10 | | |
| 27/12 | Habib | `p_programmer_depart` (RG01, RG10, T04) ; PR #11 | | Ligne inconnue ou inactive : code 50003 provisoire |
| 27/12 | Ferdinand | Script 04 : villes, agences, lignes, arrêts, cars, chauffeurs, grilles tarifaires ; PR #12 | Avec la hausse du 01/07/2026, une vente faite aujourd'hui coûte 5 500 et non 5 000 (T01) | Date de vente en paramètre de `p_vendre_billet`, réservée au `db_owner` |
| 27/12 | Murphy, Habib | Relecture de la PR #12 : changements demandés | Quatre prix différents de la grille du cahier des charges ; tarifs qui commencent après le début du jeu d'essai | Grilles à partir du 01/12/2024 |
| 27/12 | Habib | `p_vendre_billet` (RG02 à RG04, RG10) et `99_tests.sql` (T01 à T04, 9 contrôles OK) ; PR #13 | | Erreurs de paramètres en 50000, non journalisées : à valider en équipe |

## Semaine 3 (28/12/2026 au 03/01/2027)

| Date | Membre | Travail fait | Difficultés | Décisions |
|---|---|---|---|---|
| 28/12 | Ferdinand | Script 04 corrigé (prix de la grille, début au 01/12/2024) ; fusion des PR #10 à #13 ; étiquettes L0 et L1 annotées sur les mêmes commits | Conflit de fusion de la PR #13 sur GitHub, réglé en mettant sa branche à jour avec `main` | Ordre de fusion #10, #11, #12, #13 |
| 28/12 | Murphy | Relecture et approbation des PR #11, #12 et #13 | | |
| 28/12 | Habib | Relecture et approbation de la PR #12 corrigée ; mise à jour de la branche de la PR #13 avec `main` | | |
| 28/12 | Ferdinand | Adjoint désigné, inscrit dans le README et la fiche de cadrage | Adjoint désigné après l'échéance interne du 19/12 | Adjoint : Habib ; il fusionne et pose les étiquettes seulement si le chef annonce son absence dans une issue |
| 28/12 | Ferdinand | Vérification de `main` : installation de zéro des scripts 01 à 06, `99_tests.sql` 9 contrôles OK | | |
