# Cahier de recette (Membre 3)

Pour chaque test du cahier des charges : la règle vérifiée, les données de départ, l'action, le résultat attendu et le résultat obtenu.

- **Où sont les tests.** T01 à T09 et T11 sont dans `sqlserver/99_tests.sql`, T10 dans `sqlserver/09_securite.sql`. T12 se joue en L4, avec le tableau de bord Power BI.
- **Lecture.** Chaque script affiche une ligne par contrôle, OK ou ECHEC, puis le total.
- **Rejouer.** Les scripts se relancent sans rien supprimer : chaque lancement crée ses propres départs, sur un car et un chauffeur libres.
- **Dernière recette.** Le 29/12/2026, sur SQL Server 2022 Developer (16.0). La base a été installée de zéro (scripts 01 à 10). Résultats :
  - `99_tests.sql` : **53 contrôles OK sur 53** sur la base vide, puis de nouveau 53 sur 53 après le jeu d'essai (script 11) ;
  - `09_securite.sql` : **9 contrôles OK sur 9**.

## Tableau de synthèse

| Test | Règle | Action | Attendu | Obtenu | Verdict |
|---|---|---|---|---|---|
| T01 | RG03 | Vente du siège 14 | billet VALIDE à 5 000, encaissement | VALIDE CLASSIQUE 5000, VENTE_BILLET 5000 | OK |
| T02 | RG02, RG10 | Même siège revendu | 50002, rejet journalisé | erreur 50002, 1 ligne au journal | OK |
| T03 | RG04 | Vente à H-10 min | 50001 | erreur 50001, aucun billet créé | OK |
| T04 | RG01 | Chauffeur avec 5 h de repos | 50003 | erreur 50003 | OK |
| T05 | RG05 | Annulations à 30 h, 10 h, 1 h | 80 %, 50 %, 0 % | 4000, 2500, 0 FCFA | OK |
| T06 | RG06 | Colis de 12 kg, valeur 100 000 | 7 000 FCFA | 7000, encaissé 7000 | OK |
| T07 | RG07 | Colis pour une ville non desservie | 50004 | erreur 50004, rejet journalisé | OK |
| T08 | RG11 | UPDATE direct sur BILLET | 50009 | erreur 50009 (prix, statut, DELETE) | OK |
| T09 | RG09 | Retrait à J+9 | 800 FCFA de magasinage | RETIRE, 800, encaissé 800 | OK |
| T10 | Sécurité | APP_GUICHET lit une table | refus (erreur 229) | erreur 229 | OK |
| T11 | RG08 | Colis RETIRE remis à CHARGE | 50007 | erreur 50007 | OK |
| T12 | RG16, BI | Recette SGBDR = Power BI | au franc près | à jouer en L4 | à venir |

## Détail des tests

### T01 : vente du siège 14 (RG03)
- **Données de départ.**
  - Ligne Ngaoundéré-Garoua, grille classique à 5 000 FCFA jusqu'au 30/06/2026, puis 5 500 FCFA (hausse de 500 FCFA au 01/07/2026).
  - Un départ le 02/06/2026 à 07 h, sur un car de 60 ou 70 places. Les sièges 1 à 12 sont en VIP, donc le siège 14 est en classique.
- **Action.** `p_vendre_billet` vend le siège 14 au guichet de Ngaoundéré, 5 jours avant le départ. Ensuite, un second départ, après le 01/07/2026, vend aussi un siège 14.
- **Attendu.**
  - Un billet VALIDE, en classe CLASSIQUE, à 5 000 FCFA, avec un encaissement VENTE_BILLET de 5 000 FCFA à l'agence.
  - 5 500 FCFA pour le départ d'après la hausse : le prix vient de la grille du jour du départ, pas de celle du jour de la vente.
- **Obtenu.** `VALIDE CLASSIQUE 5000` ; `VENTE_BILLET 5000 agence 1` ; `5500`. OK.

### T02 : même siège revendu (RG02, RG10)
- **Données de départ.** Le siège 14 est déjà vendu sur un départ à venir.
- **Action.** On vend une seconde fois le siège 14 sur ce même départ.
- **Attendu.**
  - Le refus 50002.
  - Une ligne REJET dans `ops.JOURNAL_AUDIT`, écrite après le ROLLBACK.
  - Toujours un seul billet sur ce siège.
- **Obtenu.** `erreur 50002` ; `1 ligne` au journal ; `1` billet. OK.

### T03 : vente à H-10 min (RG04)
- **Données de départ.** Un départ qui part dans 10 minutes.
- **Action.** On vend un billet sur ce départ.
- **Attendu.** Le refus 50001 : la vente ferme 15 minutes avant le départ. Aucun billet n'est créé.
- **Obtenu.** `erreur 50001` ; `0` billet. OK.

### T04 : chauffeur avec 5 h de repos (RG01)
- **Données de départ.** Un chauffeur arrive au terminus à une heure donnée.
- **Action.** `p_programmer_depart` lui donne un nouveau départ 5 h après son arrivée.
- **Attendu.** Le refus 50003, car il faut 8 h de repos.
- **Obtenu.** `erreur 50003`. OK.

### T05 : annulations à 30 h, 10 h et 1 h (RG05)
- **Données de départ.** Trois billets à 5 000 FCFA sur un même départ.
- **Action.** `p_annuler_billet` annule chacun d'eux, 30 h, 10 h puis 1 h avant le départ. On essaie ensuite une seconde annulation du même billet, puis on revend un siège libéré.
- **Attendu.**
  - Un remboursement de 80 % (plus de 24 h avant), de 50 % (de 2 h à 24 h avant), puis de 0 %. Chaque remboursement sort de la caisse par un encaissement négatif.
  - Le refus 50008 pour la seconde annulation.
  - Le siège annulé peut être revendu.
  - Les cas limites, exactement 24 h et exactement 2 h avant le départ, sont remboursés à 50 %.
- **Obtenu.** `4000`, `-4000` ; `2500`, `-2500` ; `0`, `0` ; `erreur 50008` ; siège 15 revendu (billet `B…-15-2`). OK.

### T06 : colis de 12 kg, valeur 100 000 (RG06)
- **Données de départ.** Ligne Ngaoundéré-Yaoundé, tranche de 5 à 20 kg au forfait de 5 000 FCFA.
- **Action.**
  - `fn_tarif_colis` calcule le tarif.
  - `p_enregistrer_colis` enregistre le colis.
  - On calcule aussi le tarif d'un colis de 5 kg pile et celui d'un colis de 50,5 kg.
- **Attendu.**
  - 12 kg : 7 000 FCFA, soit 5 000 de forfait plus 2 % de 100 000. Le colis est ENREGISTRE et l'encaissement fait 7 000.
  - 5 kg : 2 500 FCFA (tranche de 0 à 5 kg).
  - 50,5 kg : pas de tarif, car un colis pèse 50 kg au plus.
- **Obtenu.** `7000` ; `ENREGISTRE 7000 / encaissé 7000` ; `2500` ; `NULL`. OK.

### T07 : colis pour une ville non desservie (RG07)
- **Données de départ.** Maroua n'est pas un arrêt de Ngaoundéré-Yaoundé. Tibati en est un, mais n'a pas d'agence de retrait.
- **Action.** On dépose à Ngaoundéré un colis pour Maroua sur cette ligne, puis un autre pour Tibati.
- **Attendu.** Le refus 50004, inscrit dans le journal, pour les deux colis.
- **Obtenu.** `erreur 50004` et `1 ligne` au journal pour Maroua ; `erreur 50004` pour Tibati. OK.
- **Autres contrôles de RG07.**
  - Un 7e colis de 50 kg sur un minibus de 300 kg de soute donne le refus 50005.
  - Deux colis pour Yaoundé se chargent bien sur un départ Ngaoundéré-Yaoundé.

### T08 : UPDATE direct sur BILLET (RG11)
- **Données de départ.** Le billet vendu en T01.
- **Action.** On modifie son prix par un UPDATE direct, puis son statut, puis on fait un DELETE, tous en dehors des procédures.
- **Attendu.**
  - Le refus 50009 dans les trois cas, par le déclencheur `trg_billet_immuable`.
  - Le billet reste inchangé.
- **Obtenu.** Trois fois `erreur 50009` ; billet toujours `VALIDE 5500`. OK.
- **Même contrôle pour les colis.** Un UPDATE direct du poids et un DELETE sont aussi refusés avec 50009, par `trg_statut_colis`.

### T09 : retrait à J+9 (RG09)
- **Données de départ.** Un colis de 12 kg pour Yaoundé, ARRIVE à la clôture de son départ, avec un code de retrait remis au destinataire.
- **Action.**
  - On tente un retrait avec un faux code, puis un retrait à Ngaoundéré.
  - On fait ensuite le vrai retrait à Yaoundé, 9 jours après l'arrivée.
- **Attendu.**
  - Le refus 50006 pour le faux code et pour la mauvaise agence.
  - Pour le vrai retrait : 800 FCFA de magasinage (4 jours au-delà des 5 jours gratuits, à 200 FCFA par jour), encaissés. Le colis passe à RETIRE.
- **Obtenu.** `erreur 50006` deux fois ; `RETIRE 800 / encaissé 800`. OK.

### T10 : APP_GUICHET lit une table (sécurité)
- **Données de départ.** Le compte `APP_GUICHET` est dans le rôle `r_guichet`. Ce rôle n'a qu'EXECUTE sur ses procédures et SELECT sur deux vues.
- **Action.** Le test se joue sous chaque compte, avec `EXECUTE AS USER`.
- **Attendu et obtenu :**

| Contrôle | Attendu | Obtenu |
|---|---|---|
| APP_GUICHET lit `ops.BILLET` | 229 | 229 |
| APP_GUICHET modifie un tarif | 229 | 229 |
| APP_GUICHET lit `v_departs_du_jour` | permis | permis |
| APP_GUICHET antidate une vente | 50000 | 50000 |
| APP_GUICHET lit les alertes | 229 | 229 |
| CHEF_GAROUA lit les alertes | permis | permis |
| BI_EXTRACT lit `ops.BILLET` | 229 | 229 |
| DG_EXPRESS lit `ops.BILLET` | permis | permis |
| DG_EXPRESS supprime un billet | 229 | 229 |

Verdict : OK.

Contrôle hors script, le 29/12/2026 : sous `APP_GUICHET`, une vente puis une annulation passent bien par les procédures, avec un remboursement de 4 400 FCFA sur 5 500. La transaction a été annulée ensuite.

### T11 : colis RETIRE remis à CHARGE (RG08)
- **Données de départ.** Le colis retiré en T09.
- **Action.** On le remet à CHARGE par un UPDATE direct, puis par `p_charger_colis`.
- **Attendu.** Le refus 50007 dans les deux cas : les statuts avancent ENREGISTRE, CHARGE, ARRIVE, puis RETIRE ou RETOURNE, sans retour en arrière.
- **Obtenu.** `erreur 50007` deux fois. OK.

### T12 : recette SGBDR = Power BI (à jouer en L4)
- **Données de départ.** Le jeu d'essai du script 11, avec la graine 2026, du 01/12/2024 au 30/11/2026.
- **Action prévue.**
  1. Calculer en SQL la recette de chaque mois : billets non annulés, colis et magasinage, moins les remboursements. Le calcul se fait sur les vues `bi` de L3.
  2. Dans Power BI, calculer la même recette avec la mesure DAX `[Recette totale]`, mois par mois.
  3. Comparer les deux colonnes, mois par mois.
- **Attendu.** Un écart de 0 FCFA pour chaque mois et pour le total.
- **Obtenu.** À remplir en L4.

## Contrôles des autres règles (dans `99_tests.sql`)

| Règle | Contrôle | Obtenu |
|---|---|---|
| RG08 | Recharger un colis déjà CHARGE | 50007 |
| RG12 | Clôture : départ CLOTURE, manifeste (1 embarqué, 1 absent, 2 colis, 17 kg), remplissage calculé | conforme |
| RG12 | Clôturer deux fois le même départ | 50001 |
| RG13 | Minibus complet à H-5 : une alerte DEPART_COMPLET et un départ supplémentaire | 1 alerte, 1 départ |
| RG13 | Départ vide à H-1 : une seule alerte REMPLISSAGE_FAIBLE, même relancé | 1 alerte |
| RG14 | Colis non retiré : alerte à 31 jours, sans doublon ; retour à l'expéditeur à 61 jours | conforme |
| RG15 | Arrêté avec 6 000 FCFA de trop : écart et alerte ECART ; un second arrêté le même jour est refusé | 6000, 1 alerte ; 50007 |
| RG17 | Un tarif modifié puis remis, un car remis en service puis en maintenance : 2 lignes d'audit chacun | conforme |
| Vues | `v_alertes_ouvertes`, `v_colis_agence`, `v_departs_du_jour` montrent ce que contiennent les tables | conforme |

## Jeu d'essai (script 11) : contrôle des volumes

| Cahier des charges | Obtenu (graine 2026) |
|---|---|
| ≥ 9 000 départs | 9 525, dont 35 supplémentaires |
| ≥ 300 000 billets | 412 149 |
| ≥ 60 000 colis | 64 312 |
| remplissage moyen de 55 à 85 %, avec des pointes | 62,8 % en moyenne ; ~70 % en décembre, ~69 % en août |
| environ 4 % d'annulations | 3,98 % |
| environ 3 % de colis non retirés à 30 jours | 2,84 % |
| au moins 8 écarts de caisse | 12 écarts de plus de 5 000 FCFA |

Le script s'arrête en erreur si l'un de ces chiffres sort des bornes.
