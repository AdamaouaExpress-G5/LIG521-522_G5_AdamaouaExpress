# Dictionnaire de données : base AdamaouaExpress (SQL Server)

Brouillon établi à partir du cahier des charges (colonnes indicatives). À valider par le chef.
Conventions : noms de colonnes en minuscules avec tirets bas, montants en FCFA entiers (INT), dates et heures en DATETIME2(0), statuts en majuscules avec un CHECK.
Les tables, colonnes et valeurs marquées ⚠ sont des ajouts ou des hypothèses.

## Valeurs fixes (CHECK)

| Colonne | Valeurs autorisées |
|---|---|
| CAR.statut | DISPONIBLE, EN_MAINTENANCE |
| DEPART.statut | PROGRAMME, CLOTURE, ANNULE |
| BILLET.classe, TARIF_LIGNE.classe | CLASSIQUE, VIP |
| BILLET.statut | VALIDE, ANNULE, EMBARQUE, ABSENT |
| COLIS.statut | ENREGISTRE, CHARGE, ARRIVE, RETIRE, RETOURNE |
| ENCAISSEMENT.nature | BILLET, COLIS, MAGASINAGE, REMBOURSEMENT |
| ENCAISSEMENT.mode_paiement ⚠ | ESPECES, MOBILE_MONEY, CARTE |
| ALERTE.type_alerte | FAIBLE_REMPLISSAGE, DEPART_SUPPLEMENTAIRE, SOUFFRANCE, ECART |
| ALERTE.statut ⚠ | OUVERTE, TRAITEE |

Tranches de poids des colis (poids_min_kg < poids ≤ poids_max_kg) : 0 à 5 kg, 5 à 20 kg, 20 à 50 kg.

## Schéma ref (référentiels)

### ref.VILLE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_ville | INT IDENTITY | PK | Identifiant |
| nom_ville | NVARCHAR(60) | NOT NULL, UNIQUE | Nom de la ville |
| region | NVARCHAR(40) | NULL | Région |

### ref.AGENCE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_agence | INT IDENTITY | PK | Identifiant |
| nom_agence | NVARCHAR(80) | NOT NULL, UNIQUE | Nom de l'agence |
| id_ville | INT | FK vers VILLE, NOT NULL | Ville de l'agence |
| chef_agence | NVARCHAR(80) | NULL | Chef d'agence |
| telephone | VARCHAR(20) | NULL | Téléphone |

### ref.LIGNE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_ligne | INT IDENTITY | PK | Identifiant |
| id_ville_depart | INT | FK vers VILLE, NOT NULL | Ville de départ |
| id_ville_arrivee | INT | FK vers VILLE, NOT NULL | Ville d'arrivée |
| distance_km | INT | NOT NULL, CHECK > 0 | Distance |
| duree_min | INT | NOT NULL, CHECK > 0 | Durée prévue |

Contraintes : CHECK (id_ville_depart <> id_ville_arrivee), UNIQUE (id_ville_depart, id_ville_arrivee).

### ref.ARRET
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_arret | INT IDENTITY | PK | Identifiant |
| id_ligne | INT | FK vers LIGNE, NOT NULL | Ligne |
| id_ville | INT | FK vers VILLE, NOT NULL | Ville desservie |
| ordre | INT | NOT NULL, CHECK > 0 | Rang sur la ligne |

Contrainte : UNIQUE (id_ligne, ordre). Sert à RG07 (la ligne dessert-elle la destination ?).

### ref.CAR
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_car | INT IDENTITY | PK | Identifiant |
| immatriculation | VARCHAR(15) | NOT NULL, UNIQUE | Plaque |
| nb_places | INT | NOT NULL, CHECK entre 30 et 70 | Nombre de places |
| nb_rangees_vip | INT | NOT NULL, DEFAULT 3 | Rangées VIP |
| capacite_soute_kg | INT | NOT NULL, CHECK > 0 | Capacité de soute |
| statut | VARCHAR(20) | NOT NULL, DEFAULT 'DISPONIBLE' | Statut du car |
| id_agence_rattachement | INT | FK vers AGENCE | Agence de rattachement |

### ref.CHAUFFEUR
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_chauffeur | INT IDENTITY | PK | Identifiant |
| nom_chauffeur | NVARCHAR(60) | NOT NULL | Nom |
| prenom_chauffeur | NVARCHAR(60) | NOT NULL | Prénom |
| numero_permis | VARCHAR(30) | NOT NULL, UNIQUE | Permis |
| id_agence_rattachement | INT | FK vers AGENCE | Agence de rattachement |

### ref.TARIF_LIGNE (historisé)
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_tarif_ligne | INT IDENTITY | PK | Identifiant |
| id_ligne | INT | FK vers LIGNE, NOT NULL | Ligne |
| classe | VARCHAR(10) | NOT NULL | CLASSIQUE ou VIP |
| prix_fcfa | INT | NOT NULL, CHECK > 0 | Prix du billet |
| date_debut | DATE | NOT NULL | Début de validité |
| date_fin | DATE | NULL | Fin de validité (NULL = en cours) |

Contrainte : CHECK (date_fin IS NULL OR date_fin >= date_debut). Pas de chevauchement de périodes pour une même ligne et une même classe.

### ref.TARIF_COLIS (historisé)
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_tarif_colis | INT IDENTITY | PK | Identifiant |
| id_ligne | INT | FK vers LIGNE, NOT NULL | Ligne |
| poids_min_kg | DECIMAL(5,1) | NOT NULL | Borne basse exclue |
| poids_max_kg | DECIMAL(5,1) | NOT NULL | Borne haute incluse |
| forfait_fcfa | INT | NOT NULL, CHECK > 0 | Forfait de la tranche |
| date_debut | DATE | NOT NULL | Début de validité |
| date_fin | DATE | NULL | Fin de validité |

Contrainte : CHECK (poids_max_kg > poids_min_kg AND poids_max_kg <= 50).

## Schéma ops (opérations)

### ops.DEPART
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_depart | INT IDENTITY | PK | Identifiant |
| id_ligne | INT | FK vers LIGNE, NOT NULL | Ligne |
| id_car | INT | FK vers CAR, NOT NULL | Car |
| id_chauffeur | INT | FK vers CHAUFFEUR, NOT NULL | Chauffeur |
| date_heure_depart | DATETIME2(0) | NOT NULL | Départ |
| date_heure_arrivee_prevue ⚠ | DATETIME2(0) | NOT NULL | Arrivée prévue (pour RG01) |
| statut | VARCHAR(10) | NOT NULL, DEFAULT 'PROGRAMME' | Statut |
| taux_remplissage | DECIMAL(5,2) | NULL | Rempli à la clôture (RG12) |

### ops.PASSAGER
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_passager | INT IDENTITY | PK | Identifiant |
| nom_passager | NVARCHAR(100) | NOT NULL | Nom |
| telephone | VARCHAR(20) | NULL | Téléphone |
| numero_piece | VARCHAR(30) | NULL | Pièce d'identité (facultatif) |

### ops.BILLET
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_billet | INT IDENTITY | PK | Numéro du billet |
| id_depart | INT | FK vers DEPART, NOT NULL | Départ |
| num_siege | INT | NOT NULL, CHECK > 0 | Siège |
| classe | VARCHAR(10) | NOT NULL | CLASSIQUE ou VIP |
| id_passager | INT | FK vers PASSAGER, NOT NULL | Passager |
| prix_fcfa | INT | NOT NULL | Prix payé (RG03) |
| id_agence | INT | FK vers AGENCE, NOT NULL | Agence de vente |
| guichetier | NVARCHAR(60) | NOT NULL | Guichetier |
| date_vente | DATETIME2(0) | NOT NULL | Date de vente |
| statut | VARCHAR(10) | NOT NULL, DEFAULT 'VALIDE' | Statut |
| montant_rembourse_fcfa | INT | NOT NULL, DEFAULT 0 | Remboursement (RG05) |
| date_annulation ⚠ | DATETIME2(0) | NULL | Date d'annulation |

Index unique filtré sur (id_depart, num_siege) pour les billets dont le statut n'est pas ANNULE (RG02).

### ops.COLIS
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_colis | INT IDENTITY | PK | Numéro du colis |
| nom_expediteur | NVARCHAR(100) | NOT NULL | Expéditeur |
| telephone_expediteur | VARCHAR(20) | NULL | Téléphone expéditeur |
| nom_destinataire | NVARCHAR(100) | NOT NULL | Destinataire |
| telephone_destinataire | VARCHAR(20) | NULL | Téléphone destinataire |
| id_ville_origine | INT | FK vers VILLE, NOT NULL | Ville d'origine |
| id_ville_destination | INT | FK vers VILLE, NOT NULL | Ville de destination |
| poids_kg | DECIMAL(5,1) | NOT NULL, CHECK > 0 et <= 50 | Poids (RG06) |
| valeur_declaree_fcfa | INT | NOT NULL, CHECK >= 0 | Valeur déclarée |
| tarif_fcfa | INT | NOT NULL | Tarif calculé (RG06) |
| code_retrait | VARCHAR(8) | NOT NULL | Code remis à l'expéditeur |
| id_agence_depart | INT | FK vers AGENCE, NOT NULL | Agence de départ |
| id_agence_arrivee | INT | FK vers AGENCE, NOT NULL | Agence d'arrivée |
| id_depart | INT | FK vers DEPART, NULL | Départ de chargement |
| statut | VARCHAR(10) | NOT NULL, DEFAULT 'ENREGISTRE' | Statut (RG08) |
| date_enregistrement | DATETIME2(0) | NOT NULL | Date d'enregistrement |
| date_arrivee | DATETIME2(0) | NULL | Date d'arrivée |
| date_retrait | DATETIME2(0) | NULL | Date de retrait |
| piece_retrait ⚠ | VARCHAR(30) | NULL | Pièce présentée au retrait (RG09) |
| frais_magasinage_fcfa | INT | NOT NULL, DEFAULT 0 | Frais (RG09) |

Index conseillé : (id_agence_arrivee, statut, date_arrivee) pour RG14.

### ops.MANIFESTE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_manifeste | INT IDENTITY | PK | Identifiant |
| id_depart | INT | FK vers DEPART, NOT NULL, UNIQUE | Départ clos |
| date_cloture | DATETIME2(0) | NOT NULL | Date de clôture |
| nb_passagers | INT | NOT NULL | Passagers (figé) |
| poids_colis_kg | DECIMAL(7,1) | NOT NULL | Poids des colis (figé) |

### ops.ENCAISSEMENT
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_encaissement | INT IDENTITY | PK | Identifiant |
| id_agence | INT | FK vers AGENCE, NOT NULL | Agence |
| date_encaissement | DATETIME2(0) | NOT NULL | Date et heure |
| nature | VARCHAR(15) | NOT NULL | Nature de l'opération |
| id_reference | INT | NOT NULL | Numéro du billet ou du colis |
| montant_fcfa | INT | NOT NULL, CHECK > 0 | Montant (la nature donne le sens) |
| mode_paiement | VARCHAR(15) | NOT NULL | Mode de paiement |
| guichetier | NVARCHAR(60) | NOT NULL | Guichetier |

### ops.ARRETE_CAISSE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_arrete | INT IDENTITY | PK | Identifiant |
| id_agence | INT | FK vers AGENCE, NOT NULL | Agence |
| date_arrete | DATE | NOT NULL | Jour concerné |
| especes_attendues_fcfa | INT | NOT NULL | Ventes moins remboursements |
| especes_comptees_fcfa | INT | NOT NULL | Espèces comptées |
| ecart_fcfa | INT | NOT NULL | Comptées moins attendues (RG15) |

Contrainte : UNIQUE (id_agence, date_arrete).

### ops.OBJECTIF_LIGNE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_objectif | INT IDENTITY | PK | Identifiant |
| id_ligne | INT | FK vers LIGNE, NOT NULL | Ligne |
| mois | DATE | NOT NULL | Premier jour du mois |
| objectif_fcfa | INT | NOT NULL, CHECK > 0 | Objectif de recette (RG16) |

Contrainte : UNIQUE (id_ligne, mois).

### ops.ALERTE
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_alerte | INT IDENTITY | PK | Identifiant |
| type_alerte | VARCHAR(25) | NOT NULL | Type |
| id_depart | INT | FK vers DEPART, NULL | Départ concerné |
| id_colis | INT | FK vers COLIS, NULL | Colis concerné |
| id_agence | INT | FK vers AGENCE, NULL | Agence concernée |
| date_alerte | DATETIME2(0) | NOT NULL | Date de création |
| message | NVARCHAR(300) | NOT NULL | Message |
| statut | VARCHAR(10) | NOT NULL, DEFAULT 'OUVERTE' | Statut |

### ops.JOURNAL_AUDIT (RG17)
| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_audit | INT IDENTITY | PK | Identifiant |
| nom_table | VARCHAR(40) | NOT NULL | Table modifiée |
| cle_enregistrement | VARCHAR(40) | NOT NULL | Clé de la ligne modifiée |
| colonne | VARCHAR(40) | NOT NULL | Colonne modifiée |
| ancienne_valeur | NVARCHAR(100) | NULL | Avant |
| nouvelle_valeur | NVARCHAR(100) | NULL | Après |
| utilisateur | NVARCHAR(60) | NOT NULL | Qui |
| date_modification | DATETIME2(0) | NOT NULL | Quand |

### ops.JOURNAL_REJET ⚠ (RG10, table ajoutée)
Le cahier des charges demande de journaliser les rejets mais ne liste pas de table pour cela. Ajout proposé, à justifier dans le dossier.

| Colonne | Type | Contraintes | Description |
|---|---|---|---|
| id_rejet | INT IDENTITY | PK | Identifiant |
| nom_procedure | VARCHAR(60) | NOT NULL | Procédure appelée |
| code_erreur | INT | NOT NULL | 50001 à 50009 |
| motif | NVARCHAR(300) | NOT NULL | Motif du rejet |
| parametres | NVARCHAR(500) | NULL | Paramètres reçus |
| utilisateur | NVARCHAR(60) | NOT NULL | Qui |
| date_rejet | DATETIME2(0) | NOT NULL | Quand |
