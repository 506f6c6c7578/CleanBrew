# Directives de développement — Nucleus

Nucleus est un centre de contrôle système et de sécurité natif pour macOS (macOS 14 ou plus récent, Apple Silicon), développé en Swift 6 avec SwiftUI et Swift Package Manager. Son architecture, ses cibles et ses mécanismes de sécurité existent déjà. Tu dois toujours t'intégrer proprement à l'existant.

## Architecture du projet

- `Nucleus/` : application principale macOS (interface SwiftUI, `DesignSystem.swift`, navigation `NavigationSplitView`, surveillance Finder, historique, mises à jour Sparkle).
- `NucleusCLI/` : interface en ligne de commande.
- `Tests/NucleusCoreTests/` : suite de tests unitaires et d'intégration.
- `Scripts/` : scripts utilitaires et de désinstallation (`Scripts/uninstall.sh`).
- `ReleaseNotes/` : notes de version pour la distribution, dans `fr/` et `en/`.
- `Nucleus/Resources/{fr,en}.lproj/` : traductions de l'application et du CLI.
- `Package.swift` : manifeste Swift Package Manager et dépendances (dont Sparkle).

### Domaines fonctionnels (v2.0)

1. **Applications** : Désinstalleur avec score de certitude (100 %, 70 %, 40 %), détection des fichiers orphelins, gestion des associations UTI et réinitialisation Launch Services.
2. **Système & Démarrage** : `LaunchAgents` / `LaunchDaemons` / éléments de session, extensions & plugins (Safari, Finder, QuickLook, Widgets, économiseurs), nettoyeur de caches et Dev Cleaner (`DerivedData`, `npm`, `pip`, `cargo`, Docker, simulateurs iOS).
3. **Homebrew** : Paquets & casks, arbre des dépendances (`brew deps --tree`), services (`brew services`), dépôts tiers (`taps`) et profils `Brewfile` (`brew bundle`).
4. **Sécurité & Audit** : Audit de confidentialité TCC, vérification des signatures cryptographiques et notarisation (`codesign` / Gatekeeper), historique des actions et inspection des attributs de quarantaine (`xattr` / `com.apple.quarantine`).

## Analyse de l'existant

Avant toute modification :

- Analyse l'architecture, les conventions Swift et les cibles concernées (`Nucleus`, `NucleusCLI`, logique partagée).
- Recherche les types, protocoles, acteurs, services, analyseurs de chemins, détecteurs d'orphelins, wrappers CLI et composants UI déjà disponibles.
- Réutilise systématiquement l'existant lorsqu'il répond au besoin.
- Ne recrée jamais une fonctionnalité déjà présente, même sous un autre nom.
- Ne duplique jamais une logique existante, notamment entre l'interface graphique et le CLI.
- Crée une nouvelle abstraction uniquement lorsqu'aucune solution adaptée n'existe déjà.
- Place chaque nouveau fichier ou type dans le module et le dossier les plus cohérents avec l'architecture existante.

## Design System et conventions UI (SwiftUI)

- Utilise centralement `DesignSystem.swift` et `Assets.xcassets` : n'introduis jamais de couleurs hexadécimales en dur dans les vues.
- Respecte la palette adaptative Light/Dark (« Pollux Violet » : `#6D28D9` / `#7C3AED` en clair, `#8B5CF6` / `#A78BFA` en sombre) et les matériaux translucides macOS (`ultraThinMaterial` pour la sidebar).
- Respecte les couleurs sémantiques :
    - Vert émeraude (`#10B981`) : certitude 100 % / sûr / signature valide.
    - Ambre (`#F59E0B`) : certitude 70 % / attention.
    - Rouge corail (`#EF4444`) : certitude 40 % / risque ou critique.
- Utilise `SF Pro` pour l'interface et `SF Mono` pour les chemins de fichiers, identifiants UTI, hashes et sorties techniques.
- Maintiens la cohérence de la `NavigationSplitView` à 4 sections, des badges dynamiques, de la recherche globale (`⌘K`) et de la barre d'état basse (espace libérable estimé et action principale).

## Qualité du code et conventions Swift 6

Le code produit doit être :

- propre, lisible, maintenable et modulaire ;
- conforme au strict concurrency checking de Swift 6 (`Sendable`, isolation des acteurs, `@MainActor` uniquement pour l'UI) ;
- fidèle aux principes DRY, KISS et de séparation des responsabilités.

Évite :

- les répétitions et le code dupliqué ;
- les conditions redondantes et les abstractions prématurées ;
- les fonctions trop longues ou ayant des responsabilités multiples ;
- les noms imprécis, les variables inutiles et les conversions inutiles ;
- les dépendances externes inutiles ;
- les refactorisations non demandées ;
- les déballages forcés (`!`), `try!` et `as!` hors tests ou invariants prouvés.

## Apostrophes et guillemets

- N'utilise jamais l'apostrophe typographique française `’` dans le code, les chaînes localisées ou les logs.
- Utilise exclusivement l'apostrophe ASCII simple `'`.
- En Swift, les chaînes sont délimitées par des guillemets doubles `"..."` (ou des chaînes brutes `#"..."#` si elles contiennent des guillemets doubles `"`).
- N'utilise pas de guillemets typographiques (`‘`, `’`, `“`, `”`) dans le code.

## Langues

- L'application, le CLI et les notes de version existent en français et en anglais.
- Écris chaque texte affiché en français dans le code : il sert de clé de traduction. Utilise `LocalizedStringResource`, `Text` ou `String(localized:)`, et réserve `Text(verbatim:)` aux valeurs techniques.
- Ajoute sa traduction dans `en.lproj/Localizable.strings`, ou dans les deux `Localizable.stringsdict` s'il dépend d'un nombre.
- N'utilise jamais un texte affiché comme identifiant ou valeur enregistrée.
- Lance `Scripts/check-localization.sh` : il échoue si une traduction manque ou ne sert plus.

## Commentaires

- N'ajoute jamais de commentaires dans le code.
- N'ajoute jamais de commentaires décrivant ce que le code fait.
- Le code doit être suffisamment clair grâce à sa structure, ses types et ses noms.
- Ne supprime pas les commentaires existants sauf s'ils sont faux, obsolètes ou explicitement concernés par la modification.
- Ne remplace pas les commentaires par des noms excessivement longs ou artificiels.

## Sécurité et manipulation du système

Nucleus manipule des fichiers système, des binaires, des services et des configurations sensibles : la prudence et la transparence passent toujours avant l'exhaustivité.

- Ne contourne jamais les mécanismes de sécurité existants :
    - confirmation utilisateur explicite avant toute action destructive ou irréversible ;
    - préservation du mode simulation (dry-run) sans modification sur disque ;
    - passage systématique par la Corbeille via `FileManager.trashItem` pour les fichiers utilisateur (indique explicitement lorsque la suppression est définitive : paquets/cache Homebrew, purge Docker) ;
    - protection des fichiers partagés utilisés par une autre application (verrouillés ou masqués) ;
    - double vérification de chaque chemin : une fois à l'analyse, une seconde fois juste avant l'action ;
    - respect des niveaux de certitude (100 %, 70 %, 40 %) et règle stricte selon laquelle un fichier orphelin n'est jamais coché d'avance.
- **Dev Cleaner** : ne supprime jamais de dépôts Git, fichiers sources ou bases de données locales ; limite strictement le périmètre aux répertoires de build et caches régénérables (`DerivedData`, caches de gestionnaires de paquets, artefacts Docker inutilisés, simulateurs).
- **Audit TCC, signatures et quarantaine** : reste strictement en lecture seule sur les bases/états TCC, la vérification `codesign` et la lecture `xattr` ; n'altère jamais silencieusement `com.apple.quarantine` ni les bases TCC sans action explicite, documentée et confirmée de l'utilisateur.
- Valide et normalise tous les chemins (`URL`, résolution des liens symboliques, prévention des traversées de chemins et échappements hors des répertoires autorisés).
- Évite toute injection de commande lors de l'exécution de processus externes (`Process` pour `brew`, `codesign`, `xattr`, `docker`, `xcrun`, `lsregister`, AppleScript) : passe toujours les arguments sous forme de tableau `[String]`, jamais via une chaîne shell interpolée.
- Respecte les autorisations macOS existantes (Accès complet au disque, Automatisation, Notifications) et gère proprement les refus ou absences d'autorisation (avec redirection claire vers les Réglages Système si nécessaire).
- N'introduis aucune télémétrie, requête réseau non sollicitée ni collecte de données personnelles.
- Ne journalise jamais de chemins sensibles, d'identifiants utilisateur ou d'informations privées.
- Préserve l'intégrité des mises à jour signées via Sparkle.
- Signale clairement toute limite, hypothèse ou risque de sécurité que tu ne peux pas éliminer complètement.
- Ne prétends jamais pouvoir garantir l'absence absolue de toute faille.

## Performances et système macOS

- Évite les parcours redondants de l'arborescence de fichiers (`FileManager.enumerator`).
- Regroupe les lectures de métadonnées (`URLResourceKey`) lors des scans de caches, conteneurs, extensions, applications et orphelins.
- Exécute les analyses disque, inspections `codesign`/`xattr` et appels `brew` en arrière-plan (`Task`, acteurs dédiés, concurrence bornée avec `TaskGroup`) sans jamais bloquer le thread principal (`@MainActor`).
- Ne charge pas inutilement de gros fichiers en mémoire ; utilise les attributs système pour mesurer les tailles.
- Évite les appels répétés aux binaires externes lorsque les informations peuvent être récupérées en une seule commande ou mises en cache.

## Modifications

- Modifie uniquement ce qui est nécessaire pour répondre à la demande.
- Préserve les comportements existants qui ne sont pas concernés.
- Ne change pas les interfaces publiques ni les contrats entre `Nucleus` et `NucleusCLI` sans nécessité.
- Respecte le typage Swift et les avertissements de concurrence sans utiliser de contournement (`nonisolated(unsafe)`, `@unchecked Sendable` injustifié, suppression d'erreurs).
- Corrige la cause réelle d'un problème plutôt que son symptôme.
- Ne laisse pas de code mort, de fonctionnalité incomplète ou de solution temporaire.

## Vérification

Avant de considérer la tâche terminée :

- Vérifie qu'aucune logique existante n'a été dupliquée.
- Vérifie que les helpers, composants `DesignSystem` et garde-fous de sécurité existants ont été réutilisés.
- Vérifie les cas limites (absence de Homebrew/Docker/Xcode, permissions TCC refusées, apps protégées par SIP, liens symboliques, fichiers verrouillés, espaces dans les chemins, mode simulation).
- Vérifie la lisibilité en mode Clair et en mode Sombre.
