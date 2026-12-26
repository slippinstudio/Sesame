<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>Eine native macOS-Menüleisten-App, die Bestätigungscodes aus Nachrichten und Apple Mail erkennt und unauffällig einfügt.</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <strong>Deutsch</strong> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame läuft leise in Ihrer Menüleiste, überwacht eingehende SMS/iMessage-Änderungen sowie Apple-Mail-`.emlx`-Dateien über stromsparende `FSEvents` und extrahiert Codes vollständig lokal. Es ergänzt die System-Autofill-Funktion dort, wo sie fehlt—etwa in Drittanbieter-Browsern, Electron-Apps, Terminals und Remote-Desktops.

## Funktionen

- **Stromsparende Überwachung**: CoreServices `FSEvents` für `~/Library/Messages` (`chat.db`, `chat.db-wal`, `chat.db-shm`) und Apple Mail mit schreibgeschütztem SQLite3 ohne Polling-Prozesse.
- **Moderne macOS-Dekodierung**: Liest `message.text` und dekodiert bei leerem Text automatisch `attributedBody` (`streamtyped` und keyed archive).
- **Störungsresistente Extraktion**: Maskiert URLs, E-Mail-Adressen, Datumsangaben, Uhrzeiten, Telefonnummern und lange Nummern vor der Distanzbewertung.
- **Vollständiges Mail-Parsing**: Unterstützt `.emlx`, multipart, `quoted-printable`, `base64`, MIME-Header, reine HTML-E-Mails und einen eigenen Mail-Ordner.
- **Nicht-aktivierendes Fenster**: Natives AppKit `NSPanel`, das dem aktiven Bildschirm folgt und in Vollbild-Spaces ohne Fokusverlust funktioniert.
- **Flexible Automatisierung**: Automatisches Kopieren, Einfügen, direkte Unicode-Eingabe, Zwischenablage-Wiederherstellung, Return-Taste, Absenderlisten und ignorierte Apps.
- **Aufgeräumte Menüleiste & Einstellungen**: `checkmark.message` SF Symbol ohne `toolTip` (verhindert hängende Tooltips). Einstellungsfenster mit fünf Tabs: Allgemein, Regeln (inkl. Live-Test), Berechtigungen, Verlauf und Über.
- **Acht Sprachen**: Englisch, Vereinfachtes/Traditionelles Chinesisch, Japanisch, Koreanisch, Deutsch, Französisch und Spanisch.
- **Update-fähig**: Sparkle 2.10.0 integriert (Signaturprüfung erzwungen; in Debug- und unkonfigurierten Builds deaktiviert).

## Funktionsweise

```text
Nachrichten (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents (Debounce)
                │
                ▼
  Read-only SQLite3 / MIME- & HTML-Parser
                │
                ▼
  VerificationCodeParser (Maskierung + Distanz)
                │
                ▼
  Zwischenablage / CGEvent / Schwebendes NSPanel
```

Alle Schritte laufen vollständig lokal auf Ihrem Mac; Nachrichten werden niemals hochgeladen.

## Voraussetzungen & Berechtigungen

| Punkt | Details |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| Architektur | Universal (`arm64` + `x86_64`) |
| App-Typ | Menüleisten-App (kein Dock-Symbol) |
| Festplattenvollzugriff | **Erforderlich** — Lesezugriff auf `~/Library/Messages/chat.db` und Apple Mail |
| Bedienungshilfen | **Optional** — nur für automatisches Einfügen, Direkteingabe oder Return |

> [!IMPORTANT]
> Nach einem Upgrade auf macOS 26 / 27 oder einer Signaturänderung sollte Sesame unter **Systemeinstellungen → Datenschutz & Sicherheit → Festplattenvollzugriff** entfernt und erneut hinzugefügt werden, falls Lesefehler auftreten.

> [!TIP]
> Wenn das Menüleisten-Symbol ausgeblendet ist, starten Sie Sesame erneut über Finder oder Spotlight, um es wiederherzustellen und die Einstellungen zu öffnen.

## Installation

> [!NOTE]
> Es gibt noch kein öffentliches Release. Signierte Universal-DMGs und der Homebrew Cask (`slippinstudio/tap`) folgen nach Einrichtung der Signatur- und Sparkle-Schlüssel.

## Aus dem Quellcode bauen & testen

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

## Dokumentation

| Dokument | Beschreibung |
|---|---|
| [Entwicklung](development.md) | Build, Tests, CI, Release-Pipeline und Sparkle-Konfiguration |
| [Bereinigung](development-cleanup.md) | Sichere Grenzen für Build-Artefakte |
| [Setup-Status](setup-status.md) | Abgleich mit den macOS-App-Standards |
| [AGENTS.md](../AGENTS.md) | Repository-Übersicht und Grenzen |
