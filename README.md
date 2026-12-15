# Fonte iOS

L'app iPhone native de [Fonte](https://github.com/Teksya/fonte), en SwiftUI. Elle marche **d'abord sans serveur** : tout est enregistré sur le téléphone (SwiftData). La synchro avec le serveur Fonte (compte, coach IA, site) viendra ensuite. Le plan complet est dans [docs/FONCTIONNALITES.md](docs/FONCTIONNALITES.md).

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
   sudo apt-get install binutils gcc g++ libcurl4-openssl-dev libxml2-dev libncurses-dev zlib1g-dev libpython3-dev libz3-dev gnupg2 libimobiledevice-utils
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

Pour les tests de FonteKit, qui tournent sous Linux :

```bash
cd Packages/FonteKit && swift test
```
