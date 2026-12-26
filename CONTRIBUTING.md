# Contribuer à Nucleus

Nucleus est écrit en Swift 6 et SwiftUI. Sa seule dépendance est Sparkle, pour les mises à jour.

## Proposer une modification

La branche `main` est protégée : toute modification passe par une pull request, fusionnée seulement si les tests réussissent.
Partez d'un fork ou d'une nouvelle branche, puis ouvrez la pull request vers `main`.

## Construire

```sh
Scripts/build-app.sh
open build/Nucleus.app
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
`build/Nucleus.dmg`.

## Tester

```sh
swift test
```

Sans Xcode, ajoutez `SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk` devant la commande.

`swift run nucleus-cli` propose les commandes `apps`, `scan <nom>`, `orphans`, `brew` et `launch`, toutes en lecture seule.

## Organisation

| Dossier | Contenu |
| --- | --- |
| `Nucleus/Core` | Détection, sécurité, suppression et Homebrew, sans interface |
| `Nucleus/App` | État de l'application, notifications et mises à jour |
| `Nucleus/UI` | Vues SwiftUI |
| `NucleusCLI` | Outil de diagnostic en ligne de commande |
| `Tests` | Tests de `Nucleus/Core` |

Toute suppression doit passer par `SafetyGuard`. Une nouvelle règle de détection doit être accompagnée d'un test.

Nucleus s'appelait CleanBrew jusqu'à la version 1.1.1. L'identifiant `com.pollux.CleanBrew`, le certificat `CleanBrew` et le
dossier `Application Support/CleanBrew` gardent l'ancien nom : les changer ferait perdre les mises à jour, les autorisations ou
l'historique des installations existantes.

## Publier une version

Réservé au mainteneur. Préparez une seule fois le certificat avec `Scripts/create-certificate.sh` et la clé de signature des
mises à jour avec `Scripts/setup-updates.sh`. Un certificat Apple Development ne convient pas : il contient une adresse e-mail,
qui deviendrait publique.

Gardez une copie de la clé privée hors de ce Mac et ne l'ajoutez jamais au dépôt : sans elle, les versions installées refusent
toute mise à jour.

1. Écrivez les nouveautés dans `ReleaseNotes/<version>.md`.
2. Validez le reste de votre code avec git, puis ouvrez la pull request de la version :

```sh
Scripts/release.sh <version>
```

3. Fusionnez-la une fois les tests réussis.

La fusion déclenche le workflow Publication. Si les tests passent et que la version de `Info.plist` est plus récente que la
dernière release, `Scripts/publish.sh` construit et signe l'application, crée son image disque, puis publie la release. Les
utilisateurs reçoivent alors la mise à jour. Les autres fusions ne publient rien.

Les clés sont des secrets de l'environnement GitHub `release`, accessible uniquement depuis la branche `main` :

| Secret | Contenu |
| --- | --- |
| `CERTIFICATE` | Certificat `CleanBrew` et sa clé, au format PKCS #12 encodé en base64 |
| `CERTIFICATE_PASSWORD` | Mot de passe de ce fichier |
| `SPARKLE_PRIVATE_KEY` | Clé privée exportée par `generate_keys -x` |

Si GitHub Actions est indisponible, publiez depuis votre Mac la version déjà fusionnée dans `main` :

```sh
CODESIGN_IDENTITY="CleanBrew" Scripts/publish.sh
```
