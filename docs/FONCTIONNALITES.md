# Fonte iOS — ce qu'ont les grosses apps, et ce qu'on fait

Références : **Hevy**, **Strong**, **Fitbod**, **JEFIT**, **Boostcamp** (musculation), **MacroFactor** et **MyFitnessPal** (nutrition), et les apps iOS récentes qui misent sur la Live Activity et l'Apple Watch (Liftin', Working Sets, RepVox…).

Légende de la colonne Fonte web : ✅ existe déjà, ➖ n'existe pas.
Phases iOS : **1** = MVP local (sans serveur), **2** = suivi et intégrations Apple, **3** = branché au serveur (compte, synchro, coach), **4** = plus tard.

## La séance (le cœur, là où tout se joue)

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Séries notées charge × reps, colonne « Précédent » à côté de chaque série | Strong, Hevy | ✅ | **1** |
| Cocher une série = lancer le repos automatiquement | Strong, Hevy | ✅ | **1** |
| Minuteur de repos ±15 s, passer | Strong, Hevy | ✅ | **1** |
| **Live Activity** : repos et prochaine série sur l'écran verrouillé et la Dynamic Island | Liftin', RepVox, Lyfto, Working Sets | ➖ (Web Push) | **1** |
| Notification locale de fin de repos, même app fermée, sans réseau | toutes | ✅ (push serveur) | **1** |
| Charge proposée (double progression) | Fitbod, Strong (moins fin) | ✅ | **1** |
| Types de série : échauffement, normale, dégressive, échec | Hevy, Strong | ✅ échauffement seulement | **1** |
| RPE facultatif | Hevy, Strong | ✅ | **1** |
| Types d'exercice : charge, poids du corps + lest, assisté, durée, cardio | Hevy, Strong | ✅ | **1** |
| Supersets | Hevy, Strong | ✅ | **1** |
| Remplacer / ajouter / retirer / réordonner un exercice en cours de séance | Hevy, Strong | ✅ sauf réordonner | **1** |
| Calculateur de disques et d'échauffement | Strong | ✅ | **1** |
| Chrono de séance, écran qui reste allumé, retours haptiques | Hevy, Strong | ✅ (chrono) | **1** |
| Clavier numérique dédié à la saisie | Hevy (oct. 2026) | ➖ | **1** |
| Notes épinglées à un exercice ou à un programme | Hevy (oct. 2026) | ✅ notes d'exercice | **1** |
| Séance hors ligne | Strong, Hevy | ✅ (service worker) | **1** (natif, 100 % hors ligne) |
| Saisie à la voix | rare (RepVox) | ✅ | **2** (framework Speech) |
| App Apple Watch : cocher une série, repos, fréquence cardiaque | Hevy, Strong, Liftin', IGNIFIT | ➖ | **4** |

## Programmes

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Séances types sur mesure, rotation automatique (« prochaine séance ») | toutes | ✅ | **1** |
| Programmes tout faits (full body, haut/bas, PPL, 5×5…) | Boostcamp, Hevy, JEFIT | ✅ | **1** |
| Bibliothèque d'exercices avec photos et consignes | toutes | ✅ (free-exercise-db) | **1** |
| Exercices personnalisés | toutes | ✅ | **1** |
| Programme généré par l'IA | Fitbod, Hevy Trainer | ✅ (coach) | **3** |
| Dossiers de programmes, périodisation, semaine de décharge | Boostcamp, Hevy | ➖ | **4** |

## Progrès et statistiques

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Historique des séances, détail, modifier / supprimer | toutes | ✅ | **1** |
| Courbe du 1RM estimé par exercice | Strong, Hevy | ✅ | **1** (Swift Charts) |
| Records : 1RM, meilleure série, volume, record par nombre de reps | Strong, Hevy | ✅ 1RM seulement | **1** |
| Écran de fin de séance : durée, volume, records battus, à partager en image | Hevy, Strong | ➖ | **1** |
| Calendrier, régularité (semaines d'affilée) | Hevy, Strong | ✅ | **2** |
| Séries par muscle et par semaine | Hevy, Fitbod | ✅ | **2** |
| Corps 3D des muscles travaillés | Fitbod (2D), Hevy (2D) | ✅ (Three.js) | **2** (RealityKit, USDZ) |
| Exercices qui stagnent | rare | ✅ | **2** |
| Records de l'année | Hevy (prévu) | ➖ | **2** |
| Niveau de force comparé (standards) | Hevy, Strength Level | ➖ | **4** |

## Corps et santé

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Poids, mensurations, % de gras | toutes | ✅ | **2** |
| Photos de progression privées, avant / après | Hevy, MacroFactor | ✅ | **2** |
| **Apple Santé** : séances, poids, calories dépensées | Strong, Hevy, Fitbod | ➖ | **2** |
| Strava | Hevy | ➖ | **4** |

## iPhone (ce que le web ne peut pas faire)

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Widgets écran d'accueil / verrouillé (prochaine séance, régularité) | Hevy, Lyfto | ➖ | **2** |
| Raccourcis / Siri : « Lance ma séance » | quelques-unes | ➖ | **2** (App Intents) |
| Synchro iCloud entre ses appareils | Strong | ➖ | **4** (on passe par le serveur) |

## Nutrition

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Besoins calculés, journal du jour, eau | MacroFactor, MFP | ✅ | **2** |
| Base d'aliments (Ciqual) | MFP | ✅ | **2** |
| **Scan du code-barres** | MFP, MacroFactor | ➖ | **2** (caméra + Open Food Facts) |
| Repas estimé par l'IA (texte, photo) | MFP, MacroFactor | ✅ texte | **3** |
| Besoins qui s'ajustent sur la vraie évolution du poids | MacroFactor | ➖ | **4** |

## Compte, coach, social

| Fonctionnalité | Qui l'a | Fonte web | iOS |
| --- | --- | --- | --- |
| Compte, synchro avec le site | toutes | ✅ | **3** |
| Coach IA (chat, bilans de séance et de semaine) | Fitbod, Hevy Trainer | ✅ | **3** |
| Export CSV, import Strong / Hevy | Strong, Hevy | ✅ | **3** |
| Suppression du compte depuis l'app (obligatoire pour l'App Store) | — | ✅ | **3** |
| Fil d'actualité, abonnés, partage | Hevy | ✅ profil public | **4** |

## Ce qui rend Fonte différent

- **Les chiffres sont calculés par le code, l'IA conseille.** Les autres apps d'IA (Fitbod) décident des charges à ta place, sans dire pourquoi. Fonte explique : « Toutes tes séries à 80 kg ont atteint 8 reps : passe à 82,5 kg ».
- **Un coach qui connaît tout l'historique**, plus la nutrition dans la même app. Chez les autres, c'est souvent deux abonnements séparés.
- **En français, et pensé pour la salle**, avec une saisie à une main.

## Choix techniques de l'app

- **SwiftUI, iOS 18 minimum.** Liquid Glass s'applique tout seul quand le binaire déclare le SDK iOS 26 ou plus. Le build xtool sous Linux déclare 18.0 : `Support/set-sdk-version.py` corrige l'IPA. Les API de verre (`Views/Style.swift`) ne compilent qu'avec le SDK 26 ou plus, d'où le test `canImport(FoundationModels)`.
- **Local d'abord (SwiftData)** : l'app marche complètement sans serveur, comme Strong. La synchro avec le serveur Fonte arrive en phase 3, sans réécrire les écrans.
- **Les calculs dans `FonteKit`**, un paquet Swift sans interface : 1RM, progression, disques, programmes. Ce sont les mêmes règles que `src/gym.ts`, `src/session.ts` et `src/programs.ts`, testées à part.
- **Live Activity** dans une extension de widgets, `FonteWidgets`.
