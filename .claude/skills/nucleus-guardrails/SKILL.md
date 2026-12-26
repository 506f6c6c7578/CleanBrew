---
name: nucleus-guardrails
description: Garde-fous de securite, architecture Swift 6, Design System Pollux Violet et regles metier critiques pour Nucleus v2.0 (desinstalleur macOS, Dev Cleaner, Homebrew, audit TCC/codesign/xattr). Utiliser avant toute modification d'un module de suppression, d'analyse disque, de processus externe ou d'interface SwiftUI.
---

# Garde-fous metier et securite — Nucleus v2.0

## 1. Suppression et manipulation du systeme de fichiers
- **Confirmation obligatoire** : aucune suppression, purge ou modification disque sans validation explicite de l'utilisateur.
- **Mode simulation (dry-run)** : chaque action destructive doit supporter une simulation sans aucun effet de bord sur le disque.
- **Corbeille par defaut** : utilise `FileManager.trashItem` pour les fichiers utilisateur. Affiche un avertissement explicite lorsque la suppression est definitive (paquets/cache Homebrew, artefacts Docker, allegement binaire `lipo`).
- **Double verification des chemins** : verifie l'existence, le type et l'absence de verrouillage d'un chemin une premiere fois a l'analyse, puis une seconde fois juste avant l'action.
- **Normalisation** : resous toujours les liens symboliques (`resolvingSymlinksInPath()`) et verifie que la cible reste strictement dans les repertoires autorises.
- **Fichiers partages et orphelins** : verrouille ou masque tout fichier utilise par une autre application. Ne coche jamais un fichier orphelin par defaut.
- **Protection SIP** : ne tente jamais de modifier ou supprimer un element protege par System Integrity Protection.

## 2. Regles specifiques aux modules v2.0
- **Dev Cleaner** : limite strictement le scan aux dossiers de build et caches regenerables (`DerivedData`, caches `npm`/`pip`/`cargo`, images/volumes Docker inutilises, simulateurs iOS). Interdiction absolue de toucher aux depots `.git`, fichiers sources ou bases de donnees locales.
- **Allegement binaire (`lipo` / `x86_64` / langues)** : affiche systematiquement un avertissement critique indiquant que la modification d'un bundle invalide sa signature `codesign`, casse les mises a jour differentielles et peut bloquer le lancement sous Gatekeeper ou Rosetta 2.
- **Audit TCC, signatures et quarantaine** : reste en lecture seule sur les etats TCC, `codesign -dv --verbose=4` et `xattr`. Ne retire jamais `com.apple.quarantine` sans demande explicite et confirmee de l'utilisateur.

## 3. Execution de processus externes
- Passe toujours les arguments a `Process` sous forme de tableau `[String]`.
- Interdiction totale d'interpoler une entree utilisateur ou un chemin dans une commande shell (`/bin/sh -c`, `zsh -c`).
- Utilise des chemins absolus ou resolus proprement pour `brew`, `codesign`, `xattr`, `lipo`, `docker`, `xcrun` et `lsregister`.

## 4. Concurrence Swift 6 et Performance
- Aucune operation disque, appel `Process` ou lecture de metadonnees sur `@MainActor`.
- Utilise des acteurs dedies et `withTaskGroup` avec concurrence bornee pour les scans massifs.
- Regroupe les `URLResourceKey` lors des enumerations de fichiers au lieu d'interroger `FileManager` fichier par fichier.
- Zero contournement (`nonisolated(unsafe)`, `@unchecked Sendable` sans verrou prouve, `!`, `try!`).

## 5. UI / UX et conventions de code
- Utilise exclusivement `DesignSystem.swift` et `Assets.xcassets` (palette Pollux Violet adaptative Light/Dark, couleurs semantiques vert `#10B981`, ambre `#F59E0B`, rouge `#EF4444`, police `SF Mono` pour les chemins).
- Utilise uniquement l'apostrophe ASCII simple `'` (jamais `’`) et n'ajoute aucun commentaire dans le code.
