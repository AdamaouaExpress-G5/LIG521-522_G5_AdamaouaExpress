# ADAMAOUA-EXPRESS · G5 · L1 — MCD et MLD (brouillon du Membre 1)

Auteur : ELOUNDOU MBANG Ferdinand Michel · Livrable L1 (mercredi 23/12/2026, 20 h) · Statut : **brouillon à relire par le groupe** · Version du 22/12 (alignée sur la relecture de la PR #6)

Source : synthèse du cahier des charges du Dr Bakonga (6 pages). La synthèse renvoie au cahier des charges complet pour la liste exacte des colonnes : les colonnes ci-dessous sont à comparer avec lui. Tout ce que la synthèse ne dit pas est marqué **Hxx** (hypothèse) et listé en fin de document.

Scripts associés (testés de zéro sur SQL Server 2022 Developer, sans erreur) :
`sqlserver/01_creer_base.sql`, `sqlserver/02_creer_schemas.sql`, `sqlserver/03_creer_tables.sql`.

---

## 1. MCD

### 1.1 Entités (identifiant souligné = `id_…`)

| Entité | Propriétés principales | Règles |
|---|---|---|
| VILLE | nom_ville, region (H10) | |
| AGENCE | code_agence, nom_agence, adresse, telephone, actif | RG15 |
| LIGNE | code_ligne, libelle, distance_km, duree_prevue_min, active | RG03, RG16 |
| CAR | immatriculation, marque, modele, nb_places, nb_places_vip, capacite_soute_kg, statut, date_mise_service | RG02, RG07, RG17 |
| CHAUFFEUR | matricule, nom, prenom, telephone, numero_permis, actif | RG01 |
| TARIF_LIGNE | classe, prix, date_debut, date_fin | RG03, RG17 |
| TARIF_COLIS | poids_min_kg, poids_max_kg, forfait, date_debut, date_fin | RG06, RG17 |
| DEPART | sens, date_heure_depart, date_heure_arrivee_prevue, statut, est_supplementaire, date_cloture | RG01, RG04, RG12, RG13 |
| PASSAGER | nom, prenom, telephone | |
| BILLET | num_billet, num_siege, classe, prix, statut, canal_vente, date_vente, date_annulation, montant_rembourse | RG02 à RG05, RG11 |
| COLIS | num_colis, code_retrait, expéditeur, destinataire, poids_kg, valeur_declaree, montant, statut, dates (enregistrement, chargement, arrivée, retrait, retour), frais_magasinage | RG06 à RG09, RG14 |
| MANIFESTE | date_generation, nb_places, nb_billets_valides, nb_absents, nb_colis, poids_colis_kg, recette_billets, recette_colis, taux_remplissage | RG12 |
| ENCAISSEMENT | type_operation, montant, mode_paiement, date_encaissement, utilisateur | RG15 |
| ARRETE_CAISSE | date_caisse, montant_theorique, montant_compte, ecart (calculé) | RG15 |
| OBJECTIF_LIGNE | annee, mois, montant_objectif | RG16 |
| ALERTE | type_alerte, message, date_alerte, statut, date_traitement | RG13 à RG15 |
| JOURNAL_AUDIT | date_evenement, utilisateur, type_evenement, objet, cle_concernee, code_erreur, motif, ancienne/nouvelle valeur | RG10, RG17 |

ARRET n'est pas une entité au sens strict : c'est l'association porteuse **DESSERVIR** entre LIGNE et VILLE (propriétés ordre, km_depuis_origine), qui devient la table ARRET.

### 1.2 Associations et cardinalités (Merise)

| Association | Côté A | Card. A | Card. B | Côté B |
|---|---|---|---|---|
| LOCALISER | AGENCE | 1,1 | 0,n | VILLE |
| PARTIR_DE | LIGNE | 1,1 | 0,n | VILLE |
| ARRIVER_A | LIGNE | 1,1 | 0,n | VILLE |
| DESSERVIR (ordre, km) | LIGNE | 2,n | 0,n | VILLE |
| RATTACHER | CAR | 0,1 | 0,n | AGENCE |
| AFFECTER | CHAUFFEUR | 0,1 | 0,n | AGENCE |
| TARIFER | TARIF_LIGNE | 1,1 | 0,n | LIGNE |
| TARIFER_COLIS | TARIF_COLIS | 1,1 | 0,n | LIGNE |
| EXPLOITER | DEPART | 1,1 | 0,n | LIGNE |
| UTILISER | DEPART | 1,1 | 0,n | CAR |
| CONDUIRE | DEPART | 1,1 | 0,n | CHAUFFEUR |
| DOUBLER (RG13) | DEPART suppl. | 0,1 | 0,n | DEPART initial |
| RESERVER | BILLET | 1,1 | 0,n | DEPART |
| DETENIR | BILLET | 1,1 | 1,n | PASSAGER |
| VENDRE_A | BILLET | 0,1 | 0,n | AGENCE |
| DEPOSER_A | COLIS | 1,1 | 0,n | AGENCE |
| TARIFER_SUR | COLIS | 1,1 | 0,n | LIGNE |
| DESTINER_A | COLIS | 1,1 | 0,n | VILLE |
| CHARGER_SUR | COLIS | 0,1 | 0,n | DEPART |
| RETIRER_A | COLIS | 0,1 | 0,n | AGENCE |
| FIGER | MANIFESTE | 1,1 | 0,1 | DEPART |
| ENCAISSER_A | ENCAISSEMENT | 0,1 | 0,n | AGENCE |
| PAYER_BILLET | ENCAISSEMENT | 0,1 | 0,n | BILLET |
| PAYER_COLIS | ENCAISSEMENT | 0,1 | 0,n | COLIS |
| ARRETER | ENCAISSEMENT | 0,1 | 0,n | ARRETE_CAISSE |
| CLOTURER | ARRETE_CAISSE | 1,1 | 0,n | AGENCE |
| VISER | OBJECTIF_LIGNE | 1,1 | 0,n | LIGNE |
| SIGNALER | ALERTE | 0,1 | 0,n | DEPART / COLIS / ARRETE_CAISSE / AGENCE |

JOURNAL_AUDIT n'est relié à rien par clé étrangère : il garde une trace texte (objet + clé) même si la ligne concernée a été refusée ou annulée.

### 1.3 Diagramme (Mermaid, s'affiche directement sur GitHub)

```mermaid
erDiagram
    VILLE ||--o{ AGENCE : localiser
    VILLE ||--o{ LIGNE : "partir de"
    VILLE ||--o{ LIGNE : "arriver a"
    LIGNE ||--|{ ARRET : desservir
    VILLE ||--o{ ARRET : "est desservie"
    AGENCE |o--o{ CAR : rattacher
    AGENCE |o--o{ CHAUFFEUR : affecter
    LIGNE ||--o{ TARIF_LIGNE : tarifer
    LIGNE ||--o{ TARIF_COLIS : "tarifer colis"
    LIGNE ||--o{ DEPART : exploiter
    CAR ||--o{ DEPART : utiliser
    CHAUFFEUR ||--o{ DEPART : conduire
    DEPART |o--o{ DEPART : "doubler (RG13)"
    DEPART ||--o{ BILLET : reserver
    PASSAGER ||--|{ BILLET : detenir
    AGENCE |o--o{ BILLET : "vendre a"
    AGENCE ||--o{ COLIS : "deposer a"
    LIGNE ||--o{ COLIS : "tarifer sur"
    VILLE ||--o{ COLIS : "destiner a"
    DEPART |o--o{ COLIS : "charger sur"
    DEPART ||--o| MANIFESTE : figer
    AGENCE ||--o{ ARRETE_CAISSE : cloturer
    ARRETE_CAISSE |o--o{ ENCAISSEMENT : arreter
    BILLET |o--o{ ENCAISSEMENT : "payer billet"
    COLIS |o--o{ ENCAISSEMENT : "payer colis"
    AGENCE |o--o{ ENCAISSEMENT : "encaisser a"
    LIGNE ||--o{ OBJECTIF_LIGNE : viser
    DEPART |o--o{ ALERTE : signaler
    COLIS |o--o{ ALERTE : signaler
    ARRETE_CAISSE |o--o{ ALERTE : signaler
```

---

## 2. MLD (SQL Server, base AdamaouaExpress)

Notation : **PK** clé primaire, `#` clé étrangère. Tous les identifiants sont `INT IDENTITY` (BIGINT pour le journal). Montants en FCFA en `INT`.

**Schéma ref**
- VILLE (**id_ville**, nom_ville UQ, region)
- AGENCE (**id_agence**, code_agence UQ, nom_agence, #id_ville, adresse, telephone, actif)
- LIGNE (**id_ligne**, code_ligne UQ, libelle UQ, #id_ville_depart, #id_ville_arrivee, distance_km, duree_prevue_min, active)
- ARRET (**id_arret**, #id_ligne, #id_ville, ordre, km_depuis_origine) — UQ (id_ligne, ordre), UQ (id_ligne, id_ville)
- CAR (**id_car**, immatriculation UQ, marque, modele, nb_places, nb_places_vip, capacite_soute_kg, statut, #id_agence_rattachement, date_mise_service)
- CHAUFFEUR (**id_chauffeur**, matricule UQ, nom, prenom, telephone, numero_permis UQ, #id_agence, actif)
- TARIF_LIGNE (**id_tarif_ligne**, #id_ligne, classe, prix, date_debut, date_fin) — UQ (id_ligne, classe, date_debut)
- TARIF_COLIS (**id_tarif_colis**, #id_ligne, poids_min_kg, poids_max_kg, forfait, date_debut, date_fin) — UQ (id_ligne, poids_min_kg, date_debut)

**Schéma ops**
- DEPART (**id_depart**, #id_ligne, sens, #id_car, #id_chauffeur, date_heure_depart, date_heure_arrivee_prevue, statut, est_supplementaire, #id_depart_initial, date_cloture, date_creation)
- PASSAGER (**id_passager**, nom, prenom, telephone, date_creation)
- BILLET (**id_billet**, num_billet UQ, #id_depart, #id_passager, num_siege, classe, prix, statut, canal_vente, #id_agence_vente, date_vente, date_annulation, montant_rembourse)
- COLIS (**id_colis**, num_colis UQ, code_retrait, #id_agence_depot, #id_ligne, #id_ville_destination, expediteur_nom, expediteur_telephone, destinataire_nom, destinataire_telephone, poids_kg, valeur_declaree, montant, statut, #id_depart, date_enregistrement, date_chargement, date_arrivee, date_retrait, date_retour, frais_magasinage, #id_agence_retrait)
- MANIFESTE (**id_manifeste**, #id_depart UQ, date_generation, nb_places, nb_billets_valides, nb_absents, nb_colis, poids_colis_kg, recette_billets, recette_colis, taux_remplissage)
- ARRETE_CAISSE (**id_arrete**, #id_agence, date_caisse, montant_theorique, montant_compte, ecart calculé, date_arrete, arrete_par) — UQ (id_agence, date_caisse)
- ENCAISSEMENT (**id_encaissement**, #id_agence, type_operation, montant, mode_paiement, #id_billet, #id_colis, #id_arrete, date_encaissement, utilisateur)
- OBJECTIF_LIGNE (**id_objectif**, #id_ligne, annee, mois, montant_objectif) — UQ (id_ligne, annee, mois)
- ALERTE (**id_alerte**, type_alerte, message, #id_depart, #id_colis, #id_arrete, #id_agence, date_alerte, statut, date_traitement)
- JOURNAL_AUDIT (**id_journal**, date_evenement, utilisateur, type_evenement, objet, cle_concernee, code_erreur, motif, ancienne_valeur, nouvelle_valeur)

### 2.1 Ce que le moteur garantit déjà (script 03) et ce qui reste pour L2

| Règle | Posé en L1 (contrainte) | Reste en L2 (schéma metier) |
|---|---|---|
| RG01 | index uniques filtrés : un car / un chauffeur ne part pas deux fois à la même heure ; arrivée > départ ; statut de car DISPONIBLE | arrivée prévue = départ + durée de la ligne ; chevauchement ; 8 h de repos comptées depuis l'arrivée prévue du départ précédent : p_programmer_depart (50003) |
| RG02 | **index unique filtré (id_depart, num_siege) hors billets annulés** : un siège vendu une seule fois, et libéré quand le billet passe à ANNULE ; siège ≥ 1 | billets ≤ places, siège ≤ nb_places du car : p_vendre_billet, fn_sieges_libres (50002) |
| RG03 | tarifs historisés, prix figé dans BILLET | fn_prix_billet, non-chevauchement des périodes |
| RG04 | statut du départ (PROGRAMME, CLOTURE, ANNULE) | fermeture 15 min avant : p_vendre_billet (50001) |
| RG05 | montant remboursé entre 0 et le prix ; cohérence statut / date / montant | fn_montant_rembourse, p_annuler_billet (50008) |
| RG06 | poids > 0 et ≤ 50 kg ; tranches 0-5, 5-20, 20-50 | fn_tarif_colis (forfait + 2 %) (50004) |
| RG07 | ARRET (villes desservies), capacite_soute_kg | p_charger_colis (50004, 50005) |
| RG08 | liste fermée des statuts ; colis chargé = départ connu | ordre sans retour : trg_statut_colis (50007) |
| RG09 | code_retrait, frais_magasinage ≥ 0, retrait = date + agence | fn_frais_magasinage, p_retirer_colis (50006) |
| RG10 | JOURNAL_AUDIT type REJET avec code 50001-50009 et motif obligatoires | ROLLBACK puis écriture dans le journal |
| RG11 | cohérence de l'annulation | trg_billet_immuable (50009) |
| RG12 | MANIFESTE unique par départ, taux entre 0 et 100 | p_cloturer_depart |
| RG13 | DEPART.est_supplementaire + départ initial ; ALERTE | p_surveiller_departs |
| RG14 | statut RETOURNE, ALERTE COLIS_SOUFFRANCE / COLIS_RETOUR | p_detecter_souffrance |
| RG15 | un arrêté par agence et par jour ; écart calculé (colonne persistée) | p_arreter_caisse, alerte ECART > 5 000 |
| RG16 | **OBJECTIF_LIGNE unique ligne × mois** | lecture en BI (Fait_Objectif) |
| RG17 | statut de car contrôlé, JOURNAL_AUDIT | trg_audit_tarif, trg_audit_car |

---

## 3. Hypothèses (à confirmer avec le cahier des charges complet ou en groupe)

- **H01** Le script 01 supprime une base du même nom avant de la recréer (installation de zéro, poste de développement).
- **H02** Classement French_CI_AS.
- **H03** Récupération FULL, pour la sauvegarde complète + différentielle de la section 4.5.
- **H04** Une ligne est exploitée dans les deux sens ; DEPART porte `sens` (ALLER / RETOUR) au lieu de créer 16 lignes.
- **H05** LIGNE porte `distance_km` (KPI recette par kilomètre) et `duree_prevue_min` (calcul du chevauchement RG01).
- **H06** ARRET contient aussi les deux terminus (ordre 1 et dernier).
- **H07** La classe est portée par le siège : sièges 1 à `nb_places_vip` en VIP, le reste en classique. Le billet garde sa classe.
- **H08** Le tarif colis dépend de la ligne (la grille de la synthèse donne des forfaits différents par ligne).
- **H09** Le colis connaît sa ligne dès le dépôt, pour calculer son tarif.
- **H10** VILLE porte une région (facultatif).
- **H11** Un seul manifeste par départ, sous forme d'en-tête chiffré ; le détail se lit dans BILLET et COLIS, qui sont immuables.
- **H12** Un remboursement est un encaissement négatif, ce qui rend la recette nette = somme des encaissements.
- **H13** Les canaux WEB et ANDROID n'ont pas d'agence d'encaissement.

## 4. Questions ouvertes

**PR #6 (RG01, RG02) :** approuvée par Habib le 21/12. Le texte suit le modèle (un chauffeur par départ, un billet sur la ligne entière), sans l'écrire noir sur blanc. Les précisions de Habib sont reprises ici :
- repos de 8 h compté depuis l'arrivée prévue du départ précédent : DEPART.date_heure_arrivee_prevue existe pour ça ;
- fin d'un départ = heure de départ + durée de la ligne : LIGNE.duree_prevue_min ;
- statut du car : la table CAR utilise maintenant **DISPONIBLE** (au lieu de EN_SERVICE), la même valeur que RG01 ;
- siège libre quand le billet est ANNULE, numéro de 1 au nombre de places : index filtré + contrôle dans p_vendre_billet.

Restent ouverts : les places comptées par classe (H07), et RG03 à RG17 à reformuler par Murphy.

**Pour le groupe :**
5. Qui passe un colis à ARRIVE, et à quel moment ? Le magasinage (RG09, T09 : J+9 donne 800 FCFA) se compte depuis l'arrivée.
6. RG12 « absents marqués » : comment sait-on qu'un passager est monté ? Le modèle prévoit le statut ABSENT, mais aucune procédure d'embarquement n'est listée.
7. T01 attend un billet à 5 000 FCFA sur Ngaoundéré-Garoua, alors que la grille passe à 5 500 au 01/07/2026. Il faut fixer la date du départ de test (Murphy pour les scénarios, Habib pour le chargement des tarifs).

## 5. Pour Habib (script 04, référentiels)

- Respecter les noms de colonnes ci-dessus.
- Dates au format ISO complet : `'2026-07-01'` pour une DATE, `'2026-12-22T07:00:00'` pour une DATETIME2 (sans les secondes, SQL Server refuse).
- TARIF_LIGNE : une ligne jusqu'au `2026-06-30` (date_fin), puis une ligne à +500 FCFA à partir du `2026-07-01` (date_fin NULL).
- TARIF_COLIS : tranches `0-5`, `5-20`, `20-50` (minimum exclu, maximum inclus).
- Lancer les scripts avec `SET QUOTED_IDENTIFIER ON` (par défaut dans SSMS ; à ajouter si on passe par sqlcmd).

## 6. Changements depuis la version du 21/12

- CAR.statut : EN_SERVICE devient DISPONIBLE (alignement sur RG01).
- Commentaires du script 03 : fin d'un départ, repos de 8 h, bornes du numéro de siège.
- Scripts 01 à 03 relancés de zéro sur SQL Server 2022 : aucune erreur.

## 7. Pousser sur GitHub (à faire par Michel depuis son compte)

```bash
git switch main && git pull
git switch -c sql/schema-l1
# copier sqlserver/01..03 et docs/MCD_MLD_L1.md dans le dépôt
git add sqlserver/01_creer_base.sql sqlserver/02_creer_schemas.sql
git commit -m "[L1] scripts 01 et 02 : base AdamaouaExpress et schémas"
git add sqlserver/03_creer_tables.sql
git commit -m "[L1][RG02][RG16] script 03 : tables et contraintes ref et ops"
git add docs/MCD_MLD_L1.md
git commit -m "[L1] MCD et MLD (brouillon)"
git push -u origin sql/schema-l1
# puis ouvrir la PR vers main, relue par Habib ou Murphy, avec "Closes #<issue L1>"
```

Rappel du cahier des charges : petits commits faits par leur auteur, au moins deux jours de commits par semaine, pas de dépôt massif la veille. Pousser une partie dès ce soir aide. L'usage de l'IA se déclare dans le dossier, et chacun doit pouvoir expliquer chaque ligne.
