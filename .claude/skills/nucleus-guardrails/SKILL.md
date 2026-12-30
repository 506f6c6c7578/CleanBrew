---
name: nucleus-guardrails
description: Garde-fous de securite, architecture Swift 6, Design System Pollux Violet et regles metier critiques pour Nucleus (desinstalleur macOS, Dev Cleaner, doublons, fichier hosts, agents de demarrage, processus, metadonnees, Homebrew, audit TCC/codesign/xattr). Utiliser avant toute modification d'un module de suppression, d'analyse disque, de fichier systeme, de processus externe ou d'interface SwiftUI.
---

# Garde-fous metier et securite — Nucleus

## 1. Suppression et manipulation du systeme de fichiers
- **Confirmation obligatoire** : aucune suppression, purge ou modification disque sans validation explicite de l'utilisateur.
- **Mode simulation (dry-run)** : chaque action destructive doit supporter une simulation sans aucun effet de bord sur le disque.
- **Corbeille par defaut** : utilise `FileManager.trashItem` pour les fichiers utilisateur. Affiche un avertissement explicite lorsque la suppression est definitive (paquets/cache Homebrew, artefacts Docker).
- **Double verification des chemins** : verifie l'existence, le type et l'absence de verrouillage d'un chemin une premiere fois a l'analyse, puis une seconde fois juste avant l'action.
- **Normalisation** : resous toujours les liens symboliques (`resolvingSymlinksInPath()`) et verifie que la cible reste strictement dans les repertoires autorises.
- **Fichiers partages et orphelins** : verrouille ou masque tout fichier utilise par une autre application. Ne coche jamais un fichier orphelin, un doublon, un gros fichier, une police ou un modele d'IA par defaut.
- **Protection SIP** : ne tente jamais de modifier ou supprimer un element protege par System Integrity Protection.

## 2. Regles specifiques aux modules
- **Dev Cleaner** : limite strictement le scan aux dossiers de build et caches regenerables (`DerivedData`, caches `npm`/`pip`/`cargo`, images et cache de construction Docker/Podman inutilises, simulateurs iOS). Les volumes Docker et Podman sont affiches, jamais supprimes. Interdiction absolue de toucher aux depots `.git`, fichiers sources ou bases de donnees locales.
- **Audit TCC, signatures et quarantaine** : reste en lecture seule sur les etats TCC, `codesign -dv --verbose=4` et `xattr`. Ne retire jamais `com.apple.quarantine` sans demande explicite et confirmee de l'utilisateur.
- **Doublons** : garde toujours un exemplaire verrouille et verifie qu'il est intact juste avant de supprimer les copies (`DuplicateFinder.refused`).
- **Modeles d'IA** : seuls les modeles entiers de Hugging Face et LM Studio vont dans la Corbeille. Ceux d'Ollama restent verrouilles (fichiers partages), avec la commande `ollama rm` a copier.
- **Archives** : passe uniquement par `ArchiveService` : outil isolé par `sandbox-exec`, dossier temporaire, aucun fichier remplace, liens exterieurs retires, quarantaine copiee, archive creee relue. Le mot de passe passe par l'entree standard, jamais par les arguments ni le journal.
- **Conteneurs** : lecture seule (`ps` et `logs`) avec l'identifiant hexadecimal, sortie limitee et secrets masques. Jamais demarres, arretes ni supprimes.
- **Diagnostic DNS** : domaine valide par `DNSDiagnostic.domain`, envoye a la demande et seulement aux serveurs du Mac.
- **Points ignores** : `ReviewMemory` est la seule source (Bilan, Protection du Mac, barre des menus, CLI). Un point ignore ne devient jamais sur et revient s'il s'aggrave.
- **Services du Finder et taches planifiees** : ouvrent une page ou previennent, sans rien supprimer ni modifier. Seule exception, desactivee par defaut : `brew update`, qui n'installe et ne met a jour aucun paquet, jamais en mode simulation.
- **Sauvegardes d'iPhone et d'iPad** : affichees, jamais supprimees.
- **Exclusions Time Machine** : limitees aux dossiers recreables reconnus, apres `SafetyGuard.validate`, toujours reversibles.
- **Depots Git** : lecture seule avec les options de `RepositoryInventory`, sans serveur contacte ni commande du depot lancee.
- **Protections de macOS et rapports de plantage** : lecture seule. Une information absente s'affiche comme inconnue.
- **Node et Python** : verrouille les versions par defaut, en cours d'utilisation ou contenant des environnements pyenv.
- **Fichier hosts et agents de demarrage** : passe uniquement par `ConfigurationService` (copie avant ecriture, refus si le fichier a change, annulation depuis l'historique). Aucun autre fichier systeme n'est modifiable, sauf une ligne du `PATH` dans les fichiers de shell de l'utilisateur.
- **PATH** : passe par `PathRepairService` : une seule ligne simple, un seul dossier introuvable ou en double, puis verification du `PATH` et retour en arriere si le reste a change.
- **Processus** : passe par `ProcessStopService`, apres confirmation. Les processus de macOS et des autres utilisateurs sont proteges.
- **Nettoyage du clavier** : passe uniquement par `InputBlocker`, toujours avec une limite de temps, le geste `UnlockGesture` et l'arret au verrouillage de la session. Ne garde et ne journalise jamais les touches recues.
- **Metadonnees** : cree une copie, ne touche jamais a l'original et refuse les programmes, archives et installateurs. Les PDF passent par `PDFSanitizer`, qui refuse ceux qui sont signes, chiffres ou inattendus. Un contenu non examine ne s'affiche jamais comme propre.
- **Cles et variables** : n'affiche jamais le contenu d'une cle privee et masque les variables qui ressemblent a un secret.
- **Diagnostic a partager** : passe par `DiagnosticReport`, sans aucun nom d'application, de fichier, de disque ou de certificat, et affiche en entier avant l'export.
- **Mode simulation** : une action qui modifie le Mac est simulee, ou son bouton est desactive.
- **Journal des operations** : enregistre chaque action et simulation dans `ActivityLog`, sans aucun secret. Toute sortie passe par `LogReport`, qui masque le dossier personnel.

## 3. Execution de processus externes
- Passe toujours les arguments a `Process` sous forme de tableau `[String]`.
- Interdiction totale d'interpoler une entree utilisateur ou un chemin dans une commande shell (`/bin/sh -c`, `zsh -c`).
- Donne un `timeout` a chaque `Command` en lecture seule, jamais a une commande qui modifie quelque chose. Sans reponse, l'etat est inconnu, jamais sur.
- Utilise des chemins absolus ou resolus proprement pour `brew`, `codesign`, `xattr`, `docker`, `xcrun` et `lsregister`.

## 4. Concurrence Swift 6 et Performance
- Aucune operation disque, appel `Process` ou lecture de metadonnees sur `@MainActor`.
- Utilise des acteurs dedies et `withTaskGroup` avec concurrence bornee pour les scans massifs.
- Montre la progression de toute tache de plus de quelques secondes avec `WorkProgress`, sans jamais inventer un pourcentage quand le total est inconnu.
- Regroupe les `URLResourceKey` lors des enumerations de fichiers au lieu d'interroger `FileManager` fichier par fichier.
- Zero contournement (`nonisolated(unsafe)`, `@unchecked Sendable` sans verrou prouve, `!`, `try!`).

## 5. UI / UX et conventions de code
- Utilise exclusivement `UI/DesignSystem/` et `Assets.xcassets` (palette Pollux Violet adaptative Light/Dark, couleurs semantiques vert `#10B981`, ambre `#F59E0B`, rouge `#EF4444`, police `SF Mono` pour les chemins).
- Nomme la ligne d'un bouton repete avec `accessibilityLabel(_:of:)`.
- Utilise uniquement l'apostrophe ASCII simple `'` (jamais `’`) et n'ajoute aucun commentaire dans le code.
