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
| 6 | `06_procedures.sql` | Procédures : départs, billets, colis, clôture, arrêté de caisse, surveillance des départs et des colis | oui |
| 7 | `07_declencheurs.sql` | Déclencheurs : billet immuable, statut des colis, audit des tarifs et des cars | oui |
| 8 | `08_vues.sql` | Vues des agences : départs du jour, colis, alertes ouvertes | oui |
| 99 | `99_tests.sql` | Tests de recette, résultat OK ou ECHEC pour chaque contrôle | oui |

Les scripts 09 à 12 viendront avec les jalons L2 et L3.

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
foreach ($f in '01_creer_base','02_creer_schemas','03_creer_tables','04_charger_referentiels','05_fonctions_calcul','06_procedures','07_declencheurs','08_vues','99_tests') { sqlcmd -S localhost -E -C -I -b -f 65001 -i "$f.sql" }
```

## Résultat attendu

`99_tests.sql` : **53 contrôles OK sur 53** (T01 à T09, T11, règles RG07 à
RG17 et vues). T10 (sécurité) arrive avec `09_securite.sql`, T12 en L4.
