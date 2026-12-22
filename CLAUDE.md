# Fonte iOS — passation pour Claude

À lire en premier. Ce fichier résume une longue session de travail (15 décembre 2026) faite sous Linux : l'état exact du projet, les décisions prises et pourquoi, et la suite.

## Mise à jour (22 décembre 2026) — la plus récente

- **Pas de carte de salle de sport** (« Ma salle », Fitness Park) : retirée de l'app et du site à la demande de l'utilisateur (usage pas vraiment autorisé). Ne pas la remettre.
- Couleurs : `.fonte` (texte, icônes, courbes) s'éclaircit en mode sombre ; `.fonteFill` pour un fond sous du texte blanc.
- `attempt { }` affiche les échecs d'écriture (`FailureAlert` dans `FonteApp.swift`).
- Nouveautés 0.4.0 : objectif de la semaine et 12 dernières semaines (`WeeklyTrendSection.swift`), séance faite → séance type (`createRoutine(from:)`), note épinglée et superset depuis la séance, export CSV sans compte (`DataExport.localCSV`).
- Aussi dans la 0.4.0 : objectifs chiffrés (table `goal`, migration `v6-objectifs`), séries manquantes (`MissingSetsView.swift`), partage d'une séance type (`ShareRoutineView.swift`, page `/partage` du dépôt web, à déployer pour que les liens marchent), sauvegarde sans compte (`LocalBackup.swift` : y ajouter toute nouvelle table), photos d'exercices livrées avec l'app, trois programmes de plus (aussi dans `src/programs.ts` du site), boutons du Centre de contrôle (`ControlWidgets.swift`).
- Affichage de la 0.4.0 : Progrès en trois parties (Résumé, Muscles, Exercices), réglages regroupés dans Plus › Réglages (`SettingsView`), courbe d'un exercice au choix (`ExerciseTrendSection.swift`, calcul dans `FonteKit/ExerciseTrend.swift`), bilan du mois partageable (`MonthlyRecapView.swift`, `MonthRecap.swift`).

## Mise à jour (16 décembre 2026)

- Anglais : catalogues `Resources/*.xcstrings` (voir « Langues » du README). Textes hors vues : `String(localized:)`.
- Dépôt public, licence GPL-3.0 (`LICENSE`) ; le nom et l'icône restent réservés.
- Accueil : premier écran « Compte Fonte » (se connecter ou créer un compte, autre serveur, ou continuer sans compte). Le serveur se règle sans compte connecté (`SyncService.setServer`, `ServerField`), aussi dans Plus › Compte Fonte.
- **Branches** : `master` (stable) et `develop` (intégration). Chaque fonction part de `develop` sur une branche `feature/…` et y revient ; `develop` est fusionnée dans `master` quand c'est stable. Les anciennes `feat/*` sont toutes contenues dans `develop`.
- Fin de séance : bilan partageable en image (`WorkoutShareCard` dans `FinishSheet.swift`), records « à N reps » (`RecordKind.reps`).
- Progrès : records de l'année (`DashboardFigures.yearRecords`, `YearRecordsView`).
- Calendrier d'iOS : séances faites recopiées dans un calendrier « Fonte » (`CalendarService.swift`, Plus > Calendrier). Les séances prévues restent dans l'agenda abonné du site.
- Montre : pages côte à côte (`.page`) au lieu de verticales, pour que la couronne règle le volume sans faire défiler.
- Mensurations complètes (`BodyMetric.parts`, migration `v5-mensurations-decharge`), synchronisées dans `measurements` (ignoré si absent : ancienne version du site ou de l'app).
- Niveau de force (`FonteKit/Strength.swift`) : 1RM estimé / poids du corps sur squat, couché, soulevé de terre, militaire, rowing barre.
- Décharge planifiée (`FonteKit/Deload.swift`, `DeloadPlan.swift`, Plus > Séance) : semaine de décharge toutes les N semaines, charges −10 % et une série de moins ; `workout.isDeload` (local, pas synchronisé) exclut ces séances des charges proposées.
- Repas estimé par photo (`EstimateMealView`) : route `POST /api/ios/nutrition/estimate` avec `image`, branche `feat/ios-measurements-photo` du dépôt web (pas encore déployée : sans elle, photo et synchro des mensurations ne marchent pas).

## Mise à jour (15 décembre 2026, nuit)

- **Branche de travail : `feat/parite-site`** (partie de `feat/sync`). Builds TestFlight 6 à 8 envoyés depuis elle (tags `testflight-6`…`8`).
- **Parité avec le site** : recettes (tables `recipe`, `recipeItem`, migration `v4-recettes`), aliments à soi modifiables avec portion, guide nutrition, historique cherchable et modifiable (séance passée, séries), masse grasse et notes, stagnation, barre « OK » sur tous les claviers (`KeyboardDoneBar.swift`), bips de repos tenus toute la séance (`RestSound.hold`).
- **IA native** (`Sources/Fonte/Views/AI`, client `Services/FonteAPI.swift`) : coach, réglages IA, estimation de repas, plan de repas, bilans. Elle appelle l'API `/api/ios/*` du serveur avec le jeton de la synchro. Contrat : `docs/api-ios.md` du dépôt web, branche **`feat/ios-api`** (synchro réécrite : `/api/ios/sync`, `/api/ios/token`, `/ios/connexion`). L'ancienne branche `feat/ios-sync` est perdue.
- Tant que `feat/ios-api` n'est pas déployée sur fonte.nullpoint.fr, ne pas envoyer cette version sur TestFlight : la synchro et l'IA échoueraient.
- Plus aucune page du site dans l'app : profil public, compte et planning, données (export, import) et suppression du compte sont natifs (`Views/More`), sur les routes « Compte » de `docs/api-ios.md` (branche `feat/ios-api-compte` du dépôt web).

## Mise à jour (15 décembre 2026, soir)

Plusieurs points plus bas sont dépassés :

- **Dépôt** : https://github.com/Teksya/fonte-ios (public depuis le 16 décembre 2026). Branches : `develop` (par défaut) et `master`.
- **Build de référence : Xcode sur GitHub Actions** (`.github/workflows/ios.yml`, projet généré par XcodeGen depuis `project.yml`, préparation dans `Support/ci-prepare.sh`). IPA non signé dans les artefacts, installé avec Sideloadly. Le build xtool (`Package.swift`, `xtool.yml`) compile toujours, mais sans App Intents ni app montre.
- **App Intents actifs** dans le build Xcode (drapeau `APP_INTENTS`) : boutons de la Live Activity (`Sources/Shared/RestIntents.swift`), Siri / Raccourcis / bouton Action (`AppShortcuts.swift`).
- **App Apple Watch** (`Sources/FonteWatch`) : séance au poignet, « Série faite », repos avec vibrations, séance d'entraînement Apple. Lien avec l'iPhone : `WatchBridge.swift` (WatchConnectivity, état `WatchState` dans FonteKit).
- **Widgets** écran d'accueil et verrouillé (`HomeWidgets.swift`), via le groupe `group.fr.fonte.app` (`WidgetSnapshot`, écrit par `WidgetService.swift`).
- **Synchro avec le site** (`SyncService.swift`) ; côté serveur, branche `feat/ios-sync` du dépôt web (pas encore déployée).
- **Licence Apple Developer active.** `.github/workflows/testflight.yml` signe et envoie sur TestFlight (lancement manuel) une fois les secrets `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID` ajoutés au dépôt.

## Le projet

App iPhone native (SwiftUI) de **Fonte**, un carnet de musculation déjà en ligne en version web : https://github.com/Teksya/fonte (Node, Navette, SQLite, coach IA Claude). L'utilisateur a payé la licence Apple Developer (99 €/an), mais elle **n'était pas encore active** : pas d'accès à App Store Connect.

- Code et commentaires en **français**. L'app **tutoie**, sans point d'exclamation, et sans emoji dans l'interface.
- Les **chiffres viennent du code** (1RM, charges proposées, besoins). L'IA conseille mais ne fixe jamais les chiffres de référence. Mêmes règles que le serveur web.

## Ce qui est fait

Voir `README.md` (fonctions) et `docs/FONCTIONNALITES.md` (comparatif avec Hevy, Strong, Fitbod, MacroFactor, et phases).

- **Séance** :
  - programmes tout faits, rotation des séances ;
  - séries avec colonne « Précédent », charge proposée (double progression) ;
  - types de série et RPE, supersets ;
  - échauffement automatique, calculateur de disques ;
  - remplacer ou réordonner un exercice.
- **Repos** : notification locale, et Live Activity (écran verrouillé, Dynamic Island, Smart Stack de l'Apple Watch en `.small`).
- **Fin de séance** et records, **historique**, **progrès** (Swift Charts).
- **Nutrition** :
  - besoins (Mifflin-St Jeor), journal par repas ;
  - Ciqual livré avec l'app (`Resources/ciqual-2025.json`), portions, favoris, récents ;
  - scan du code-barres (VisionKit + Open Food Facts), saisie libre, eau, protéines rapides ;
  - recopier un repas, aliments perso ;
  - vue semaine et **dépense réelle adaptative** (`FonteKit/Adaptive.swift`).
- **Apple Santé** (`HealthService.swift`) :
  - fréquence cardiaque en direct, puis par série ;
  - pas, kcal actives, FC au repos ;
  - poids dans les deux sens ;
  - séance enregistrée en `traditionalStrengthTraining`, sans doublon si la montre en a déjà une.
- **Rappels** : liste libre et modifiable (`ReminderService.swift`, `RemindersView.swift`) :
  - types repas, protéines, eau, pesée, séance, perso ;
  - ils se taisent quand c'est déjà fait ;
  - actions dans la notification (+25 cl, +20 g, Noter, Démarrer).

## Décisions importantes (ne pas défaire sans raison)

- **xtool** (https://github.com/xtool-org/xtool) compile l'app **sans Mac** : `Package.swift` + `xtool.yml`, pas de projet Xcode.
- **GRDB, pas SwiftData** : les macros de SwiftData (`@Model`) ne compilent pas hors de Xcode. Les tables sont dans `Sources/Fonte/Data/AppDatabase.swift` (migrations). La lecture réactive passe par `LiveQuery.swift` (ValueObservation).
- **FonteKit** (`Packages/FonteKit`) contient toutes les règles sans interface (1RM, progression, records, nutrition, aliments, dépense adaptative, catalogue, programmes). Il compile et se teste **sous Linux** avec `swift test` : 23 tests, tous verts. Ce sont les mêmes formules que `src/gym.ts`, `src/session.ts`, `src/nutrition.ts` et `src/foods.ts` du serveur.
- L'app est en mode Swift 5 (`swiftLanguageMode(.v5)`). FonteKit est en Swift 6.
- **Pas d'App Intents pour l'instant** : xtool ne génère pas encore leur métadonnée (PR xtool #397 non fusionnée). Les vrais boutons dans la Live Activity, Siri, les Raccourcis et les boutons de widgets interactifs ne seraient donc pas enregistrés par iOS. Solution prévue : des liens `fonte://…` (schéma d'URL, `onOpenURL`), plus de vrais App Intents protégés par un drapeau de compilation, à activer quand l'app sera compilée avec Xcode (Codemagic) ou quand xtool les gérera.
- **Pas d'app Apple Watch native** : xtool ne sait pas l'embarquer (PR #498). La Live Activity s'affiche déjà sur la montre.

## État de la compilation et de l'installation

- Sous Linux (Ubuntu 26.10), le build **réussit** : `xtool dev build --ipa -c release` produit `Fonte.ipa`, avec l'extension `FonteWidgets.appex` et la table Ciqual. Ce fichier est sur cette clé : `..\Fonte.ipa`.
- **Pas encore installé sur l'iPhone.** La connexion d'xtool par mot de passe échoue avec un **HTTP 503** de `gsa.apple.com` (bug xtool #510), même avec xtool compilé depuis `main` (commit 27c3022).
- **Étape en cours** : l'utilisateur passe sous **Windows** pour installer `Fonte.ipa` avec **Sideloadly** (identifiant Apple gratuit, l'app expire au bout de 7 jours). Voir `..\LISEZ-MOI-Windows.txt`. Aide-le pas à pas si ça bloque. Il ne faut jamais taper ses identifiants à sa place.
- Quand la licence sera active : `xtool auth login`, option `0` (clé API App Store Connect, rôle App Manager). Cette voie ne passe pas par le bug 503.

## Ce que l'utilisateur a demandé ensuite (pas encore codé)

1. **Live Activity interactive** : « Série faite », +15 s, Passer, depuis l'écran verrouillé et la montre. Liens `fonte://`, avec des App Intents prêts derrière un drapeau.
2. **Bouton Action, Siri, Raccourcis** : `fonte://seance/demarrer`, `fonte://eau/250`, `fonte://proteines/20`…, plus un écran d'aide dans l'app.
3. **Widgets** écran d'accueil et écran verrouillé : prochaine séance, protéines restantes, eau, régularité. Les données passent par un groupe d'apps (`group.fr.fonte.app`) avec un petit instantané JSON écrit par l'app.
4. **Clavier de saisie dédié** : gros boutons, ±2,5 kg, ±1 rep, Suivant, Valider la série.
5. **Détection de la stagnation** (comme `stalledExercises()` de `src/stats.ts`), avec un conseil : décharge, nouvelle fourchette de reps ou variante.
6. **Photos de progression** : privées, rangées par date, comparaison avant / après.
7. **Calendrier** : vue mois dans l'app, et export vers le vrai Calendrier (EventKit, un calendrier « Fonte » pour les séances faites et prévues).
8. **Corps 3D** des muscles : reprendre `public/js/muscle-map.js` et `public/models/muscles.glb` (CC BY-SA 4.0) du dépôt web dans une WKWebView avec three.js.

Ensuite viendront la sauvegarde et l'import (Strong, Hevy, JSON), puis le branchement au serveur (compte, synchro, coach IA).

## Sous Windows

Windows ne peut pas compiler l'app iOS, sauf avec xtool dans WSL (USB via usbipd), ce qui n'a pas été mis en place. Sous Windows, on peut :

- installer `Fonte.ipa` avec Sideloadly ;
- lire et écrire du code, puis le recompiler une fois revenu sous Linux (ou via WSL) ;
- lancer les tests de FonteKit si Swift pour Windows est installé.

Commandes sous Linux :

```bash
. ~/.local/share/swiftly/env.sh
```

```bash
xtool dev build --ipa -c release
```

```bash
cd Packages/FonteKit && swift test
```
