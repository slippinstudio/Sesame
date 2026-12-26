<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>Une application native de la barre des menus macOS qui détecte les codes de vérification depuis Messages et Apple Mail et les saisit discrètement.</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <strong>Français</strong> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame reste discret dans la barre des menus, surveille les SMS/iMessage et les fichiers `.emlx` d’Apple Mail via `FSEvents` basse consommation, et extrait les codes entièrement en local. Il complète la saisie automatique système dans les navigateurs tiers, les applications Electron, les terminaux et les bureaux à distance.

## Fonctionnalités

- **Surveillance native économe** : Utilise CoreServices `FSEvents` sur `~/Library/Messages` (`chat.db`, `chat.db-wal`, `chat.db-shm`) et Apple Mail avec SQLite3 en lecture seule.
- **Décodage macOS moderne** : Lit `message.text` et décode `attributedBody` (`streamtyped` et archive) lorsque `text` est vide.
- **Extraction résistante au bruit** : Masque URL, e-mails, dates, heures, numéros de téléphone et longs identifiants numériques avant le calcul de distance aux mots-clés.
- **Analyse complète Apple Mail** : Gère `.emlx`, multipart, `quoted-printable`, `base64`, en-têtes MIME, HTML seul et dossier Mail personnalisé.
- **Panneau flottant non activant** : `NSPanel` AppKit natif qui suit l’écran actif et fonctionne sur les Spaces plein écran sans voler le focus.
- **Automatisation flexible** : Copie/collage automatiques, saisie clavier Unicode directe, restauration du presse-papiers, touche Entrée, listes d’expéditeurs et applications ignorées.
- **Barre des menus épurée & Réglages** : Icône SF Symbol `checkmark.message` sans `toolTip` (évite les infobulles bloquées). Fenêtre à cinq onglets : Général, Règles (avec test en direct), Autorisations, Historique et À propos.
- **Huit langues** : anglais, chinois simplifié/traditionnel, japonais, coréen, allemand, français et espagnol.
- **Prêt pour les mises à jour** : Sparkle 2.10.0 intégré (vérification de signature forcée, désactivé en Debug et sans clé).

## Fonctionnement

```text
Messages (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents (temporisé)
                │
                ▼
  SQLite3 lecture seule / Parseur MIME & HTML
                │
                ▼
  VerificationCodeParser (masquage + distance)
                │
                ▼
  Presse-papiers / CGEvent / NSPanel flottant
```

Tout le traitement s’effectue localement sur votre Mac ; aucun message n’est envoyé vers l’extérieur.

## Prérequis et autorisations

| Élément | Détails |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| Architecture | Universal (`arm64` + `x86_64`) |
| Type | Utilitaire de barre des menus (sans icône dans le Dock) |
| Accès complet au disque | **Requis** — lecture seule de `~/Library/Messages/chat.db` et Apple Mail |
| Accessibilité | **Optionnel** — uniquement pour le collage, la saisie directe ou la touche Entrée |

> [!IMPORTANT]
> Après une mise à niveau majeure vers macOS 26 / 27 ou un changement de signature, supprimez puis rajoutez Sesame dans **Réglages Système → Confidentialité et sécurité → Accès complet au disque** si une erreur d’autorisation apparaît.

> [!TIP]
> Si vous masquez l’icône de la barre des menus, relancez Sesame depuis le Finder ou Spotlight pour la restaurer et ouvrir les Réglages.

## Installation

> [!NOTE]
> Aucune version publique n’est encore disponible. Les DMG Universal signés et le Cask Homebrew (`slippinstudio/tap`) seront activés après configuration des certificats et clés Sparkle.

## Compiler et tester depuis les sources

```bash
git clone https://github.com/slippinstudio/Sesame.git
cd Sesame

swift test
xcodebuild -project Sesame.xcodeproj -scheme Sesame -configuration Debug build
xcodebuild build \
  -project Sesame.xcodeproj \
  -scheme Sesame \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData-Release \
  ARCHS="arm64 x86_64" \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""
```

## Documentation

| Document | Description |
|---|---|
| [Développement](development.md) | Compilation, tests, CI, publication et configuration Sparkle |
| [Nettoyage](development-cleanup.md) | Limites de nettoyage des artefacts |
| [État de configuration](setup-status.md) | Conformité aux standards macOS |
| [AGENTS.md](../AGENTS.md) | Carte du dépôt et limites techniques |
