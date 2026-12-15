# Fonte iOS

L'app iPhone native de [Fonte](https://github.com/Teksya/fonte), en SwiftUI. Elle marche **d'abord sans serveur** : tout est enregistré sur le téléphone (SQLite, avec GRDB ; SwiftData ne compile pas hors de Xcode). La synchro avec le serveur Fonte (compte, coach IA, site) viendra ensuite. Le plan complet est dans [docs/FONCTIONNALITES.md](docs/FONCTIONNALITES.md).

## Ce qui est fait (phase 1)

- **Accueil** : choix d'un programme tout fait (full body, maison, haut/bas, PPL, 5×5) ou départ de zéro.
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
- **Progrès** : l'historique, les chiffres de la semaine, les séries par muscle, chaque exercice.
- **Corps** : le poids et les mensurations.
- **Plus** : programmes, exercices, calculateur 1RM, disques, mes aliments, rappels, et les réglages (profil, séance, Apple Santé, à propos).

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
