<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>Una aplicación nativa de la barra de menús de macOS que detecta códigos de verificación de Mensajes y Apple Mail y los introduce sin interrumpirte.</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <a href="README.ko.md">한국어</a> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.fr.md">Français</a> ·
    <strong>Español</strong>
  </p>
</div>

Sesame se ejecuta discretamente en la barra de menús, supervisa mensajes y archivos `.emlx` de Apple Mail con `FSEvents` de bajo consumo y extrae códigos completamente en local. Cubre escenarios donde el autorrelleno del sistema no llega, como navegadores de terceros, apps Electron, terminales y escritorios remotos.

## Características

- **Supervisión nativa de bajo consumo**: Usa CoreServices `FSEvents` sobre `~/Library/Messages` (`chat.db`, `chat.db-wal`, `chat.db-shm`) y Apple Mail con SQLite3 de solo lectura en proceso.
- **Decodificación moderna de macOS**: Lee `message.text` y decodifica `attributedBody` (`streamtyped` y archivo con claves) cuando `text` está vacío.
- **Extracción resistente al ruido**: Enmascara URL, correos, fechas, horas, teléfonos e identificadores numéricos largos antes de evaluar la distancia a las palabras clave.
- **Análisis completo de Apple Mail**: Admite `.emlx`, multipart, `quoted-printable`, `base64`, cabeceras MIME, HTML puro y carpeta de correo personalizada.
- **Panel flotante sin robo de foco**: `NSPanel` nativo de AppKit que sigue la pantalla activa y funciona en Spaces a pantalla completa.
- **Automatización flexible**: Copia y pegado automáticos, entrada directa Unicode, restauración del portapapeles, tecla Intro, listas de remitentes y aplicaciones ignoradas.
- **Barra de menús limpia y Ajustes**: Icono SF Symbol `checkmark.message` sin `toolTip` (evita tooltips flotantes huérfanos). Ventana con cinco pestañas: General, Reglas (con prueba en vivo), Permisos, Historial y Acerca de.
- **Ocho idiomas**: inglés, chino simplificado/tradicional, japonés, coreano, alemán, francés y español.
- **Listo para actualizaciones**: Sparkle 2.10.0 integrado (verificación de firma obligatoria; desactivado en Debug y compilaciones sin clave).

## Cómo funciona

```text
Mensajes (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents (agrupado)
                │
                ▼
  SQLite3 solo lectura / Parser MIME y HTML
                │
                ▼
  VerificationCodeParser (enmascarado + distancia)
                │
                ▼
  Portapapeles / CGEvent / NSPanel flotante
```

Todo el procesamiento ocurre localmente en tu Mac; el contenido nunca se envía a servidores externos.

## Requisitos y permisos

| Elemento | Detalles |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| Arquitectura | Universal (`arm64` + `x86_64`) |
| Tipo | Utilidad de barra de menús (sin icono en el Dock) |
| Acceso total al disco | **Obligatorio** — lectura de `~/Library/Messages/chat.db` y Apple Mail |
| Accesibilidad | **Opcional** — solo para pegado, entrada directa, Intro o clic para rellenar |

> [!IMPORTANT]
> Tras actualizar a macOS 26 / 27 o cambiar la firma de la aplicación, elimina y vuelve a añadir Sesame en **Ajustes del Sistema → Privacidad y seguridad → Acceso total al disco** si ves un error de autorización.

> [!TIP]
> Si ocultas el icono de la barra de menús, vuelve a abrir Sesame desde Finder o Spotlight para restaurarlo y abrir los Ajustes.

## Instalación

> [!NOTE]
> Todavía no hay una versión pública. Los DMG Universal firmados y el Cask de Homebrew (`slippinstudio/tap`) se habilitarán cuando se configuren los certificados y claves de Sparkle.

## Compilar y probar desde el código fuente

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

## Documentación

| Documento | Descripción |
|---|---|
| [Desarrollo](development.md) | Compilación, pruebas, CI, publicación y configuración de Sparkle |
| [Limpieza](development-cleanup.md) | Alcance seguro de limpieza de artefactos |
| [Estado de configuración](setup-status.md) | Alineación con los estándares de apps macOS |
| [AGENTS.md](../AGENTS.md) | Mapa del repositorio y límites de ingeniería |
