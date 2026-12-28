# sqlserver

Scripts SQL Server 2022 d'ADAMAOUA-EXPRESS. Ils s'installent de zéro, dans
l'ordre ci-dessous, sur une instance SQL Server 2022 (édition Developer
suffisante), avec un compte `sysadmin`.

## Ordre d'installation

| Ordre | Script | Contenu | Relançable |
|---|---|---|---|
| 1 | `01_creer_base.sql` | Supprime puis recrée la base `AdamaouaExpress` (French_CI_AS, RECOVERY FULL) | oui, **efface tout** |
| 2 | `02_creer_schemas.sql` | Schémas `ref`, `ops`, `metier`, `bi` | après 01 |
| 3 | `03_creer_tables.sql` | 18 tables et leurs contraintes (8 `ref`, 10 `ops`) | après 01 |
| 4 | `04_charger_referentiels.sql` | Villes, agences, lignes, arrêts, cars, chauffeurs, grilles tarifaires | oui |
| 5 | `05_fonctions_calcul.sql` | Fonctions : prix du billet, places libres, remboursement, magasinage, tarif colis | oui |
| 6 | `06_procedures.sql` | Procédures : programmer un départ, vendre et annuler un billet | oui |
| 7 | `07_declencheurs.sql` | Déclencheurs : billet immuable | oui |
| 99 | `99_tests.sql` | Tests de recette, résultat OK ou ECHEC pour chaque contrôle | oui |

Les scripts 08 à 12 viendront avec les jalons L2 et L3.

## Installer avec SSMS

1. Se connecter à l'instance (par exemple `localhost`, authentification
   Windows, « Trust server certificate » coché).
2. Ouvrir chaque script dans l'ordre et l'exécuter (F5).
3. Ouvrir `99_tests.sql`, l'exécuter : le dernier message indique le nombre
   de contrôles OK.

## Installer en ligne de commande

Depuis le dossier `sqlserver`, avec `sqlcmd` (option `-I` obligatoire : les
index filtrés exigent `QUOTED_IDENTIFIER ON`) :

```powershell
foreach ($f in '01_creer_base','02_creer_schemas','03_creer_tables','04_charger_referentiels','05_fonctions_calcul','06_procedures','07_declencheurs','99_tests') { sqlcmd -S localhost -E -C -I -b -f 65001 -i "$f.sql" }
```

## Résultat attendu

`99_tests.sql` : **24 contrôles OK sur 24** (T01 à T06 et T08). Les tests
T07 et T09 à T11 arriveront en L2, T12 en L3.
