# sqlserver

Scripts SQL Server 2022 d'ADAMAOUA-EXPRESS. Ils s'installent de zéro, dans
l'ordre ci-dessous, sur une instance SQL Server 2022 (édition Developer
suffisante, avec le service SQL Server Agent démarré), avec un compte
`sysadmin`.

## Ordre d'installation

| Ordre | Script | Contenu | Relançable |
|---|---|---|---|
| 1 | `01_creer_base.sql` | Supprime puis recrée la base `AdamaouaExpress` (French_CI_AS, RECOVERY FULL) | oui, **efface tout** |
| 2 | `02_creer_schemas.sql` | Schémas `ref`, `ops`, `metier`, `bi` | après 01 |
| 3 | `03_creer_tables.sql` | 18 tables et leurs contraintes (8 `ref`, 10 `ops`) | après 01 |
| 4 | `04_charger_referentiels.sql` | 8 villes, 6 agences, 8 lignes et leurs arrêts, 18 cars, 26 chauffeurs, grilles tarifaires | oui |
| 5 | `05_fonctions_calcul.sql` | Fonctions : prix du billet, places libres, remboursement, magasinage, tarif colis | oui |
| 6 | `06_procedures.sql` | Procédures : départs, billets, colis, clôture, arrêté de caisse, surveillance des départs et des colis | oui |
| 7 | `07_declencheurs.sql` | Déclencheurs : billet immuable, statut des colis, audit des tarifs et des cars | oui |
| 8 | `08_vues.sql` | Vues des agences : départs du jour, colis, alertes ouvertes | oui |
| 9 | `09_securite.sql` | 4 rôles, 4 comptes, droits ; test T10 | oui |
| 10 | `10_travaux_planifies.sql` | 2 travaux SQL Server Agent : surveillance des départs (30 min), colis en souffrance (06 h 00) | oui |
| 11 | `99_tests.sql` | Tests de recette, résultat OK ou ECHEC pour chaque contrôle | oui |
| 12 | `11_jeu_essai.sql` | Jeu d'essai (graine fixe) : vide le schéma `ops` puis le remplit, 2 à 3 min | oui, **remplace les données** |

Les tests se lancent d'abord sur la base vide : ils vérifient la couche
métier sans dépendre des données. Le jeu d'essai remplace ensuite les
données de test ; les tests peuvent être relancés après lui, ils restent à
53 sur 53. Le script 12 (index, sauvegarde) viendra en L3.

## Comptes

`09_securite.sql` crée les connexions `APP_GUICHET`, `CHEF_GAROUA`,
`DG_EXPRESS` et `BI_EXTRACT` avec un mot de passe aléatoire que personne ne
connaît. Aucun mot de passe n'est dans ce dépôt : l'administrateur pose le
vrai avec `ALTER LOGIN ... WITH PASSWORD = ...`. Pour que ces comptes se
connectent, l'instance doit être en authentification mixte.

## Installer avec SSMS

1. Se connecter à l'instance (par exemple `localhost`, authentification
   Windows, « Trust server certificate » coché).
2. Ouvrir chaque script dans l'ordre du tableau et l'exécuter (F5).
3. `09_securite.sql` et `99_tests.sql` affichent un tableau OK / ECHEC et
   le nombre de contrôles OK.

## Installer en ligne de commande

Depuis le dossier `sqlserver`, avec `sqlcmd` (option `-I` obligatoire : les
index filtrés exigent `QUOTED_IDENTIFIER ON`) :

```powershell
foreach ($f in '01_creer_base','02_creer_schemas','03_creer_tables','04_charger_referentiels','05_fonctions_calcul','06_procedures','07_declencheurs','08_vues','09_securite','10_travaux_planifies','99_tests','11_jeu_essai') { sqlcmd -S localhost -E -C -I -b -f 65001 -i "$f.sql" }
```

## Résultat attendu

- `09_securite.sql` : **T10, 9 contrôles OK sur 9**.
- `99_tests.sql` : **53 contrôles OK sur 53** (T01 à T09, T11, règles RG07
  à RG17 et vues), sur la base vide comme après le jeu d'essai.
- `11_jeu_essai.sql` : 9 525 départs, 412 149 billets, 64 312 colis,
  3,98 % d'annulations, 62,8 % de remplissage moyen, 12 écarts de caisse ;
  le script s'arrête en erreur si un volume sort des bornes du cahier des
  charges.
- T12 (recette SQL = Power BI) se joue en L4 : voir
  `docs/cahier_de_recette.md`.
