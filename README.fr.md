<div align="center">

<img src="docs/images/icon.png" width="128" alt="Icône de Nucleus">

# Nucleus

**Désinstallez proprement vos applications, libérez de l'espace, gérez Homebrew et gardez un œil sur votre Mac.**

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
native, l'entretien du disque, le suivi du système, Homebrew, des outils de développement et le contrôle des autorisations.

## Fonctionnalités

Nucleus s'ouvre sur un **Bilan** : la place disponible, les protections actives, les mises à jour, les dernières opérations et
ce qui mérite votre attention, avec un lien vers la bonne page. Il montre des faits, sans donner de note, dit ce qu'il n'a pas pu
vérifier et ne modifie rien. Vous pouvez ignorer un point : il revient s'il s'aggrave ou concerne un nouvel élément. **Diagnostic...** prépare un résumé anonyme à joindre à une demande d'aide.

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/overview-dark.png">
  <img src="docs/images/fr/overview-light.png" width="860" alt="Bilan : place disponible, protections actives, activité récente et points à examiner">
</picture>

</div>

### Applications

| Section | Ce qu'elle fait |
| --- | --- |
| **Désinstalleur** | Supprime une application et ses fichiers résiduels, classés par niveau de certitude |
| **Fichiers orphelins** | Retrouve ce qu'ont laissé des applications déjà supprimées |
| **Compatibilité** | Repère les logiciels conçus pour les Mac Intel, que macOS 28 ne prendra presque plus en charge |
| **Associations** | Choisit l'application qui ouvre chaque type de fichier et répare le menu « Ouvrir avec » |

### Stockage

| Section | Ce qu'elle fait |
| --- | --- |
| **Espace disque** | Montre comment votre disque est utilisé et ce qui peut être recréé. Nettoie les caches des applications, de Xcode, npm, pnpm, pip, Cargo, Go ou Gradle, ceux de Docker et de Podman, et les dépendances de vos projets. Retrouve aussi les gros fichiers, les versions de Node et Python installées par nvm et pyenv, les modèles d'IA de Hugging Face, LM Studio et Ollama, et les simulateurs Xcode. Compare ensuite l'estimation à l'espace vraiment libéré, et peut noter chaque jour la place disponible |
| **Carte du disque** | Dessine ce qui prend de la place dans un dossier ou sur tout le disque. Cliquez sur un dossier pour y entrer |
| **Doublons** | Retrouve les fichiers identiques, quel que soit leur nom, et garde toujours un exemplaire |
| **Archives** | Ouvre, parcourt, vérifie et extrait les archives ZIP, 7z, RAR, tar et bien d'autres, sans jamais remplacer un fichier. Crée des archives ZIP, 7z et tar, avec un mot de passe ou en plusieurs parties |
| **Sauvegardes** | Supprime les instantanés Time Machine, exclut de vos sauvegardes les dossiers recréables et montre la place prise par celles d'iPhone et d'iPad |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/map-dark.png">
  <img src="docs/images/fr/map-light.png" width="860" alt="Carte du disque : la taille de chaque dossier, dessinée en rectangles">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/storage-dark.png">
  <img src="docs/images/fr/storage-light.png" width="860" alt="Espace disque : comment le disque est utilisé et ce qui peut être recréé">
</picture>

</div>

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/archives-dark.png">
  <img src="docs/images/fr/archives-light.png" width="860" alt="Archives : le contenu d'un fichier ZIP, avec un avertissement sur le programme qu'il contient">
</picture>

</div>

### Système et démarrage

| Section | Ce qu'elle fait |
| --- | --- |
| **Éléments de démarrage** | Montre qui a publié ce qui se lance en arrière-plan, signale les ajouts et permet de les désactiver. Explique quand chacun se lance et permet de modifier vos propres agents |
| **Processus actifs** | Montre ce qui sollicite le processeur, la mémoire et le disque, et permet d'arrêter un programme |
| **Plantages** | Montre quelles applications ont planté, quand et pourquoi |
| **Réseau** | Montre quel programme occupe un port, permet de l'arrêter liste les serveurs auxquels vos applications sont connectées et teste vos serveurs DNS |
| **Batterie et veille** | Montre l'usure, les cycles et la température de la batterie, et les applications qui empêchent la mise en veille |
| **Extensions et polices** | Liste les modules ajoutés au Finder, à Safari, à Coup d'œil ou au système, et les polices que vous avez ajoutées, doublons compris |
| **Spotlight** | Montre si vos disques sont indexés et reconstruit l'index quand la recherche oublie des fichiers |
| **Nettoyage du clavier** | Bloque le clavier, le trackpad et la souris et rend les écrans noirs, le temps de nettoyer votre Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/network-dark.png">
  <img src="docs/images/fr/network-light.png" width="860" alt="Programmes qui occupent un port, avec un bouton pour les arrêter">
</picture>

</div>

### Homebrew

| Section | Ce qu'elle fait |
| --- | --- |
| **Paquets et casks** | Installe, met à jour et désinstalle, sans ligne de commande. Peut chercher les nouvelles versions chaque jour ou chaque semaine |
| **Dépendances** | Montre pourquoi un paquet est installé et ce qui en a besoin |
| **Services et dépôts** | Démarre et arrête les services, ajoute et retire les dépôts tiers |
| **Profils** | Exporte et importe un `Brewfile` pour retrouver vos logiciels sur un autre Mac |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/dependencies-dark.png">
  <img src="docs/images/fr/dependencies-light.png" width="860" alt="Paquets Homebrew qui dépendent d'openssl">
</picture>

</div>

### Développement

| Section | Ce qu'elle fait |
| --- | --- |
| **Dépôts Git** | Signale les modifications et les commits qui n'existent que sur ce Mac |
| **Conteneurs** | Montre l'état de vos conteneurs Docker et Podman et leurs derniers messages, sans rien y changer |
| **Environnement** | Vérifie le `PATH` de votre terminal, montre quel fichier définit chaque variable et retire les dossiers introuvables ou en double |
| **Fichier hosts** | Active ou désactive des lignes de `/etc/hosts`, une par une ou par profil |
| **Clés et certificats** | Liste vos clés SSH et les certificats qui expirent bientôt |

<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/fr/environment-dark.png">
  <img src="docs/images/fr/environment-light.png" width="860" alt="Dossiers du PATH, avec ceux qui sont introuvables ou en double">
</picture>

</div>

### Sécurité et audit

| Section | Ce qu'elle fait |
| --- | --- |
| **Protection du Mac** | Vérifie FileVault, SIP, Gatekeeper, le coupe-feu, les mises à jour et les autres protections de macOS, avec un lien vers le réglage et vers l'explication d'Apple |
| **Confidentialité** | Montre quelles applications ont accès au disque, à l'écran ou au clavier |
| **Signatures** | Identifie l'éditeur de chaque application, vérifie que ses fichiers n'ont pas été modifiés et réunit sa signature, son origine et ses autorisations dans une fiche |
| **Métadonnées** | Crée des copies de vos photos et de vos PDF sans position GPS, appareil, auteur, titre ni dates, avant un partage. Pour les vidéos, les sons et les textes, retire seulement les attributs ajoutés par macOS |
| **Historique et quarantaine** | Restaure ce que Nucleus a mis à la Corbeille, annule ses modifications système, garde le journal complet de ses opérations et montre l'origine des fichiers téléchargés |

### Au quotidien

Avec `⌘K`, vous trouvez une section, une application ou un paquet. Les flèches à côté du titre reviennent aux pages
précédentes. Avec `⌘?`, l'aide présente chaque fonctionnalité. Les listes à cocher se cherchent et se filtrent. Pendant une
longue analyse, une barre de progression montre où elle en est. Si elle se termine pendant que vous êtes sur une autre page, une
notification vous y ramène en un clic.

La barre des menus montre la place disponible, le processeur, la mémoire et les points à examiner. Nucleus y propose un
nettoyage quand vous supprimez une application dans le Finder. Il peut aussi refaire le Bilan chaque jour ou chaque semaine et
vous prévenir seulement d'un nouveau point, ou vous rappeler, une fois par semaine au plus, les projets inactifs dont les
dépendances occupent de la place. Si vous l'activez, il cherche aussi les mises à jour Homebrew et vous dit quels paquets sont
concernés, sans en installer aucune. Il ne supprime jamais rien de lui-même.

Dans le Finder, un clic droit sur une application propose de la désinstaller avec Nucleus, et sur une photo, une vidéo, un PDF
ou un texte, d'en retirer les métadonnées. Sur n'importe quel fichier, il propose de le compresser, et sur une archive, de
l'extraire. Un bouton dans la barre du Finder, à activer dans les réglages, réunit les actions pour les fichiers choisis.

Nucleus est disponible en français et en anglais, et suit la langue et le thème de votre Mac. Dans les réglages, vous pouvez
en choisir d'autres, masquer les rubriques qui ne vous servent pas et décider si Nucleus s'ouvre réduit au démarrage du Mac.

### Dans le terminal

Installez la commande `nucleus` depuis **Réglages > Terminal**. Nucleus ajoute un lien dans un dossier où le terminal cherche
déjà ses commandes, sans toucher à votre configuration.

```sh
nucleus check
nucleus status
nucleus trust "Nom de l'application"
nucleus report
nucleus containers
nucleus dns example.com
nucleus clean --dry-run
nucleus uninstall "Nom de l'application"
nucleus duplicates ~/Downloads --dry-run
nucleus archive photos.zip
nucleus extract photos.zip
nucleus compress photos.7z Photos --password
nucleus hosts
nucleus log
```

Elle suit les exclusions et le mode simulation de l'application, et demande une confirmation avant de supprimer ou de
modifier quoi que ce soit. Dans un script, il faut préciser `--dry-run` ou `--yes`, et `--json` donne le résultat des analyses
dans un format facile à lire par un programme. Les autres commandes sont dans la section **Aide** et dans `nucleus help`.

macOS accorde l'accès complet au disque à chaque application : celui de Nucleus ne s'étend pas à votre terminal. La commande
fonctionne sans, mais ses analyses peuvent être incomplètes. L'accorder au terminal le donne aussi à tout ce que vous y
lancez.

## Installation

Nucleus demande macOS 14 ou plus récent et un Mac Apple Silicon.

1. Téléchargez le fichier `.dmg` de la [dernière version](https://github.com/506f6c6c7578/Nucleus/releases/latest).
2. Ouvrez-le, puis glissez **Nucleus** sur le dossier **Applications**.
3. Ouvrez Nucleus. macOS bloque ce premier lancement, car l'application n'est pas notariée par Apple.
4. Allez dans **Réglages Système > Confidentialité et sécurité**, puis cliquez sur **Ouvrir quand même**.

Homebrew, Docker et Podman sont facultatifs. Sans eux, seules leurs fonctions sont indisponibles.

### Autorisations

Elles sont toutes facultatives.

| Autorisation | Utilité |
| --- | --- |
| Accès complet au disque | Nettoyer les conteneurs d'applications, lire les autorisations accordées et les sauvegardes d'iPhone et d'iPad |
| Accessibilité | Bloquer le clavier, le trackpad et la souris pendant le **Nettoyage du clavier** |
| Automatisation | Laisser Homebrew fermer une application pendant sa désinstallation |
| Notifications | Signaler une application supprimée depuis le Finder, un nouveau point du Bilan, des projets inactifs, des paquets Homebrew à mettre à jour ou une mise à jour de Nucleus |
| Bureau, Documents, Téléchargements | Y chercher les gros fichiers, les doublons, les dépôts Git et les dépendances de vos projets |

Le mot de passe administrateur n'est demandé que pour les actions qui l'exigent, comme reconstruire l'index Spotlight,
modifier le fichier hosts ou mesurer les dossiers réservés à l'administrateur dans la carte du disque.

## Sécurité

Nucleus supprime des fichiers : la prudence passe avant l'exhaustivité.

**Avant une suppression**

- Rien n'est supprimé sans votre confirmation, et un mode simulation montre le résultat sans rien modifier.
- Chaque chemin est vérifié deux fois, à l'analyse puis juste avant l'action.
- Un fichier utilisé par une autre application est verrouillé ou masqué.
- Le nettoyage des outils de développement se limite à une liste fixe de caches.
- Dans vos projets, seuls `node_modules`, `.venv`, `target` et `.build` peuvent être proposés, jamais cochés d'avance. Il
  faut un fichier de verrouillage pour les recréer, et Git ne doit pas les suivre.
- Les gros fichiers, les polices, les doublons et les modèles d'IA ne sont jamais cochés d'avance. Les polices de macOS ne
  sont pas proposées.
- Dans un groupe de doublons, un exemplaire est toujours verrouillé. Nucleus vérifie qu'il est intact juste avant de
  supprimer les autres.
- Les modèles d'Ollama partagent leurs fichiers : Nucleus ne les supprime pas et donne la commande à utiliser.
- Les sauvegardes d'iPhone et d'iPad sont affichées, jamais supprimées.
- Un élément coché, puis masqué par une recherche ou un filtre, est conservé.
- Une version de Node ou Python en cours d'utilisation, par défaut ou contenant des environnements pyenv est verrouillée.

**Pendant une suppression**

- Vos fichiers vont dans la Corbeille et peuvent être restaurés tant qu'elle n'est pas vidée.
- Homebrew, Docker et Podman suppriment définitivement ce que vous leur demandez de nettoyer. Les volumes sont affichés,
  jamais supprimés.
- Les simulateurs et les instantanés Time Machine sont aussi supprimés définitivement, après un avertissement. Un simulateur
  ouvert est protégé.

**Quand un fichier système change**

- Seuls le fichier hosts, vos propres agents de démarrage et les lignes du `PATH` dans vos fichiers de terminal peuvent être
  modifiés. Nucleus en garde une copie avant chaque changement, que vous pouvez annuler depuis l'historique.
- Une ligne du `PATH` n'est supprimée que si elle n'ajoute qu'un dossier introuvable ou en double. Nucleus relance ensuite votre
  shell, et remet le fichier si le reste du `PATH` a changé.
- Si le fichier a changé entre-temps, Nucleus s'arrête sans rien écrire.

**Le reste du temps**

- Les protections de macOS, les autorisations, les signatures, la quarantaine, les connexions, les rapports de plantage, les clés
  SSH et les certificats sont lus, jamais modifiés. Le contenu d'une clé privée n'est jamais affiché.
- Un point ignoré reste visible dans sa propre liste. Une protection ignorée n'est jamais comptée comme active.
- Les conteneurs et leurs messages sont lus, jamais modifiés. Les mots de passe et les jetons reconnus y sont masqués.
- Les dépôts Git sont lus sans contacter de serveur. Un dépôt qui lance ses propres commandes n'est pas analysé.
- Exclure un dossier des sauvegardes ajoute seulement une marque que Time Machine sait lire. Vous pouvez la retirer au même
  endroit.
- Une archive est lue par un outil isolé, sans accès au réseau, qui n'écrit que dans un dossier temporaire. Les liens qui mènent à
  l'extérieur ne sont pas extraits, rien n'est remplacé et Nucleus s'arrête avant de remplir le disque. Les fichiers gardent la
  marque de quarantaine de l'archive.
- Le mot de passe d'une archive reste en mémoire jusqu'à sa fermeture. Il n'est ni enregistré ni écrit dans le journal.
- Les métadonnées sont retirées d'une copie : l'original reste intact. Les programmes, les archives et les installateurs sont
  refusés, pour que cet outil ne serve pas à contourner les contrôles de macOS. La copie d'un PDF est relue avant d'être gardée.
  Un PDF signé, chiffré ou dont la structure n'est pas reconnue est refusé.
- Un processus de macOS ou d'un autre utilisateur ne peut pas être arrêté depuis Nucleus.
- **Nettoyage du clavier** bloque les touches sans les enregistrer. Maintenir `⌘` et `esc` pendant 3 secondes y met fin. Il
  s'arrête aussi de lui-même après la durée choisie, quand votre Mac est verrouillé ou quand un mot de passe est demandé.
  Touch ID et le bouton d'alimentation ne peuvent pas être bloqués.
- Un `Brewfile` peut contenir du code. Nucleus refuse toute ligne qui n'est pas une simple déclaration de paquet.
- Les mises à jour sont signées. Une version modifiée est refusée avant même d'être ouverte.
- Le journal reste sur votre Mac, lisible par vous seul, et s'efface après 90 jours. Les mots de passe et les jetons reconnus y
  sont masqués. À l'export, votre dossier personnel est remplacé par `~`.
- Le diagnostic à partager ne contient aucun nom d'application, de fichier, de disque ou de certificat. Vous le lisez en entier
  avant de l'enregistrer, et Nucleus ne l'envoie pas.
- Les relevés de la place disponible sont désactivés par défaut. Ils restent sur votre Mac, un an au plus, et sont effacés quand
  vous les désactivez.
- Un outil de macOS qui ne répond pas est arrêté après un délai, et ce qu'il devait vérifier s'affiche comme inconnu.
- Aucune donnée n'est collectée. Nucleus ne contacte que GitHub, pour chercher ses mises à jour. Si vous activez
  l'affichage des domaines ou lancez un test dans **Réseau**, il interroge aussi vos serveurs DNS. Homebrew utilise sa
  propre connexion, quand vous le lancez ou selon la recherche automatique que vous avez choisie.

[SECURITY.md](SECURITY.md) explique comment signaler une faille, et le [modèle de menaces](docs/THREAT_MODEL.md) ce que Nucleus
ne peut pas empêcher (en anglais).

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
[CONTRIBUTING.md](CONTRIBUTING.md), et la suite prévue dans la [feuille de route](ROADMAP.md), en anglais.

## Licence

Nucleus est distribué sous [licence MIT](LICENSE). Les mises à jour utilisent
[Sparkle](https://sparkle-project.org) et les archives [7-Zip](https://www.7-zip.org), sous licence LGPL avec une restriction sur le
code RAR. Leurs licences sont incluses dans l'application. Nucleus n'est affilié ni à Homebrew, ni à Docker, ni à Podman, ni à Apple.
