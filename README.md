# ChatGPT Usage Widget

ChatGPT Work와 Codex의 주간 사용량을 작게 띄워두는 Windows·macOS 위젯입니다. 평소에는 막대와 초기화까지 남은 시간만 보이고, 마우스를 올리면 사용 흐름 그래프가 열립니다.

일반 ChatGPT 대화 전체의 메시지 사용량을 집계하는 기능은 없습니다. Codex CLI에 로그인한 계정이 제공하는 주간 한도를 읽는 비공식 개인용 도구입니다.

![작은 표시 모드. 데모 데이터](docs/demo-compact.png)

![호버 그래프. 데모 데이터](docs/demo-hover.png)

위 이미지는 데모 데이터입니다.

## 다운로드하고 실행

현재 저장소에는 Windows·macOS 앱 소스와 패키징 스크립트가 올라와 있습니다. GitHub 실행 파일 배포는 아직 준비 중입니다. Windows 포터블 패키지와 macOS Universal 앱·DMG·ZIP은 개발 기기에서 빌드와 자체 검사를 통과했습니다. 두 기기에서 실제 계정 조회와 자동 실행을 확인했으며, 맥에서는 크기·위치 설정의 재실행 후 복원도 확인했습니다. 맥의 실제 마우스 드래그와 Control+스크롤 조작은 아직 직접 검증하지 못했습니다.

아래는 패키지를 빌드한 뒤 사용하는 방법입니다.

**Windows:** `Windows-Setup.exe`를 실행하면 시작 메뉴에 앱이 등록됩니다. 설치 과정에서 ChatGPT와 함께 자동 실행하도록 선택할 수 있습니다. 설치 없이 사용하려면 `Windows-Portable.zip` 전체를 풀고 `ChatGPTUsageWidget.exe`를 더블클릭하세요. Node.js는 포함되어 있습니다.

**macOS:** `macOS-Universal.dmg`를 열고 **ChatGPT Usage Widget.app**을 **Applications**로 드래그한 뒤 실행합니다. Apple Silicon·Intel 바이너리를 모두 포함하며 Node.js 설치는 필요하지 않습니다. 실행 후 메뉴 막대의 게이지 아이콘에서 로그인·새로고침·자동 시작을 관리합니다. 로그인 시 시작은 macOS 13 이상에서 설정할 수 있습니다.

두 버전 모두 로그인된 Codex 실행 파일이 필요합니다. 설치된 ChatGPT/Codex 앱과 CLI 경로를 자동으로 찾으며, 맥에서는 메뉴의 **ChatGPT 계정 로그인…**과 **Codex 실행 파일 선택…**을 사용할 수 있습니다.

패키징 스크립트는 상용 코드 서명 인증서를 사용하지 않습니다. 맥 앱은 로컬 서명을 적용하며 Apple 공증은 적용하지 않습니다. 처음 실행할 때 운영체제의 출처 확인이 필요할 수 있습니다. macOS 창 연결은 기본 창 정보와 일반 창 레이어를 사용하며, 실제 모니터·Spaces 조합에서는 추가 확인이 필요합니다.

## Windows 소스 직접 실행

Windows 10/11, Windows PowerShell 5.1 및 .NET Framework 4.8이 필요합니다. `node.exe`와 로그인된 `codex.exe`를 PATH에서 찾을 수 있어야 합니다.

1. 이 저장소를 내려받거나 복제합니다.
2. 터미널에서 `node --version`, `codex --version`을 확인하고 Codex에 로그인합니다.
3. ChatGPT/Codex 데스크톱 앱을 연 뒤 `Start-UsageWidget.vbs`를 더블클릭합니다.

VBScript 실행을 지원하지 않는 환경에서는 저장소 폴더에서 다음 명령을 사용하세요.

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File .\UsageWidget.ps1
```

별도 npm 패키지 설치나 API 키는 필요하지 않습니다.

## 앱과 함께 자동 실행

저장소 폴더에서 다음 명령을 한 번 실행합니다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Autostart.ps1
```

Windows 로그인 시 감지 프로그램이 조용히 실행됩니다. ChatGPT/Codex 창이 열리면 3초 이내에 위젯 실행을 시작하며, 위젯이 이미 있으면 중복 실행하지 않습니다. 위젯을 X로 닫으면 같은 앱 창에서는 다시 켜지 않으며, 앱 창을 새로 열 때 다시 실행합니다.

자동 실행을 해제하려면 같은 명령에 `-Uninstall`을 붙입니다. 감지 프로그램과 시작프로그램 바로가기를 제거하며 현재 열린 위젯은 유지합니다. 폴더를 옮겼다면 새 위치에서 설치 명령을 다시 실행하세요.

## 표시와 이동

- 기본 높이는 20px입니다(화면 배율 100% 기준). 배경 없이 텍스트와 막대만 표시합니다.
- 보라색 채움은 실제 사용량, 밝은 세로선은 현재 시점까지의 권장 누적 사용량입니다. 권장선은 주간 한도를 고르게 사용하는 기준입니다.
- 마우스를 올리면 배경이 있는 그래프가 열립니다. 호버 중에는 작은 막대를 숨깁니다.
- 막대나 상세 창의 제목을 드래그하면 앱 창 안에서 원하는 위치로 옮길 수 있습니다. 앱 창을 옮기거나 크기를 바꾸면 저장된 상대 위치를 따라갑니다.
- 작은 표시의 양쪽 끝을 드래그하거나 **Ctrl+마우스 휠**을 사용하면 막대 길이가 바뀝니다. 글자 크기와 높이 20px은 유지하며, 늘어난 너비는 막대에 배분합니다. 최소 크기는 **240×20px**, 최대 너비는 640px입니다(화면 배율 100% 기준). 맥에서는 Control 키를 사용합니다. 조절 영역 위에서는 호버 그래프를 열지 않습니다.
- 상세 창 오른쪽 아래 모서리는 글자 크기를 유지하면서 그래프 영역을 조절합니다. 상세 창 최소 크기는 **420×292px**이며, 너비 변경은 작은 표시의 막대 길이에도 반영됩니다. 화면 공간이 부족하면 창 안에 맞춥니다.
- 우클릭 메뉴의 **막대 길이 → 최소 크기 (240×20)** 또는 기본·넓게 프리셋을 선택할 수 있습니다. 왼쪽·오른쪽·위·아래 정렬과 **크기와 위치 초기화**도 지원합니다. 맥에서는 메뉴 막대의 **크기와 위치**에서도 설정합니다. 크기와 위치는 다음 실행 때도 유지합니다.
- 호버 그래프는 가장 가까운 창 가장자리에서 안쪽으로 열립니다. 공간이 부족하면 방향과 크기를 조정합니다. 다른 창이 앞에 오면 겹치는 부분만 가려집니다.

`Enter` 또는 `Space`로 그래프를 열고, `Esc`로 접을 수 있습니다. 그래프 오른쪽 위의 X는 위젯을 종료합니다.

## 그래프 기준

현재선에는 관측한 사용률만 표시합니다. 관측을 시작하기 전의 사용 흐름은 임의로 만들지 않습니다.

비교할 지난 주기 기록이 충분하면 최근 최대 4주의 같은 경과 시점 평균을 표시합니다. 주기 시작과 끝이 관측됐고 큰 사용률 감소가 없는 주기만 비교에 포함합니다. 기록이 부족한 동안은 **균등 기준**과 **평소 기록 수집 중**을 표시합니다. 균등 기준은 개인의 실제 평균과 구분합니다.

## 데이터

공식 [Codex App Server](https://learn.chatgpt.com/docs/app-server)의 `account/rateLimits/read`를 1분마다 호출합니다. AI 작업이나 대화를 시작하지 않습니다.

실행하면 다음 파일이 로컬에 생깁니다. 모두 Git에서 제외합니다.

- `usage-state.json`: 최근 한도와 그래프 데이터
- `usage-history.json`: 최근 최대 8주의 사용률 관측값
- `widget-settings.json`: 붙일 가장자리와 상대 위치
- `autostart-paths.json`: 자동 실행 시 사용할 로컬 실행 파일 경로

Windows 배포 앱은 `%LOCALAPPDATA%\ChatGPTUsageWidget`, 맥 앱은 `~/Library/Application Support/ChatGPTUsageWidget`에 사용 기록을 저장합니다. Windows 소스를 직접 실행하는 기존 방식은 저장소 폴더에 기록을 유지합니다. 앱 배포 파일에는 개인 사용 기록을 포함하지 않습니다.

위젯은 인증 토큰이나 대화 내용을 이 폴더에 저장하지 않습니다. 기존 Codex 로그인 상태를 사용합니다. 계정이 주간 한도를 제공하지 않으면 표시할 수 없으며, CLI 버전에 따른 프로토콜 차이로 조정이 필요할 수 있습니다.

데스크톱 앱 업데이트로 실행 파일 경로가 바뀌면 새 설치 경로를 자동으로 찾습니다. 파일을 찾지 못하거나 연결이 끊기면 10초 뒤 다시 시도하며, 갱신 프로그램이 종료된 경우 위젯이 다시 실행합니다. 연결 중단 시 그래프는 ‘마지막 조회’로 표시합니다.

## 개발과 확인

Windows 런타임은 PowerShell/WPF와 Node.js 기본 모듈로 구성합니다. `WidgetPlacement.cs`는 위치 계산을, `usage-chart.cjs`는 관측 기록과 비교 기준 계산을 담당합니다. macOS 앱은 AppKit·Swift로 구현하며, 별도 Node.js 런타임을 사용하지 않습니다.

```powershell
npm test
npm run test:placement
npm run test:widget
```

그래프 기록·기준선 계산과 네 가장자리, 자유 위치, 창 이동/크기 변경, 작은 창, 모니터의 음수 좌표, 배율에 따른 배치를 검사합니다. Windows UI 검사에서는 양쪽 조절 손잡이, 최소 크기, 고정된 글자 크기와 높이, 막대 비율, 크기에 맞는 그래프 렌더링과 이전 배율 설정의 이관을 확인합니다. 실제 ChatGPT 창의 소유 관계와 125% 배율에서의 표시도 개발 중 확인했습니다. 모든 다중 모니터 조합을 실제 장비에서 검증한 것은 아닙니다.

### 실행 파일 만들기

Windows에서는 Node.js가 설치된 상태로 다음 명령을 실행합니다. 설치 프로그램까지 만들려면 Inno Setup 6을 설치하고 `-SkipInstaller`를 빼세요.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-windows.ps1 -SkipInstaller
```

macOS에서는 Xcode Command Line Tools를 설치한 뒤 저장소 폴더에서 실행합니다. macOS 12 이상용 Apple Silicon·Intel 통합 앱과 DMG·ZIP을 만듭니다.

```sh
bash scripts/build-macos.sh
```

결과 파일은 `dist` 폴더에 생깁니다. GitHub 자동 빌드 설정은 업로드 권한 확인이 남아 있어 현재 저장소에 포함하지 않았습니다.

macOS 앱을 Applications 폴더에 설치한 뒤 로그인 자동 실행을 명령줄에서 등록하거나 상태를 확인할 수 있습니다(macOS 13 이상). `requiresApproval`이면 시스템 설정에서 사용자가 승인해야 합니다.

```sh
"$HOME/Applications/ChatGPT Usage Widget.app/Contents/MacOS/ChatGPTUsageWidget" --register-login
"$HOME/Applications/ChatGPT Usage Widget.app/Contents/MacOS/ChatGPTUsageWidget" --login-status
```
