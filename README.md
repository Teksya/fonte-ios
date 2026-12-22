# Fonte iOS

L'app iPhone native de [Fonte](https://github.com/Teksya/fonte), en SwiftUI. Elle marche **d'abord sans serveur** : tout est enregistré sur le téléphone (SQLite, avec GRDB ; SwiftData ne compile pas hors de Xcode). La synchro avec le serveur Fonte (compte, coach IA, site) viendra ensuite. Le plan complet est dans [docs/FONCTIONNALITES.md](docs/FONCTIONNALITES.md).

## Ce qui est fait (phase 1)

- **Accueil** : choix d'un programme tout fait (full body, maison, haut/bas, PPL, 5×5, fessiers, haltères seuls, force et volume) ou départ de zéro.
- **Séance** :
  - la prochaine séance de la rotation est proposée ;
  - les séries sont préremplies avec la charge proposée (double progression) ;
  - la colonne « Précédent » montre la dernière fois ;
  - types de série (échauffement, dégressive, échec) et RPE ;
  - supersets ;
  - échauffement automatique et calculateur de disques ;
  - remplacer, retirer et réordonner les exercices ;
  - l'écran reste allumé.
- **Repos** : il se lance quand on coche une série. On peut faire ±15 s ou le passer. Une notification locale prévient à la fin, même app fermée et sans réseau. La **Live Activity** l'affiche sur l'écran verrouillé et dans la Dynamic Island, avec la série suivante.
- **Fin de séance** : durée, séries, volume, **records battus**, et une note.
- **Historique** : par mois, avec le détail de chaque séance. On peut supprimer une séance.
- **Progrès** :
  - les chiffres des 7 derniers jours ;
  - la régularité en semaines d'affilée ;
  - les séries par muscle ;
  - pour chaque exercice : la courbe du 1RM estimé, les records (1RM, charge max, meilleure série, charge max par nombre de reps) et les dernières séances.
- **Corps** : les pesées et le tour de taille, avec une courbe de tendance sur 7 jours.
- **Exercices** : le catalogue de Fonte avec photos et consignes. On peut créer ses propres exercices, avec une note épinglée.

## Ajouté ensuite

- **Nutrition** :
  - les besoins du jour (calories, protéines, glucides, lipides, eau), calculés depuis le profil et la dernière pesée ;
  - le journal par repas ;
  - la recherche dans Ciqual (3 400 aliments, livrés avec l'app, hors ligne) ;
  - les portions habituelles (1 œuf, 1 pot…), les récents, les favoris ;
  - le **scan du code-barres** (Open Food Facts) ;
  - la saisie libre et l'eau.
- **Apple Santé** :
  - la fréquence cardiaque de la montre, en direct pendant la séance puis pour chaque série et la séance entière (moyenne, max) ;
  - les pas, les calories actives et la FC au repos du jour ;
  - les pesées dans les deux sens ;
  - chaque séance enregistrée en « Musculation », sans doublon si la montre en a déjà enregistré une.
- **Apple Watch** : la Live Activity du repos s'affiche dans la Smart Stack de la montre (watchOS 11 et plus), dans un format adapté. Une vraie app montre demandera un build sur Mac (Codemagic), tant que xtool ne sait pas la faire.

- **Objectifs** (Progrès) : une charge sur un exercice (comparée au 1RM estimé) ou un poids de corps, avec la progression et la date estimée d'après la tendance des 12 dernières semaines (`FonteKit/Goals.swift`). Ils restent sur le téléphone.
- **Séries manquantes** (Séance) : pour les grands muscles, les séries faites depuis lundi plus celles des séances prévues, face au repère de 10 par semaine (`FonteKit/WeeklyVolume.swift`), avec des exercices et une séance de rattrapage.
- **Partager une séance type** : par QR code (`fonte://partage?s=…`) ou par lien (`/partage#…` sur le site, qui ne reçoit pas le contenu). Format : `FonteKit/SharedRoutine.swift`, relu par `src/sharedRoutine.ts` du dépôt web.
- **Sauvegarde sans compte** (Plus › Réglages › Mes données) : une copie de la base et des réglages, à restaurer sur un autre iPhone (`LocalBackup.swift`). Une nouvelle table ou un nouveau réglage doit y être ajouté. Les photos de progression n'y sont pas.
- **Photos des exercices** : livrées avec l'app (`Resources/ExercisePhotos`, de free-exercise-db, domaine public), deux par exercice pour montrer le mouvement.

## Rappels et nutrition complète

- **Rappels** (Plus › Rappels) : une liste libre. On en ajoute, on en supprime, on les réordonne, et pour chacun on règle le titre, le texte, l'heure, les jours, et la répétition dans la journée. Six types :
  - **repas** : se tait si le repas est déjà noté, et « Noter » ouvre directement ce repas ;
  - **protéines** : seulement s'il en manque au moins 20 g, avec « +20 g » depuis la notification ;
  - **eau** : s'arrête quand l'objectif est atteint, avec +25 cl ou +50 cl sans ouvrir l'app ;
  - **pesée** : se tait si tu t'es déjà pesé ;
  - **séance** : dit quelle séance de ta rotation t'attend, avec « Démarrer » ;
  - **perso** : n'importe quoi, par exemple « Créatine, 5 g ».

  Au départ, la liste contient : petit-déj 7 h 30, déjeuner 13 h, dîner 19 h, protéines 20 h 30, pesée 7 h 15, plus l'eau et la séance (désactivées).
- **Nutrition** :
  - protéines rapides (+10, +20, +30 g) ;
  - recopier le repas de la veille ;
  - aliments à soi (étiquette pour 100 g) ;
  - **vue semaine** : calories et protéines face aux objectifs ;
  - **dépense réelle** : ce que tu manges, corrigé par la tendance de ton poids sur 3 semaines.

## Onglets

Les mêmes rubriques que le site, en couleur bleue (#2563eb) :

- **Séance** : la prochaine séance, les séances types, la séance en cours.
- **Nutrition** : le journal du jour, l'eau, la semaine.
- **Progrès**, en trois parties : Résumé (historique, bilan du mois, objectifs, semaine), Muscles (corps 3D, niveau de force), Exercices (records, stagnation, chaque exercice).
- **Corps** : le poids et les mensurations.
- **Plus** : programmes, exercices, calculateur 1RM, disques, mes aliments, rappels, compte, et une page Réglages (profil, planning, séance, Apple Santé, calendrier, IA, données).

## Synchro avec le site

Plus › Compte Fonte ouvre la page de connexion de fonte.nullpoint.fr (`/ios/connexion`), qui renvoie un jeton à l'app (`fonte://connexion`). Le jeton est rangé dans le trousseau.

- Une requête `POST /api/sync` envoie ce qui a changé sur le téléphone et reçoit ce qui a changé sur le site : exercices, séances types, séances terminées avec leurs séries, mesures, journal, aliments perso.
- Les lignes se reconnaissent par leur `uuid`. La modification la plus récente gagne. À la première synchro, les exercices et séances types de même nom sont fusionnés.
- Des déclencheurs SQLite (migration `v3-synchro`) tiennent à jour `updatedAt` et notent les suppressions.
- La synchro est automatique : 3 s après chaque changement, au retour du réseau (`NWPathMonitor`), toutes les 5 min app ouverte, et en arrière-plan (`BGAppRefreshTask`, iOS choisit le moment). Sans réseau, l'app marche normalement et les changements attendent. L'eau et les réglages restent sur le téléphone.
- Fin de repos : `Resources/rest-end.wav` (3 bips puis un long, généré par `Support/make-rest-sound.py`). L'app ouverte le joue 3 s avant la fin ; app fermée, la notification part 3 s plus tôt avec ce son.
- Côté serveur : branche `feat/ios-sync` du dépôt web (`src/sync.ts`, migration `0026_add_sync.ts`).

## Apple Watch, widgets, Siri

- **Apple Watch** (`Sources/FonteWatch`) : la série à faire, « Série faite », le repos avec +15 s et Passer, trois tapotements puis un fort à la fin du repos. La montre lance une séance d'entraînement Apple (fréquence cardiaque, calories, anneaux) ; l'iPhone n'en enregistre alors pas une deuxième dans Santé.
- **Widgets** : « Aujourd'hui » (protéines, calories, eau) et « Prochaine séance » (touche pour démarrer), sur l'écran d'accueil et l'écran verrouillé.
- **Siri, Raccourcis, bouton Action** : démarrer la séance, ajouter de l'eau, ajouter des protéines, noter son poids.
- **Centre de contrôle** (iOS 18) : démarrer la séance, ajouter 25 cl d'eau (`ControlWidgets.swift`, `Sources/Shared/ControlIntents.swift`).
- **Liens** : `fonte://seance/demarrer`, `fonte://seance`, `fonte://nutrition`, `fonte://eau/250`, `fonte://corps`, `fonte://partage?s=…`.

Ces fonctions demandent le build Xcode (GitHub Actions) : xtool n'enregistre pas les App Intents et n'embarque pas d'app montre.

## Branches et versions

- `develop` (par défaut) : chaque fonction part de `develop` sur une branche `feature/…` et y revient par une PR.
- `master` : ce qui part sur TestFlight. On y fusionne `develop` quand c'est stable.
- Numéros de version (majeure.mineure.correctif), comme Pelican :
  - **correctif** (`0.2.1`) : corrections de bugs et de sécurité seulement ;
  - **mineure** (`0.3.0`) : nouvelles fonctions, et ce qu'on annonce comme bientôt retiré ;
  - **majeure** (`1.0.0`, `2.0.0`) : peut retirer ce qui était annoncé, ou casser quelque chose (données, synchro avec une ancienne version du site).
- Les versions partent toujours de `master`.
- Publier une version :
  1. monter la version dans `Support/Info.plist` et `project.yml` (`MARKETING_VERSION`), les deux identiques ;
  2. écrire ses nouveautés dans `Resources/changelog.json`, pour les utilisateurs : tutoiement, phrases courtes, sans jargon ;
  3. fusionner dans `master`, puis `git tag testflight-<n>` et `git push origin testflight-<n>`.
- Le workflow refuse un envoi sans nouveautés pour la version, puis crée la release GitHub du tag. L'app montre ces nouveautés une fois, au premier lancement après la mise à jour (et dans Plus > À propos > Nouveautés).

## Structure

```text
Package.swift               L'app et son extension, en paquet Swift (compilé par xtool)
xtool.yml                   Identifiant de l'app, icône, Info.plist, extension de la Live Activity
Support/                    Info.plist de l'app et de l'extension
Resources/AppIcon.png       L'icône
Packages/FonteKit/          Les règles sans interface : 1RM, progression, disques, records, catalogue, programmes
Sources/Fonte/
  FonteApp.swift            Point d'entrée, onglets
  Models/Models.swift       Les données SwiftData (mêmes tables que le serveur)
  Services/                 Séance en cours, minuteur de repos, catalogue de départ
  Views/                    Séance, Exercices, Historique, Progrès, Corps
Sources/FonteWidgets/       La Live Activity du repos
```

`FonteKit` reprend les formules du serveur : `src/gym.ts`, `suggest()` de `src/session.ts` et `src/programs.ts`. Si une règle change d'un côté, change-la de l'autre.

## Développer sous Linux (sans Mac), avec xtool

Une fois pour toutes :

1. Installer Swift 6.4 avec [swiftly](https://www.swift.org/install/linux/). Sur Ubuntu 26.10, ajouter `--platform ubuntu26.04` à `swiftly init`.
2. Installer les paquets système :
   ```bash
   sudo apt-get install binutils gcc g++ libcurl4-openssl-dev libxml2-dev libncurses-dev zlib1g-dev libpython3-dev libz3-dev gnupg2 libimobiledevice-utils zip
   ```
3. Installer [xtool](https://github.com/xtool-org/xtool/releases/latest) dans `~/.local/bin`.
4. Télécharger `Xcode.xip` depuis developer.apple.com, avec ton compte.
5. Lancer `xtool setup` : connexion par clé API App Store Connect, puis le chemin de `Xcode.xip`.
6. Brancher l'iPhone en USB, puis faire « Se fier à cet ordinateur ». Ensuite, activer le mode développeur : Réglages › Confidentialité et sécurité › Mode développeur.

Ensuite, à chaque modification :

```bash
xtool dev
```

Pour installer par le Wi-Fi, quand l'iPhone est déjà appairé :

```bash
xtool dev run --network
```

Pour installer avec Sideloadly, fabriquer l'IPA puis corriger la version de SDK qu'il déclare :

```bash
xtool dev build --ipa -c release
python3 Support/set-sdk-version.py Fonte.ipa
```

Le build sous Linux inscrit « SDK 18.0 » dans le binaire, et iOS 26 et plus affichent alors l'app avec l'ancien design, sans Liquid Glass. Le script remplace cette étiquette par 26.0. Il ne s'applique pas à `xtool dev`, qui signe et installe directement.

Pour les tests de FonteKit, qui tournent sous Linux :

```bash
cd Packages/FonteKit && swift test
```

## Langues

L'app est écrite en français ; l'anglais est dans des catalogues de traductions :

- `Resources/Localizable.xcstrings` : les textes de l'interface (app, widgets, montre) ;
- `Resources/InfoPlist.xcstrings` et `Resources/Watch/InfoPlist.xcstrings` : les demandes d'autorisation ;
- `Resources/AppShortcuts.xcstrings` : les phrases Siri et Raccourcis ;
- `Resources/changelog.json` : les nouveautés, en français (`items`) et en anglais (`en`).

Un texte dans `Text("…")`, `Button("…")`, `Label("…")`… est traduit tout seul. Hors d'une vue (notification, erreur, libellé calculé), écris `String(localized: "…")`. Chaque build GitHub dépose dans ses artefacts `textes-a-traduire` : le catalogue tel qu'Xcode le voit, avec les nouvelles clés à traduire.

Restent en français pour l'instant : les noms d'exercices, de programmes et d'aliments (FonteKit, Ciqual), les réponses du coach IA et les messages du serveur.

## Licence

Le code est sous licence [GPL-3.0](LICENSE) : tu peux le lire, le compiler, le modifier et le redistribuer, à condition de garder la même licence et de publier tes modifications.

Le nom « Fonte » et l'icône ne sont pas couverts par la licence : une version modifiée publiée ailleurs doit changer de nom et d'icône.

Pour héberger ton propre serveur, voir le dépôt du site, puis mets son adresse dans l'app (accueil, ou Plus › Compte Fonte › Serveur, sans compte connecté).
