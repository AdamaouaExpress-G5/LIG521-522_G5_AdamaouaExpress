# LIG521-522_G5_AdamaouaExpress

Mini-projet LIG 521 / LIG 522, groupe 5 : base de données et couche métier
d'ADAMAOUA-EXPRESS (transport de voyageurs et de colis) sous SQL Server 2022,
portage Oracle et tableau de bord Power BI.

## Équipe

| Membre | Rôle | Compte GitHub |
|---|---|---|
| ELOUNDOU MBANG Ferdinand Michel | Chef de projet, architecte, administrateur BD | `Ferdinand-Michel` |
| YANETI MONGLO Habib Joseph | **Adjoint** ; couche métier, portage Oracle, client léger | `yanetihabib5002-eng` |
| GNONGO SOCK Murphy Analka | Power BI, recette fonctionnelle | `sockplateforme-afk` |

**Adjoint : YANETI MONGLO Habib Joseph.** Il peut fusionner dans `main` et
poser les étiquettes des jalons uniquement en cas d'absence du chef, annoncée
par écrit dans une issue du dépôt.

## Organisation

- Chacun travaille sur sa propre branche et fait des commits personnels.
- Rien n'est fusionné dans `main` sans pull request relue par un autre membre.
- Le chef fusionne, pose les étiquettes annotées des jalons (L0 à L4) et
  vérifie que le projet s'installe de zéro avant chaque dépôt.
- Le journal de bord est tenu chaque semaine : [docs/journal_de_bord.md](docs/journal_de_bord.md).

## Dossiers

| Dossier | Contenu |
|---|---|
| `sqlserver/` | Scripts SQL Server, à lancer dans l'ordre : voir [sqlserver/README.md](sqlserver/README.md) |
| `oracle/` | Portage Oracle |
| `bi/` | Power BI et dictionnaire des KPI |
| `client/` | Client léger |
| `docs/` | Cadrage, modèle de données, règles de gestion, journal de bord |
