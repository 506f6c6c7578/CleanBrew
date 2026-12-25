# Contribuer à CleanBrew

CleanBrew est écrit en Swift 6 et SwiftUI. Sa seule dépendance est Sparkle, pour les mises à jour.

## Construire

```sh
Scripts/build-app.sh
open build/CleanBrew.app
```

Les Command Line Tools suffisent. Sans Xcode, le script utilise le SDK macOS 26, car le SDK 27 exige des macros SwiftUI
livrées uniquement avec Xcode.

Par défaut, la signature est ad hoc : macOS oublie l'accès complet au disque à chaque reconstruction. Pour le conserver, créez
une fois un certificat local, puis signez avec lui :

```sh
Scripts/create-certificate.sh
CODESIGN_IDENTITY="CleanBrew" Scripts/build-app.sh
```

`Scripts/install.sh` construit l'application et la copie dans `/Applications`. `Scripts/build-dmg.sh` crée l'image disque
`build/CleanBrew.dmg`.

## Tester

```sh
swift test
```

Sans Xcode, ajoutez `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` devant la commande.

`swift run cleanbrew-cli` propose les commandes `apps`, `scan <nom>`, `orphans`, `brew` et `launch`, toutes en lecture seule.

## Organisation

| Dossier | Contenu |
| --- | --- |
| `CleanBrew/Core` | Détection, sécurité, suppression et Homebrew, sans interface |
| `CleanBrew/App` | État de l'application, notifications et mises à jour |
| `CleanBrew/UI` | Vues SwiftUI |
| `CleanBrewCLI` | Outil de diagnostic en ligne de commande |
| `Tests` | Tests de `CleanBrew/Core` |

Toute suppression doit passer par `SafetyGuard`. Une nouvelle règle de détection doit être accompagnée d'un test.

## Publier une version

Réservé au mainteneur. Préparez une seule fois le certificat avec `Scripts/create-certificate.sh` et la clé de signature des
mises à jour avec `Scripts/setup-updates.sh`. Un certificat Apple Development ne convient pas : il contient une adresse e-mail,
qui deviendrait publique.

Gardez une copie de la clé privée hors de ce Mac et ne l'ajoutez jamais au dépôt : sans elle, les versions installées refusent
toute mise à jour.

1. Écrivez les nouveautés dans `ReleaseNotes/<version>.md`.
2. Validez votre code avec git.
3. Lancez la publication :

```sh
CODESIGN_IDENTITY="CleanBrew" Scripts/release.sh <version>
```

Le script change le numéro de version, construit et signe l'application, crée son image disque, enregistre et envoie la version
dans git, puis crée la release GitHub. Tout se passe sur votre Mac, sans GitHub Actions. Seule une version publiée ainsi est
proposée aux utilisateurs : un commit ou un push ne déclenche rien.
