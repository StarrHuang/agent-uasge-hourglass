<p align="center"><img src="assets/brand/app-icon.png" alt="Agent 沙漏-Usage & reset bar" width="112"></p>

# Agent 沙漏-Usage & reset bar

macOS 메뉴 막대에서 Codex 할당량, 로컬 토큰 활동, Codex·Antigravity·Claude Code 구독 사용량을 확인하는 네이티브 앱입니다. 현재 수치, 최근 소비량, 초기화 시각과 함께 지난 7일의 시간대별 기록을 바탕으로 각 구독의 사용량을 예측합니다. Mac 현지 시간 22:00에 알림을 보내는 저녁 리포트도 선택적으로 설정할 수 있습니다.

메뉴 막대를 열면 **Codex usage 사용 추이**를 확인할 수 있습니다. 카운트다운에는 주간 초기화, 시간이 공지된 **Tibo reset**, 적립한 초기화 카드의 만료 시각 중 가장 가까운 시점이 표시됩니다. 카드는 직접 사용해야 합니다.

**[English](README.md) · [简体中文](README.zh-CN.md) · [日本語](README.ja.md) · 한국어** · [macOS 다운로드](https://github.com/StarrHuang/agent-hourglass/releases/latest) · [설치 및 업데이트](docs/deployment.md)

macOS 14 이상이 필요합니다. 유니버설 빌드는 Apple Silicon과 Intel Mac을 지원합니다. Codex 기능을 사용하려면 Codex CLI를 설치하고 로그인해야 합니다. Antigravity 수치를 읽으려면 데스크톱 앱을 열고 로그인해야 합니다. Claude Code 수치는 선택 사항이며 앱의 구독 화면에서 상태 표시줄을 연결할 수 있습니다.

## 사용량과 예측

- **Codex 할당량:** 이 Mac에서 로그인한 Codex 계정이 반환한 사용량 창을 표시하고 최신, 오래됨, 사용 불가 상태를 구분합니다.
- **Antigravity:** 로그인된 Antigravity 데스크톱 앱이 반환한 모델 그룹 공유 할당량을 표시합니다. 모델별 토큰 합계가 아닙니다.
- **Claude Code:** 기존 상태 표시줄을 선택적으로 연결해 보고된 구독 사용량 창을 표시합니다. 연결을 설정해도 기존 상태 표시줄 내용은 보존됩니다.
- **7일 예측:** 지난 7일간 현지 시간대별 실제 소비량으로 각 구독 초기화 시점까지의 사용량을 추정합니다. 관측값이 부족하거나 없으면 알 수 없음으로 표시합니다.
- **22:00 저녁 리포트:** macOS 현지 시간으로 알림을 선택적으로 예약할 수 있습니다. 다음 알림에는 최신으로 확인된 수치가 사용됩니다.
- **로컬 Codex 토큰 활동:** 기록된 세션 사용량을 시간 및 모델별로 확인합니다. 토큰 활동은 구독 할당량과 별도이며 여러 계정이나 공급자의 기록을 포함할 수 있습니다.
- **초기화 레이더:** [codex-reset.com](https://codex-reset.com/)의 공개 임시 초기화 신호를 확인합니다. 공개 신호는 개인 할당량을 바꾸거나 계정 반영을 증명하지 않습니다.

## 설치 및 업데이트

공개 저장소를 복제해 설치할 수 있습니다(GitHub CLI 로그인 불필요).

```sh
git clone https://github.com/StarrHuang/agent-hourglass.git
cd agent-hourglass
./scripts/install.sh
```

기존 복제본을 업데이트할 때는 앱을 종료한 뒤 `git pull --ff-only`를 실행하고 이어서 `./scripts/install.sh`를 실행하세요. [GitHub Releases](https://github.com/StarrHuang/agent-hourglass/releases/latest)에서 `AgentHourglass-macOS-universal.zip`과 `SHA256SUMS`를 내려받아 설치 프로그램에 압축 파일을 지정할 수도 있습니다. 자세한 옵션은 [배포 안내](docs/deployment.md)를 참조하세요.

## 데이터 및 개인정보

할당량 관측값과 구독 예측 기록은 이 Mac에 저장됩니다. 개인 할당량 기록이나 대화 내용은 업로드하지 않습니다. Codex 토큰 요약은 로컬 세션 사용량 메타데이터를 이용하며 대화 텍스트는 읽지 않습니다. 공개 초기화 레이더 요청에는 개인 할당량이나 계정 정보가 포함되지 않습니다. 업데이트 후에도 로컬 파일과 기존 로그인 상태는 유지됩니다.

## 크레딧 및 독립성

Agent 沙漏-Usage & reset bar는 독립 커뮤니티 프로젝트이며 OpenAI, Google, Anthropic, Tibo 또는 codex-reset.com과 제휴하거나 공식 승인을 받은 제품이 아닙니다.

- 공개 초기화 레이더와 타임라인은 [codex-reset.com](https://codex-reset.com/)에서 제공합니다.
- 간결한 할당량 카드 표현은 Tokei에서 영감을 얻었습니다. Tokei 소스 코드나 아트워크는 포함하지 않습니다.
- [CodexBar](https://github.com/steipete/CodexBar)의 기간별 사용 속도 비교와 제품 아이디어를 참고했으며, 구현은 독립적으로 작성했습니다.
