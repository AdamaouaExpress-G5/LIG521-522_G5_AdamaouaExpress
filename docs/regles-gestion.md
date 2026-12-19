## RG01 : Programmation d'un départ
Un départ réunit une ligne, un car DISPONIBLE, un chauffeur, une date et une heure.
Un car ou un chauffeur ne peut pas être sur deux départs qui se chevauchent, et le
chauffeur doit avoir au moins 8 h de repos entre deux départs.
Test : programmer un chauffeur 5 h après son arrivée doit renvoyer l'erreur 50003 (T04).

## RG02 : Places et sièges
Le nombre de billets VALIDES d'un départ ne dépasse jamais le nombre de places du car,
et un siège n'est vendu qu'une seule fois par départ.
Test : vendre deux fois le siège 14 sur le même départ doit renvoyer l'erreur 50002 (T02).