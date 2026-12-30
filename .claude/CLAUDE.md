# Directives de développement — Nucleus

Nucleus est un centre de contrôle système et de sécurité natif pour macOS (macOS 14 ou plus récent, Apple Silicon), développé en Swift 6 avec SwiftUI et Swift Package Manager. Son architecture, ses cibles et ses mécanismes de sécurité existent déjà. Tu dois toujours t'intégrer proprement à l'existant.

## Architecture du projet

- `Nucleus/Core/` : détection, sécurité, suppression, mesures et Homebrew, sans aucune interface. Partagé par l'application et le CLI.
- `Nucleus/App/` : état de l'application (`AppState`), modèles des pages (`PageModels`), rubriques (`AppSection`), services du Finder (`ServiceProvider`), réglages (`Settings/`), notifications (`Notifications/`), mises à jour Sparkle et notes de version (`Updates/`).
- `Nucleus/UI/` : vues SwiftUI, navigation (`Navigation/`), composants communs (`Components/`) et `DesignSystem/`.
- `Nucleus/Resources/{fr,en}.lproj/` : traductions de l'application et du CLI.
- `NucleusCLI/` : commande `nucleus` (`Commands/` et `Support/`).
- `NucleusFinder/` : bouton dans la barre du Finder, une extension isolée qui appelle seulement les services du Finder de Nucleus.
- `Tests/NucleusCoreTests/` : tests unitaires et d'intégration de `Nucleus/Core`.
- `Tests/NucleusTests/` : tests de l'application (navigation, modèles, réglages, mises à jour et accessibilité), sans jamais toucher aux réglages ni aux fichiers réels.
- `Tests/TestSupport/` : faux services et dossiers temporaires partagés par les deux cibles de tests.
- `ReleaseNotes/{fr,en}/` : notes de version. Le nom du fichier le plus récent donne la version de l'application.
- `docs/images/{fr,en}/` : images des README, en clair et en sombre.
- `docs/` : architecture et liste des opérations (`ARCHITECTURE.md`), règles d'interface (`UX_GUIDELINES.md`), menaces (`THREAT_MODEL.md`) et décisions (`DECISIONS/`).
- `ROADMAP.md` : seule source sur l'avancement. `SECURITY.md` : signalement des failles et garanties.
- `Scripts/` : construction, vérification des traductions, publication et désinstallation. `fetch-7zip.sh` télécharge 7-Zip et vérifie son empreinte.
- `Package.swift` : manifeste Swift Package Manager et dépendances (Sparkle uniquement). 7-Zip n'est pas une dépendance du paquet : son programme `7zz` est copié dans l'application.

`Core`, `UI` et `Tests/NucleusCoreTests` partagent les mêmes sous-dossiers, un par domaine. Range chaque nouveau fichier dans le sien :

| Sous-dossier | Domaine |
| --- | --- |
| `Applications` | Applications installées, fichiers résiduels, orphelins, compatibilité Intel et associations |
| `Cleaning` | Caches, projets, gros fichiers, versions de Node et Python, modèles d'IA, Docker et Podman, simulateurs, instantanés, exclusions Time Machine, sauvegardes d'iPhone, Corbeille et historique |
| `System` | Bilan, diagnostic à partager, charge du Mac, éléments de démarrage, processus, plantages, batterie, extensions, polices, Spotlight, nettoyage du clavier et `ConfigurationService` |
| `Network` | Ports, connexions et diagnostic DNS |
| `Files` | Carte, répartition et historique du disque, doublons, archives et métadonnées |
| `Developer` | Dépôts Git, conteneurs, fichier hosts, environnement, clés SSH et certificats |
| `Homebrew` | Paquets, services, dépôts et profils |
| `Security` | `SafetyGuard`, protections de macOS, autorisations, signatures, fiche de confiance et quarantaine |

`Core/Support` et `UI/Components` ne contiennent que ce que plusieurs domaines utilisent.

### Domaines fonctionnels

La barre latérale commence par le **Bilan** (`ReviewService`), qui rassemble les constats des autres rubriques sans jamais donner de note. Les groupes, repliables, suivent `AppSectionGroup`, dans cet ordre :

1. **Applications** : désinstalleur avec score de certitude (100 %, 70 %, 40 %), fichiers orphelins, compatibilité (logiciels Intel et Rosetta), associations UTI et réinitialisation de Launch Services.
2. **Stockage** : espace disque (résumé, caches, Dev Cleaner, Docker et Podman, projets, gros fichiers, Node et Python, modèles d'IA, simulateurs), carte du disque, doublons, archives (ouvrir, vérifier, extraire, créer) et sauvegardes (instantanés, dossiers exclus, iPhone et iPad).
3. **Système et démarrage** : `LaunchAgents`, `LaunchDaemons` et éléments de session, processus actifs, plantages, réseau (ports, connexions, DNS), batterie et veille, extensions et polices, Spotlight, nettoyage du clavier.
4. **Homebrew** : paquets et casks, dépendances, services et dépôts tiers, profils `Brewfile`.
5. **Développement** : dépôts Git, conteneurs Docker et Podman (état et derniers messages), environnement du terminal (`PATH` et variables), fichier hosts, clés SSH et certificats.
6. **Sécurité et audit** : protection du Mac, autorisations TCC, signatures, métadonnées des fichiers à partager, historique (suppressions et modifications système), journal des opérations et quarantaine.

Une nouvelle rubrique s'ajoute dans `AppSection` (titre, symbole, résumé, groupe) : la barre latérale, l'aide, la recherche globale et le réglage Rubriques la reprennent. Garde l'onglet affiché dans `AppState` et ajoute-le à `AppPage`, pour que les flèches de navigation le retrouvent. Ajoute aussi ses onglets à `GlobalSearchView`, et une commande au CLI si elle a un sens dans un terminal. Déclare son modèle dans `PageModels`, qui le place dans l'environnement de l'application et des tests.

Un point ignoré l'est partout : `settings.ignoredFindings` (`ReviewMemory`) est la seule source pour le Bilan, la Protection du Mac, la barre des menus et le CLI. Utilise `IgnoreButton`, `IgnoredCount` et `IgnoredFindings`. Un point ignoré revient s'il s'aggrave ou concerne un nouvel élément, reste listé et ne s'affiche jamais comme sûr. Les pages d'inventaire continuent de tout montrer.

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

- Utilise centralement `UI/DesignSystem/` et `Assets.xcassets` : n'introduis jamais de couleurs hexadécimales en dur dans les vues.
- Respecte la palette adaptative Light/Dark (« Pollux Violet » : `#6D28D9` / `#7C3AED` en clair, `#8B5CF6` / `#A78BFA` en sombre) et les matériaux translucides macOS (`ultraThinMaterial` pour la sidebar).
- Respecte les couleurs sémantiques :
    - Vert émeraude (`#10B981`) : certitude 100 % / sûr / signature valide.
    - Ambre (`#F59E0B`) : certitude 70 % / attention.
    - Rouge corail (`#EF4444`) : certitude 40 % / risque ou critique.
- Utilise `SF Pro` pour l'interface et `SF Mono` pour les chemins de fichiers, identifiants UTI, hashes et sorties techniques.
- Respecte le thème choisi dans les réglages (`AppTheme` : clair, sombre ou celui de macOS, par défaut) et vérifie chaque écran dans les deux apparences.
- Le fond de la fenêtre principale devient flou derrière chaque feuille, alerte ou confirmation : `blursBehindModals()` s'en charge pour toute la fenêtre depuis `MainView`, barre de titre comprise, sans rien ajouter dans les vues.
- Compose les listes et les résumés avec les composants communs : `ItemRow` et `RowIcon` (`UI/Components/Rows.swift`), `FilterTiles`, `StatTile`, `CardSection` et `CardRow` (`UI/Components/Tiles.swift`), `SegmentBar` pour les parts d'un tout, `HistoryChart` pour une évolution, `CleanupRow` pour un élément à cocher, `CleanupFilterBar` pour filtrer une liste à cocher (`CleanupItem.category` et `searchTerms`), `FinderButton` pour montrer un fichier et `URL.abbreviatedPath` pour afficher un chemin.
- Une analyse en lecture seule utilise `ScanModel`, gardé dans `PageModels` : il garde le résultat, la progression et l'erreur d'une page à l'autre.
- Le résultat d'une suppression s'affiche dans un toast (`UI/Components/Toasts.swift`) : `AppState.clean` l'ajoute déjà, `AppState.showToast(for:)` sert aux autres cas. Réserve les alertes aux erreurs et aux décisions.
- Un bouton répété dans une liste nomme sa ligne pour VoiceOver avec `accessibilityLabel(_:of:)`. Un bouton sans texte a toujours un nom.
- Une mesure qui se répète utilise `taskWhileVisible`, pour s'arrêter quand sa fenêtre est cachée.
- La fenêtre des nouveautés s'ouvre une seule fois au premier lancement d'une nouvelle version (`UpdateController.recordLaunch`), même réduit, sans prendre le focus, et jamais à la première installation.
- Maintiens la cohérence de la `NavigationSplitView`, du Bilan et de ses 6 groupes repliables, des rubriques masquables, des badges dynamiques, de la recherche globale (`⌘K`) et de la barre d'état basse (espace libérable estimé et action principale).

### Progression des tâches longues

- Toute tâche qui peut durer plus de quelques secondes montre sa progression. N'affiche pas un simple indicateur d'attente quand une mesure est possible.
- Utilise `WorkProgress` : le service le reçoit en paramètre facultatif (`progress: WorkProgress? = nil`), `concurrentCompactMap(progress:)` le fait avancer, `Activity(title:progress:)` ou `WorkProgressView` l'affiche, et `Terminal.tracking` le montre dans le CLI.
- Un pourcentage doit être honnête : sans total fiable, laisse la barre indéterminée et affiche seulement le nombre d'éléments traités.
- Une analyse longue doit s'arrêter dès que sa tâche est annulée (`Task.isCancelled`).

- Changer de page n'arrête jamais une tâche : garde son modèle dans l'environnement (`PageModels`), pas dans la vue, et déclare-la avec un `BackgroundWork` (`CleanupModel(page:)` s'en charge). La barre latérale montre alors celles qui continuent sur une autre page.
- Termine un `BackgroundWork` avec `AppState.end(_:with:)` : le toast donné ne s'affiche que si le résultat n'est pas déjà à l'écran, et un clic dessus ouvre la page. N'en donne pas pour une tâche interrompue ou une erreur déjà montrée dans une alerte.
- Un bouton de la barre des menus qui ouvre Nucleus passe par `close(then:)` dans `MenuBarContent`, pour fermer sa fenêtre avec `dismiss`.
- Les toasts et les tâches en cours s'empilent avec `CardStack` : une seule carte lisible, les suivantes attendent dessous, un clic déplie la pile, et le minuteur d'un toast démarre quand il passe devant.

### Journal des opérations

- Toute action qui modifie quelque chose, simulation comprise, est enregistrée dans `ActivityLog` : `AppState.track` ou `AppState.performOrSimulate` dans l'application, `Context.record` dans le CLI. Une erreur hors opération passe par `AppState.report`.
- Le service reçoit l'opération en paramètre facultatif (`log: LogOperation? = nil`) et écrit chaque ligne dès qu'elle est connue. N'enregistre pas les simples analyses.
- `ActivityLog` informe, `OperationJournal` et `ConfigurationService` restaurent : ne les mélange pas.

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
- Les noms des services du Finder, déclarés en anglais dans `Info.plist`, sont traduits dans les deux `ServicesMenu.strings`.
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
    - respect des niveaux de certitude (100 %, 70 %, 40 %) et règle stricte selon laquelle un fichier orphelin, un doublon, un gros fichier, une police ou un modèle d'IA n'est jamais coché d'avance.
- **Dev Cleaner** : ne supprime jamais de dépôts Git, fichiers sources ou bases de données locales ; limite strictement le périmètre aux répertoires de build et caches régénérables (`DerivedData`, caches de gestionnaires de paquets, artefacts Docker et Podman inutilisés, simulateurs). Les volumes Docker et Podman sont affichés, jamais supprimés.
- **Modèles d'IA** : seuls les modèles entiers de Hugging Face et LM Studio peuvent aller dans la Corbeille (`AIModelLibrary.holdsModel`). Ceux d'Ollama partagent leurs fichiers : ils restent verrouillés, avec la commande `ollama rm` à copier.
- **Archives** : tout passe par `ArchiveService`. `ArchiveTool` lance `7zz` ou `bsdtar` avec `sandbox-exec`, sans réseau, sans autre processus et sans écrire hors de `ArchiveWorkspace` : ne lance jamais ces outils autrement. Une extraction ne remplace rien, retire les liens qui mènent à l'extérieur et copie la quarantaine sur chaque fichier. Une archive créée est relue avant d'être gardée. Le mot de passe passe par `Command.input`, jamais par les arguments ni le journal. Nucleus ne se déclare jamais application par défaut.
- **Conteneurs** : `ContainerInventory` lit seulement (`ps` et `logs`), avec l'identifiant hexadécimal du conteneur, une sortie limitée et des messages passés par `LogRedactor`. Nucleus ne démarre, n'arrête et ne supprime jamais un conteneur.
- **Diagnostic DNS** : `DNSDiagnostic` n'envoie un domaine validé qu'à la demande, et seulement aux serveurs déjà réglés sur le Mac.
- **Services du Finder et tâches planifiées** : un service (`ServiceProvider`, `FinderService`) ouvre une page, l'extension `NucleusFinder` appelle seulement ces services, une tâche (`PeriodicTask`) lit et prévient. Aucun des trois ne supprime ni ne modifie rien, avec une seule exception : la recherche des mises à jour Homebrew, ci-dessous.
- **Recherche planifiée de Homebrew** : désactivée par défaut (`packageSchedule`), `AppState.checkPackagesOnSchedule` lance seulement `brew update`, qui met à jour Homebrew et sa liste de versions. Elle n'installe et ne met jamais à jour un paquet, s'arrête en mode simulation et passe par la console et le journal. `HomebrewService.lastUpdate` donne la date de la liste : au-delà d'une semaine ou sans date, l'absence de mise à jour ne s'affiche jamais comme sûre.
- **Espace libéré** : `SpaceRecovery` présente une estimation et une mesure de l'espace libre, jamais comme une garantie.
- **Sauvegardes d'iPhone et d'iPad** : elles sont affichées, jamais supprimées.
- **Exclusions Time Machine** : seuls les dossiers recréables déjà reconnus par Nucleus peuvent être exclus, après `SafetyGuard.validate`, et l'exclusion doit rester réversible.
- **Dépôts Git** : lis-les avec les options de `RepositoryInventory`, qui empêchent un dépôt de lancer ses propres commandes ou de contacter un serveur. N'écris jamais dans un dépôt.
- **Protections de macOS et rapports de plantage** : lecture seule. Une information absente s'affiche comme inconnue, jamais comme sûre.
- **Doublons** : garde toujours un exemplaire verrouillé et vérifie qu'il est intact juste avant de supprimer les copies.
- **Fichiers système** : seuls `/etc/hosts`, les agents de l'utilisateur (`~/Library/LaunchAgents`) et une ligne du `PATH` dans ses fichiers de shell peuvent être modifiés, et uniquement par `ConfigurationService`, qui garde une copie, refuse d'écrire si le fichier a changé entre-temps et permet l'annulation.
- **PATH** : passe par `PathRepairService`, qui ne supprime qu'une ligne simple ajoutant un seul dossier introuvable ou en double (`ShellProfile`), relance le shell et remet le fichier si le reste du `PATH` a changé.
- **Diagnostic à partager** : `DiagnosticReport` ne contient que des états et des titres, jamais un nom d'application, de fichier, de disque ou de certificat. Son contenu s'affiche en entier avant l'export.
- **Fiche de confiance** : `ApplicationTrust` décrit l'éditeur, l'origine et les accès. Elle ne dit jamais qu'une application est sûre ou malveillante.
- **Historique de l'espace disque** : désactivé par défaut, local, 365 jours au plus et effacé quand il est désactivé. Un relevé quotidien utilise `DailyHistory`.
- **Mode simulation** : une action qui modifie le Mac est simulée, ou son bouton est désactivé (`settings.isDryRun`).
- **Processus** : un arrêt passe par `ProcessStopService`, après confirmation. Ceux de macOS et des autres utilisateurs restent protégés.
- **Nettoyage du clavier** : seul `InputBlocker` bloque les entrées, jamais sans limite de temps. Il s'arrête avec ⌘ et esc (`UnlockGesture`), au verrouillage de la session et quand une application réserve le clavier. N'enregistre et ne journalise jamais les touches reçues.
- **Métadonnées** : travaille sur une copie, jamais sur l'original. Refuse les programmes, archives et installateurs, pour que cet outil ne serve pas à contourner la quarantaine. Un PDF passe par `PDFSanitizer` : seuls les objets utilisés par le document sont recopiés, à l'octet près, puis la copie est relue. Un PDF signé, chiffré ou inattendu est refusé, jamais réparé. Un contenu non examiné (`isContentExamined`) ne s'affiche jamais comme propre.
- **Clés et variables** : n'affiche et ne copie jamais le contenu d'une clé privée, et masque les variables qui ressemblent à un secret.
- **Audit TCC, signatures et quarantaine** : reste strictement en lecture seule sur les bases/états TCC, la vérification `codesign` et la lecture `xattr` ; n'altère jamais silencieusement `com.apple.quarantine` ni les bases TCC sans action explicite, documentée et confirmée de l'utilisateur.
- Valide et normalise tous les chemins (`URL`, résolution des liens symboliques, prévention des traversées de chemins et échappements hors des répertoires autorisés).
- Dans le CLI, une commande qui analyse écrit son résultat avec `Output`, en texte et en JSON (`JSONField`). Les clés et les valeurs du JSON sont stables et ne dépendent pas de la langue, sauf les textes destinés à être lus.
- Évite toute injection de commande lors de l'exécution de processus externes (`Process` pour `brew`, `codesign`, `xattr`, `docker`, `xcrun`, `lsregister`, AppleScript) : passe toujours les arguments sous forme de tableau `[String]`, jamais via une chaîne shell interpolée.
- Donne un `timeout` à chaque `Command` en lecture seule : un outil qui ne répond pas donne une erreur ou un état inconnu, jamais un état sûr. Une commande qui modifie quelque chose n'en a pas.
- Ne range jamais un fichier exécutable dans un dossier `.lproj` : macOS 27 refuse de le lancer (`Operation not permitted`). La demande de mot de passe de Homebrew est dans `Resources/askpass-{fr,en}.sh`, et `build-app.sh` vérifie cette règle.
- Lance un shell interactif uniquement avec `SessionRunner` : avec `ProcessRunner`, macOS le suspend quand Nucleus tourne dans un terminal.
- Respecte les autorisations macOS existantes (Accès complet au disque, Automatisation, Notifications) et gère proprement les refus ou absences d'autorisation (avec redirection claire vers les Réglages Système si nécessaire).
- N'introduis aucune télémétrie, requête réseau non sollicitée ni collecte de données personnelles.
- Le journal reste local (dossier `0700`, fichiers `0600`, 90 jours) et peut contenir des chemins complets, jamais de secret : `LogLine` les masque avant l'écriture. Tout ce qui en sort (export, copie, `nucleus log`) passe par `LogReport`, qui remplace le dossier personnel par `~`.
- Ne journalise jamais de chemins, d'identifiants utilisateur ou d'informations privées ailleurs, notamment dans le journal unifié de macOS.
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

## Documentation et notes de version

Une modification visible n'est terminée que lorsque sa documentation est à jour, en français et en anglais.

- **Notes de version** : toujours détaillées, propres et exactes, avec le même contenu dans `ReleaseNotes/fr/` et `ReleaseNotes/en/`.
    - Commence par une phrase qui résume la version, puis groupe les changements par thème avec des titres `##`. Les corrections viennent en dernier.
    - Écris un élément par changement, avec son nom en gras quand il en a un : ce qu'il fait pour l'utilisateur, où le trouver, ses limites et ce qui est protégé.
    - Utilise les noms affichés dans l'application et des mots simples, sans détail d'implémentation.
    - Ne mentionne pas la correction d'un défaut qui n'a jamais été publié.
    - Vérifie chaque affirmation dans le code. Seuls les titres, les éléments `-`, les paragraphes et la mise en forme en ligne sont affichés.
- **README et `CONTRIBUTING.md`** : mets à jour les tableaux de fonctionnalités, la partie Sécurité et l'organisation des dossiers.
- **`ROADMAP.md` et `docs/`** : coche une étape seulement quand elle est entièrement faite, et complète la liste des opérations quand une action est ajoutée.
- **Images** : refais celles des écrans modifiés, dans les deux langues, en clair et en sombre, uniquement avec des applications et des fichiers fictifs.
- **Ce fichier et les skills du projet** : mets-les à jour quand l'architecture, un domaine ou une règle change.
- **Site web** (dépôt `Nucleus-Website`) : signale ce qui doit y être mis à jour.

## Vérification

Avant de considérer la tâche terminée :

- Vérifie qu'aucune logique existante n'a été dupliquée.
- Vérifie que les helpers, composants `DesignSystem` et garde-fous de sécurité existants ont été réutilisés.
- Vérifie les cas limites (absence de Homebrew/Docker/Xcode, permissions TCC refusées, apps protégées par SIP, liens symboliques, fichiers verrouillés, espaces dans les chemins, mode simulation).
- Vérifie la lisibilité en mode Clair et en mode Sombre.
- Lance `Scripts/fetch-7zip.sh`, sans lequel les tests des archives sont ignorés, puis `swift test` et `Scripts/check-localization.sh`. Si `xcode-select -p` indique les Command Line Tools, ajoute `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` devant `swift test`.
- Essaie les commandes du CLI et les tests dans un vrai terminal ou un pseudo-terminal, pas seulement avec une entrée redirigée.
- Vérifie que les notes de version, les README et les images décrivent bien le résultat.
