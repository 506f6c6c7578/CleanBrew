<div align="center">

<img src="docs/images/icon.png" width="128" alt="Icône de CleanBrew">

# CleanBrew

**Désinstallez proprement vos applications Mac et gérez Homebrew, sans ligne de commande.**

[![Dernière version](https://img.shields.io/github/v/release/506f6c6c7578/CleanBrew?label=version&color=e08a3c)](https://github.com/506f6c6c7578/CleanBrew/releases/latest)
![macOS 14 ou plus récent](https://img.shields.io/badge/macOS-14%2B-555?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-f05138?logo=swift&logoColor=white)
[![Licence MIT](https://img.shields.io/badge/licence-MIT-3a7bd5)](LICENSE)

[Télécharger](https://github.com/506f6c6c7578/CleanBrew/releases/latest) · [Fonctionnalités](#fonctionnalités) · [Sécurité](#sécurité) · [Contribuer](CONTRIBUTING.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/uninstall-dark.png">
  <img src="docs/images/uninstall-light.png" width="860" alt="Désinstallation d'une application avec la liste de ses fichiers résiduels">
</picture>

<sub>Applications et fichiers de démonstration.</sub>

</div>

Mettre une application à la Corbeille laisse souvent des caches, des réglages et des programmes de démarrage. CleanBrew les
retrouve, explique pourquoi chaque fichier est concerné et vous laisse décider.

## Fonctionnalités

- **Désinstallation complète** : l'application et ses fichiers résiduels, classés par niveau de certitude.
- **Homebrew en interface graphique** : applications, outils, services, mises à jour, diagnostic et nettoyage du cache.
- **Orphelins** : les fichiers laissés par des applications déjà supprimées.
- **Démarrage et caches** : ce qui se lance avec votre Mac et ce qui prend de la place.
- **Surveillance** : CleanBrew propose un nettoyage quand vous supprimez une application depuis le Finder.
- **Historique** : ce que CleanBrew a mis à la Corbeille peut être restauré tant qu'elle n'est pas vidée.
- **Mises à jour intégrées** : vérifiées à chaque lancement, puis installées en un clic ou automatiquement.

## Installation

CleanBrew demande macOS 14 ou plus récent et un Mac Apple Silicon.

1. Téléchargez le fichier `.zip` de la [dernière version](https://github.com/506f6c6c7578/CleanBrew/releases/latest).
2. Ouvrez-le, puis glissez **CleanBrew** dans le dossier **Applications**.
3. Ouvrez CleanBrew. macOS bloque ce premier lancement, car l'application n'est pas notariée par Apple.
4. Allez dans **Réglages Système > Confidentialité et sécurité**, puis cliquez sur **Ouvrir quand même**.

Homebrew est facultatif. Sans lui, seule la section Homebrew est indisponible.

### Autorisations

| Autorisation | Utilité |
| --- | --- |
| Accès complet au disque | Mesurer et nettoyer les conteneurs d'applications |
| Automatisation | Laisser Homebrew fermer une application pendant sa désinstallation |
| Notifications | Signaler une application supprimée depuis le Finder ou une mise à jour de CleanBrew |

## Sécurité

CleanBrew supprime des fichiers : la prudence passe avant l'exhaustivité.

- **Vous gardez le contrôle.** Vos fichiers ne sont jamais supprimés sans confirmation. Un mode simulation
  montre le résultat sans rien modifier.
- **Tout passe par la Corbeille.** Seule exception : Homebrew supprime définitivement ses paquets et son cache.
- **Les fichiers partagés sont protégés.** Un fichier utilisé par une autre application est verrouillé ou masqué.
- **Chaque chemin est vérifié deux fois**, à l'analyse puis juste avant la suppression.
- **Les mises à jour sont signées.** Une version modifiée est refusée avant même d'être ouverte.
- **Aucune télémétrie.** CleanBrew ne collecte aucune donnée.

### Comment un fichier est reconnu

| Certitude | Preuve | Par défaut |
| --- | --- | --- |
| 100 % | Identifiant exact, composant embarqué, groupe signé, programme lancé, chemin déclaré par Homebrew | Coché |
| 70 % | Nom exact de l'application, composant commun à l'éditeur | Coché |
| 40 % | Dossier ou identifiant du même éditeur | Décoché |

Un orphelin n'est jamais coché d'avance.

## Désinstaller CleanBrew

Désactivez **Ouvrir CleanBrew à la connexion** dans les réglages, quittez l'application, puis mettez-la à la Corbeille. Depuis
une copie du dépôt, `Scripts/uninstall.sh` retire aussi son historique, ses réglages et ses autorisations.

## Contribuer

Les idées, rapports de bugs et contributions sont les bienvenus dans les
[issues](https://github.com/506f6c6c7578/CleanBrew/issues). La construction, les tests et la publication sont décrits dans
[CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

CleanBrew est distribué sous [licence MIT](LICENSE). Les mises à jour utilisent [Sparkle](https://sparkle-project.org), dont
la licence est incluse dans l'application. CleanBrew n'est pas affilié à Homebrew.
