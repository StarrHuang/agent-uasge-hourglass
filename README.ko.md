# Agent uasge Hourglass

[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

## 다음 초기화까지 남은 한도가 충분할까요?

Mac 메뉴 막대에서 Codex, Claude Code, Antigravity의 남은 한도를 비교하고 어떤 한도가 먼저 초기화되는지 확인하세요.

![샘플 데이터를 사용한 대시보드와 메뉴 막대](assets/preview/ko.jpg)

## macOS 14 이상에 설치

```sh
curl -fsSL https://raw.githubusercontent.com/StarrHuang/agent-uasge-hourglass/installer-v2/scripts/install.sh | bash
```

설치 프로그램이 다운로드를 검증하고 실행 중인 이전 버전을 종료한 뒤 같은 위치에서 교체합니다. 처음 설치할 때는 사용자 응용 프로그램 폴더를 사용합니다. 배포판은 임시 서명을 사용하며 Apple 공증을 받지 않았습니다.

[다운로드](https://github.com/StarrHuang/agent-uasge-hourglass/releases/latest) · [설치, 업데이트 및 소스 빌드](docs/deployment.md) · [라이선스 Apache-2.0](LICENSE)

<details>
<summary>Homebrew</summary>

```sh
brew tap StarrHuang/agent-uasge-hourglass https://github.com/StarrHuang/agent-uasge-hourglass.git
brew install --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

Homebrew로 설치한 앱을 업데이트하려면 다음 명령을 실행하세요.

```sh
brew update && brew upgrade --cask StarrHuang/agent-uasge-hourglass/agent-uasge-hourglass
```

</details>

## 메뉴 막대에서 확인할 수 있는 정보

- 구독별 잔여 한도와 초기화까지 남은 시간을 비교하세요. 서비스를 선택하면 기록된 한도 변화 그래프가 열립니다.
- 지난 7일 동안 현지 시간대별로 기록한 사용량을 바탕으로 초기화 시점의 잔여 한도를 예측합니다. 기록이 부족하면 알 수 없음으로 표시합니다.
- 원하면 매일 현지 시각 22:00에 한도 보고서를 받을 수 있습니다. Codex에서는 시각이 공지된 Tibo 임시 초기화와 저장된 초기화 카드의 만료일도 표시합니다. 자동 교환은 선택 기능이며 기본적으로 꺼져 있고 카드 패널에서 켤 수 있습니다. 로그인된 Codex CLI를 지원하며 앱이 실행 중이고 Mac이 깨어 있을 때 카드 유효 기간의 마지막 10분 동안 서버 조건을 충족하는 카드만 교환을 시도합니다. 서버가 교환을 거부할 수 있습니다.
- 개인 사용 기록은 Mac에 저장합니다. 공개 초기화 신호는 codex-reset.com에서, 새 버전 정보는 GitHub에서 가져옵니다.

## 구독 연결

Codex CLI에 로그인하면 시간 및 모델별 토큰 수를 볼 수 있습니다. Claude Code는 제공업체 화면에서 상태 표시줄을 연결하세요. Antigravity는 공식 CLI에 로그인하고 `agy usage --json`을 확인하세요. Google 서명을 확인한 뒤 모델 그룹별 주간 및 5시간 한도를 읽습니다. CLI가 없으면 일부 이전 데스크톱 버전을 지원합니다.

초기화 전 Gemini 한도가 많이 남을 경우 예상 잔량을 표시합니다. 기록이 부족하면 현재 잔량만 표시합니다. **Antigravity**에서 유휴 CLI 대화를 선택하고 확인하면 해당 대화에 검토를 한 번 요청합니다. 계획 모드를 사용하고 추가 AI 크레딧은 끕니다. 화면만 열면 요청이 전송되지 않으며 Codex 대화도 전달하지 않습니다.

## 크레딧 및 독립성

Agent uasge Hourglass는 독립 커뮤니티 프로젝트이며 OpenAI, Google, Anthropic, Tibo 또는 codex-reset.com과 제휴하거나 공식 승인을 받은 제품이 아닙니다.

- 공개 초기화 레이더와 타임라인은 [codex-reset.com](https://codex-reset.com/)에서 제공합니다.
- 간결한 할당량 카드 표현은 Tokei에서 영감을 얻었습니다. Tokei 소스 코드나 아트워크는 포함하지 않습니다.
- [CodexBar](https://github.com/steipete/CodexBar)의 기간별 사용 속도 비교와 제품 아이디어를 참고했으며, 구현은 독립적으로 작성했습니다.
