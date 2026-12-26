<div align="center">
  <img src="images/readme/app-icon.png" width="160" height="160" alt="Sesame app icon">
  <h1>Sesame</h1>
  <p>메시지와 Apple Mail에서 인증 코드를 자동으로 감지해 작업 흐름을 방해하지 않고 복사하거나 입력해 주는 네이티브 macOS 메뉴 막대 앱.</p>
  <p>
    <a href="../README.md">English</a> ·
    <a href="README.zh-CN.md">简体中文</a> ·
    <a href="README.zh-TW.md">繁體中文</a> ·
    <a href="README.ja.md">日本語</a> ·
    <strong>한국어</strong> ·
    <a href="README.de.md">Deutsch</a> ·
    <a href="README.fr.md">Français</a> ·
    <a href="README.es.md">Español</a>
  </p>
</div>

Sesame는 메뉴 막대에서 조용히 동작하며 저전력 macOS `FSEvents`로 메시지와 Apple Mail `.emlx` 파일을 감시하고 모든 인증 코드 추출을 로컬에서 처리합니다. 서드파티 브라우저, Electron 앱, 터미널, 원격 데스크톱 등 시스템 기본 자동 완성이 동작하지 않는 환경을 보완합니다.

## 주요 기능

- **저전력 네이티브 모니터링**: CoreServices `FSEvents`로 `~/Library/Messages`(`chat.db`, `chat.db-wal`, `chat.db-shm`)와 Apple Mail을 감시하며 내장 읽기 전용 SQLite3를 사용합니다.
- **최신 macOS 메시지 디코딩**: `message.text`가 비어 있는 경우 `attributedBody`(`streamtyped` 및 keyed archive)를 자동으로 디코딩합니다.
- **오탐 방지 추출 로직**: URL, 이메일, 날짜, 시간, 전화번호, 긴 숫자 ID를 마스킹한 뒤 키워드 거리 기준으로 최적의 코드를 선택합니다.
- **완벽한 Apple Mail 파싱**: `.emlx`, multipart, `quoted-printable`, `base64`, MIME 헤더, HTML 전용 이메일 및 사용자 지정 메일 폴더를 지원합니다.
- **비활성 플로팅 창**: AppKit `NSPanel`을 사용해 입력 포커스를 빼앗지 않으며 다중 모니터와 전체 화면 Space에서 동작합니다.
- **유연한 자동화**: 자동 복사, 자동 붙여넣기, 직접 Unicode 키 입력, 클립보드 복원, 자동 Enter, 발신자 허용/차단 목록, 무시할 앱 Bundle ID를 제공합니다.
- **깔끔한 메뉴 막대와 설정 창**: `checkmark.message` SF 심볼을 사용하며 `toolTip`을 설정하지 않아 화면 중앙에 남는 툴팁 버그를 방지합니다. 설정 창은 일반, 규칙(실시간 테스트 포함), 권한, 기록, 정보의 5개 탭으로 구성됩니다.
- **8개 언어 지원**: 영어, 중국어 간체/번체, 일본어, 한국어, 독일어, 프랑스어, 스페인어를 지원합니다.
- **업데이트 구조 내장**: Sparkle 2.10.0 연동 완료(서명 검증 강제, Debug 및 키 미설정 빌드에서는 비활성화).

## 동작 방식

```text
메시지 (chat.db-wal) / Apple Mail (.emlx)
                │
                ▼
     CoreServices FSEvents (디바운스)
                │
                ▼
   읽기 전용 SQLite3 / MIME & HTML 파서
                │
                ▼
  VerificationCodeParser (노이즈 마스킹 + 거리)
                │
                ▼
   클립보드 / CGEvent 입력 / 플로팅 NSPanel
```

모든 파싱과 자동화는 로컬에서 실행되며 어떠한 메시지도 외부로 전송되지 않습니다.

## 요구 사항 및 권한

| 항목 | 내용 |
|---|---|
| macOS | macOS 14.0 (Sonoma) – macOS 27 |
| 아키텍처 | Universal (`arm64` + `x86_64`) |
| 앱 형태 | 메뉴 막대 유틸리티 (Dock 아이콘 없음) |
| 전체 디스크 접근 | **필수** — `~/Library/Messages/chat.db` 및 Apple Mail 읽기 전용 접근 |
| 손쉬운 사용 | **선택** — 자동 붙여넣기, 직접 입력, 자동 Enter, 클릭 입력 시 필요 |

> [!IMPORTANT]
> macOS 26 / 27 업그레이드 또는 서명 변경 후 읽기 권한 오류가 발생하면 **시스템 설정 → 개인정보 보호 및 보안 → 전체 디스크 접근**에서 Sesame를 제거 후 다시 추가하세요.

> [!TIP]
> 메뉴 막대 아이콘을 숨긴 경우 Finder 또는 Spotlight에서 Sesame를 다시 열면 아이콘이 복원되고 설정 창이 표시됩니다.

## 설치

> [!NOTE]
> 아직 공개 릴리스가 없습니다. 서명 인증서와 Sparkle Ed25519 키 설정이 완료되면 서명된 Universal DMG 및 Homebrew Cask(`slippinstudio/tap`)를 제공할 예정입니다.

## 소스에서 빌드 및 테스트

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

## 문서

| 문서 | 설명 |
|---|---|
| [개발 가이드](development.md) | 빌드, 테스트, CI, 릴리스 및 Sparkle 설정 |
| [개발 산출물 정리 규칙](development-cleanup.md) | 안전한 정리 범위와 경계 |
| [설정 상태](setup-status.md) | macOS 앱 표준 대비 정렬 현황 |
| [AGENTS.md](../AGENTS.md) | 저장소 구조 및 설계 경계 |
