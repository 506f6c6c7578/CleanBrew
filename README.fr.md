<div align="center">

<img src="docs/images/icon.png" width="128" alt="Icône de Nucleus">

# Nucleus

**Désinstallez proprement vos applications, libérez de l'espace, gérez Homebrew et contrôlez la sécurité de votre Mac.**

[![Dernière version](https://img.shields.io/github/v/release/506f6c6c7578/Nucleus?label=version&color=6d28d9)](https://github.com/506f6c6c7578/Nucleus/releases/latest)
![macOS 14 ou plus récent](https://img.shields.io/badge/macOS-14%2B-555?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-3a7bd5)](LICENSE)

[English](README.md) · [Site web](https://nucleus.paulviandier.com) · [Télécharger](https://github.com/506f6c6c7578/Nucleus/releases/latest) · [Fonctionnalités](#fonctionnalités) · [Sécurité](#sécurité) · [Contribuer](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/uninstall-dark.png">
  <img src="docs/images/fr/uninstall-light.png" width="860" alt="Désinstallation d'une application avec la liste de ses fichiers résiduels">
</picture>

<sub>Applications et fichiers de démonstration.</sub>

</div>

Mettre une application à la Corbeille laisse souvent des caches, des réglages et des programmes de démarrage. Nucleus les
retrouve, explique pourquoi chaque fichier est concerné et vous laisse décider. Il réunit aussi, dans une seule application
native, l'entretien du disque, Homebrew et le contrôle des autorisations.

## Fonctionnalités

### Applications

| Section | Ce qu'elle fait |
| --- | --- |
| **Désinstalleur** | Supprime une application et ses fichiers résiduels, classés par niveau de certitude |
| **Fichiers orphelins** | Retrouve ce qu'ont laissé des applications déjà supprimées |
| **Associations** | Choisit l'application qui ouvre chaque type de fichier et répare le menu « Ouvrir avec » |

### Système et démarrage

| Section | Ce qu'elle fait |
| --- | --- |
| **Éléments de démarrage** | Montre qui a publié ce qui se lance en arrière-plan, signale les ajouts et permet de les désactiver |
| **Extensions et polices** | Liste les modules ajoutés au Finder, à Safari, à Coup d'œil ou au système, et les polices que vous avez ajoutées, doublons compris |
| **Espace disque** | Nettoie les caches des applications, de Xcode, npm, pnpm, pip, Cargo, Go ou Gradle, ceux de Docker et les dépendances de vos projets. Retrouve aussi les gros fichiers, les simulateurs Xcode et les instantanés Time Machine |
| **Réseau** | Montre quel programme occupe un port, permet de l'arrêter et liste les serveurs auxquels vos applications sont connectées |
| **Spotlight** | Montre si vos disques sont indexés et reconstruit l'index quand la recherche oublie des fichiers |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/storage-dark.png">
  <img src="docs/images/fr/storage-light.png" width="860" alt="Caches des outils de développement et espace utilisé par Docker">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/network-dark.png">
  <img src="docs/images/fr/network-light.png" width="860" alt="Programmes qui occupent un port, avec un bouton pour les arrêter">
</picture>

</div>

### Homebrew

| Section | Ce qu'elle fait |
| --- | --- |
| **Paquets et casks** | Installe, met à jour et désinstalle, sans ligne de commande |
| **Dépendances** | Montre pourquoi un paquet est installé et ce qui en a besoin |
| **Services et dépôts** | Démarre et arrête les services, ajoute et retire les dépôts tiers |
| **Profils** | Exporte et importe un `Brewfile` pour retrouver vos logiciels sur un autre Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/dependencies-dark.png">
  <img src="docs/images/fr/dependencies-light.png" width="860" alt="Paquets Homebrew qui dépendent d'openssl">
</picture>

</div>

### Sécurité et audit

| Section | Ce qu'elle fait |
| --- | --- |
| **Confidentialité** | Montre quelles applications ont accès au disque, à l'écran ou au clavier |
| **Signatures** | Identifie l'éditeur de chaque application et vérifie que ses fichiers n'ont pas été modifiés |
| **Historique et quarantaine** | Restaure ce que Nucleus a mis à la Corbeille et montre l'origine des fichiers téléchargés |

Avec `⌘K`, vous trouvez une section, une application ou un paquet. Avec `⌘?`, l'aide présente chaque fonctionnalité. Depuis
la barre des menus, Nucleus propose un nettoyage quand vous supprimez une application dans le Finder. Il peut aussi vous
rappeler, une fois par semaine au plus, les projets inactifs dont les dépendances occupent de la place.

Nucleus est disponible en français et en anglais. Il suit la langue de votre Mac, ou celle que vous choisissez dans
**Réglages > Langue**.

### Dans le terminal

Installez la commande `nucleus` depuis **Réglages > Terminal**. Nucleus ajoute un lien dans un dossier où le terminal cherche
déjà ses commandes, sans toucher à votre configuration.

```sh
nucleus status
nucleus clean --dry-run
nucleus uninstall "Nom de l'application"
```

Elle suit les exclusions et le mode simulation de l'application, et demande une confirmation avant de supprimer. Dans un
script, il faut préciser `--dry-run` ou `--yes`. Les autres commandes sont dans la section **Aide** et dans `nucleus help`.

macOS accorde l'accès complet au disque à chaque application : celui de Nucleus ne s'étend pas à votre terminal. La commande
fonctionne sans, mais ses analyses peuvent être incomplètes. L'accorder au terminal le donne aussi à tout ce que vous y lancez.

## Installation

Nucleus demande macOS 14 ou plus récent et un Mac Apple Silicon.

1. Téléchargez le fichier `.dmg` de la [dernière version](https://github.com/506f6c6c7578/Nucleus/releases/latest).
2. Ouvrez-le, puis glissez **Nucleus** sur le dossier **Applications**.
3. Ouvrez Nucleus. macOS bloque ce premier lancement, car l'application n'est pas notariée par Apple.
4. Allez dans **Réglages Système > Confidentialité et sécurité**, puis cliquez sur **Ouvrir quand même**.

Homebrew et Docker sont facultatifs. Sans eux, seules leurs fonctions sont indisponibles.

### Autorisations

Elles sont toutes facultatives.

| Autorisation | Utilité |
| --- | --- |
| Accès complet au disque | Nettoyer les conteneurs d'applications et lire les autorisations accordées |
| Automatisation | Laisser Homebrew fermer une application pendant sa désinstallation |
| Notifications | Signaler une application supprimée depuis le Finder, des projets inactifs ou une mise à jour de Nucleus |
| Bureau, Documents, Téléchargements | Y chercher les gros fichiers et les dépendances de vos projets |

Le mot de passe administrateur n'est demandé que pour les actions qui l'exigent, comme reconstruire l'index Spotlight.

## Sécurité

Nucleus supprime des fichiers : la prudence passe avant l'exhaustivité.

**Avant une suppression**

- Rien n'est supprimé sans votre confirmation, et un mode simulation montre le résultat sans rien modifier.
- Chaque chemin est vérifié deux fois, à l'analyse puis juste avant l'action.
- Un fichier utilisé par une autre application est verrouillé ou masqué.
- Le nettoyage des outils de développement se limite à une liste fixe de caches.
- Dans vos projets, seuls `node_modules`, `.venv`, `target` et `.build` peuvent être proposés, jamais cochés d'avance. Il
  faut un fichier de verrouillage pour les recréer, et Git ne doit pas les suivre.
- Les gros fichiers et les polices ne sont jamais cochés d'avance. Les polices de macOS ne sont pas proposées.

**Pendant une suppression**

- Vos fichiers vont dans la Corbeille et peuvent être restaurés tant qu'elle n'est pas vidée.
- Homebrew et Docker suppriment définitivement ce que vous leur demandez de nettoyer. Les volumes Docker sont affichés,
  jamais supprimés.
- Les simulateurs et les instantanés Time Machine sont aussi supprimés définitivement, après un avertissement. Un simulateur
  ouvert est protégé.

**Le reste du temps**

- Les autorisations, les signatures, la quarantaine et les connexions sont lues, jamais modifiées.
- Un processus de macOS ou d'un autre utilisateur ne peut pas être arrêté depuis Nucleus.
- Un `Brewfile` peut contenir du code. Nucleus refuse toute ligne qui n'est pas une simple déclaration de paquet.
- Les mises à jour sont signées. Une version modifiée est refusée avant même d'être ouverte.
- Aucune donnée n'est collectée. Nucleus ne contacte que GitHub, pour chercher ses mises à jour. Si vous activez
  l'affichage des domaines dans **Réseau**, il interroge aussi votre serveur DNS.

### Comment un fichier est reconnu

| Certitude | Preuve | Par défaut |
| --- | --- | --- |
| 100 % | Identifiant exact, composant embarqué, groupe signé, programme lancé, chemin déclaré par Homebrew | Coché |
| 70 % | Nom exact de l'application, composant commun à l'éditeur | Coché |
| 40 % | Dossier ou identifiant du même éditeur | Décoché |

Un orphelin n'est jamais coché d'avance.

## Désinstaller Nucleus

Désactivez **Ouvrir Nucleus à la connexion** dans les réglages, quittez l'application, puis mettez-la à la Corbeille. Depuis
une copie du dépôt, `Scripts/uninstall.sh` retire aussi son historique, ses réglages, ses autorisations et la commande
`nucleus`.

## Contribuer

Les idées, rapports de bugs et contributions sont les bienvenus dans les
[issues](https://github.com/506f6c6c7578/Nucleus/issues). La construction, les tests et la publication sont décrits dans
[CONTRIBUTING.md](CONTRIBUTING.md), en anglais.

## Licence

Nucleus est distribué sous [licence MIT](LICENSE). Les mises à jour utilisent [Sparkle](https://sparkle-project.org), dont
la licence est incluse dans l'application. Nucleus n'est affilié ni à Homebrew, ni à Docker, ni à Apple.
