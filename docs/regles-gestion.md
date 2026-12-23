# Règles de gestion reformulées (Membre 3)

Pour chaque règle : l'énoncé reformulé, l'objet SQL qui l'applique, le test et le code d'erreur.
Les points marqués ⚠ sont des hypothèses du groupe, à confirmer avec le chef ou l'enseignant.
Les tests « TP » sont des tests proposés en plus de T01 à T12 (à numéroter avec l'équipe).

## RG01 : Programmation d'un départ
**Règle.** Un départ associe une ligne, un car au statut DISPONIBLE, un chauffeur, une date et une heure. Un même car ou un même chauffeur ne peut pas occuper deux départs dont les horaires se chevauchent. Le chauffeur doit aussi se reposer au moins 8 h entre son arrivée et son départ suivant.
**Objet.** `p_programmer_depart`
**Test.** T04 : un chauffeur reparti 5 h après son arrivée est refusé.
**Erreur.** 50003

## RG02 : Places et sièges
**Règle.** Un départ ne peut jamais compter plus de billets VALIDES que le car n'a de places, et chaque siège n'est vendu qu'une fois par départ. Un siège dont le billet est annulé redevient libre.
**Objet.** Index unique sur (départ, siège) pour les billets non annulés, plus le contrôle dans `p_vendre_billet`.
**Test.** T02 : vendre deux fois le siège 14 sur le même départ.
**Erreur.** 50002

## RG03 : Prix d'un billet
**Règle.** Le prix se lit dans la grille tarifaire valable à la **date du départ** (et non à la date de vente), selon la ligne et la classe. Les sièges des rangées 1 à 3 sont en VIP, les autres en CLASSIQUE.
**Objet.** `fn_prix_billet`
**Test.** T01 (5 000 FCFA, siège 14, classique, Ngaoundéré-Garoua). ⚠ Depuis le 01/07/2026 la grille ajoute 500 FCFA : un départ à venir coûte 5 500 FCFA. Test proposé TP-RG03 : appeler directement la fonction avec la date 30/06/2026 (5 000) puis 01/07/2026 (5 500).
⚠ Le nombre de sièges par rangée n'est pas donné : à fixer (par exemple 4 par rangée, donc VIP = sièges 1 à 12).

## RG04 : Fermeture de la vente
**Règle.** On ne vend plus de billet dans les 15 minutes qui précèdent le départ. Un départ CLOTURE ou ANNULE ne vend plus rien.
**Objet.** `p_vendre_billet`
**Test.** T03 : vente 10 minutes avant le départ. Test proposé TP-RG04 : vente 20 minutes avant, acceptée.
**Erreur.** 50001

## RG05 : Annulation et remboursement
**Règle.** Le passager qui annule récupère 80 % du prix s'il annule plus de 24 h avant le départ, 50 % entre 24 h et 2 h avant, et rien en dessous de 2 h. Le calcul se fait uniquement dans une fonction.
**Objet.** `fn_montant_rembourse`, appelée par `p_annuler_billet`
**Test.** T05 : annulations à 30 h, 10 h puis 1 h avant le départ (80 %, 50 %, 0 %).
⚠ Cas limites : exactement 24 h ou exactement 2 h avant. Hypothèse proposée : 50 % dans les deux cas.
**Erreur.** 50008 si le billet est déjà annulé ou embarqué.

## RG06 : Tarif d'un colis
**Règle.** Le tarif d'un colis est le forfait de sa tranche de poids sur la ligne concernée, plus 2 % de la valeur déclarée (assurance). Un colis pèse 50 kg au plus.
**Objet.** `fn_tarif_colis` et un CHECK sur le poids de la table COLIS.
**Test.** T06 : 12 kg, 100 000 FCFA, Ngaoundéré-Yaoundé = 5 000 + 2 000 = 7 000 FCFA. Test proposé TP-RG06 : un colis de 51 kg est refusé.
**Erreur.** 50004

## RG07 : Chargement d'un colis
**Règle.** On ne charge un colis que sur un départ dont la ligne dessert la ville de destination du colis. Le poids total des colis d'un départ ne doit pas dépasser la capacité de soute du car. Le chargement est une transaction.
**Objet.** `p_charger_colis`
**Test.** T07 : colis pour Maroua chargé sur un départ pour Yaoundé. Test proposé TP-RG07 : dépasser la soute.
**Erreurs.** 50004 (destination), 50005 (soute)

## RG08 : Suivi du colis
**Règle.** Un colis suit l'ordre ENREGISTRE, CHARGE, ARRIVE, puis RETIRE (ou RETOURNE). Aucun retour en arrière n'est possible.
**Objet.** `trg_statut_colis`
**Test.** T11 : passer un colis de RETIRE à CHARGE.
**Erreur.** 50007

## RG09 : Retrait et frais de magasinage
**Règle.** Pour retirer un colis, il faut le code de retrait remis à l'expéditeur et une pièce d'identité. Au-delà de 5 jours après l'arrivée, le destinataire paie 200 FCFA par jour de dépassement.
**Objet.** `p_retirer_colis`, `fn_frais_magasinage`
**Test.** T09 : retrait 9 jours après l'arrivée = 4 jours de dépassement = 800 FCFA. Test proposé TP-RG09 : mauvais code refusé.
**Erreur.** 50006

## RG10 : Rejet journalisé
**Règle.** Quand une vente ou une opération est refusée (RG01 à RG09), la transaction est annulée (ROLLBACK), puis le refus est enregistré avec son motif.
**Objet.** Bloc CATCH des procédures, table de journal des rejets.
**Test.** T02 : après le rejet, une ligne de journal existe.
⚠ L'écriture du journal doit se faire **après** le ROLLBACK, sinon elle est annulée avec le reste.

## RG11 : Billets et colis immuables
**Règle.** On ne modifie ni ne supprime un billet ou un colis. Une erreur se corrige par une annulation, jamais par une modification directe.
**Objet.** `trg_billet_immuable` (INSTEAD OF UPDATE, DELETE) et les procédures d'annulation.
**Test.** T08 : UPDATE direct sur BILLET.
**Erreur.** 50009

## RG12 : Clôture d'un départ
**Règle.** À la clôture, le manifeste (passagers et colis) est figé, le taux de remplissage est calculé et les billets non embarqués passent à ABSENT.
**Objet.** `p_cloturer_depart`
**Test.** Test proposé TP-RG12 : clôturer un départ de 10 billets dont 8 embarqués : 2 billets ABSENT, manifeste créé, remplissage calculé. Une deuxième clôture est refusée.
**Erreur.** 50001 si le départ est déjà clos.

## RG13 : Alertes de remplissage
**Règle.** Deux heures avant le départ, un remplissage inférieur à 30 % crée une alerte FAIBLE_REMPLISSAGE. Un car plein à 100 % plus de 2 heures avant le départ crée une alerte DEPART_SUPPLEMENTAIRE.
**Objet.** `p_surveiller_departs`, lancée toutes les 30 minutes par un travail planifié.
**Test.** Test proposé TP-RG13 : départ à 25 % de remplissage à H−2 = alerte. ⚠ Une seule alerte par départ et par type.

## RG14 : Colis en souffrance
**Règle.** Un colis arrivé et non retiré depuis 30 jours déclenche une alerte SOUFFRANCE. À 60 jours, il est retourné à l'expéditeur (statut RETOURNE).
**Objet.** `p_detecter_souffrance`, lancée chaque jour à 06 h 00.
**Test.** Test proposé TP-RG14 : colis arrivé il y a 31 jours = alerte ; arrivé il y a 61 jours = RETOURNE.

## RG15 : Arrêté de caisse
**Règle.** Chaque jour et pour chaque agence, l'écart est égal aux espèces comptées moins les espèces attendues (ventes moins remboursements). Si l'écart dépasse 5 000 FCFA en valeur absolue, une alerte ECART est créée.
**Objet.** `p_arreter_caisse`
**Test.** Test proposé TP-RG15 : attendu 200 000, compté 193 000, écart de −7 000 = alerte ; compté 197 000, écart de −3 000 = pas d'alerte.
⚠ « Ventes » = tous les encaissements en espèces (billets, colis, magasinage) : à confirmer.

## RG16 : Objectif mensuel par ligne
**Règle.** La direction fixe pour chaque ligne un objectif de recette par mois, en FCFA.
**Objet.** Table `ops.OBJECTIF_LIGNE` (unique par ligne et par mois) et une vue qui compare la recette à l'objectif.
**Test.** Test proposé TP-RG16 : un deuxième objectif pour la même ligne et le même mois est refusé.

## RG17 : Audit des tarifs et des cars
**Règle.** Toute modification de la grille tarifaire ou du statut d'un car est enregistrée : qui, quand, ancienne valeur, nouvelle valeur.
**Objet.** `trg_audit_tarif`, `trg_audit_car`
**Test.** Test proposé TP-RG17 : passer un car de DISPONIBLE à EN_MAINTENANCE crée une ligne d'audit.

## Matrice règle, objet, test

| Règle | Objet | Test |
|---|---|---|
| RG01 | p_programmer_depart | T04 |
| RG02 | index unique, p_vendre_billet | T02 |
| RG03 | fn_prix_billet | T01, TP-RG03 |
| RG04 | p_vendre_billet | T03 |
| RG05 | fn_montant_rembourse, p_annuler_billet | T05 |
| RG06 | fn_tarif_colis | T06 |
| RG07 | p_charger_colis | T07 |
| RG08 | trg_statut_colis | T11 |
| RG09 | p_retirer_colis, fn_frais_magasinage | T09 |
| RG10 | bloc CATCH | T02 |
| RG11 | trg_billet_immuable | T08 |
| RG12 | p_cloturer_depart | TP-RG12 |
| RG13 | p_surveiller_departs | TP-RG13 |
| RG14 | p_detecter_souffrance | TP-RG14 |
| RG15 | p_arreter_caisse | TP-RG15 |
| RG16 | OBJECTIF_LIGNE, vue | TP-RG16 |
| RG17 | trg_audit_tarif, trg_audit_car | TP-RG17 |
