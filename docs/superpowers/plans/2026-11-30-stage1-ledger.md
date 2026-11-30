# 1단계 ledger

세션이 바뀌면 계획(`2026-11-30-think-todo-stage1.md`), 계약(`docs/sync-contract.md`), 이 파일만 읽고 이어간다. 확정된 사실은 생기는 즉시 여기에 적는다.

## 현재 상태

- 2026-11-30: 사용자가 계획을 승인했다. P0 완료(저장소, xcodegen, 사전 조건 확인). **다음: 묶음 1 (서버 S1→S3 ∥ 코어 C1→C5 ∥ 조사 M1).**

## 사용자 결정 (2026-11-30)

- 실행 방식: 메인 세션(Fable)이 총괄, 서브에이전트에 분배. Orca는 쓰지 않는다.
- git: 커밋은 총괄만 한다. 서브에이전트는 커밋·브랜치 변경 금지.
- 배포: 1단계에서 클라우드 VM까지 간다(Oracle Cloud Always Free 1순위). 계정 생성과 VM 만들기는 사용자가 한다.
- Apple 개발자 계정: 무료(Personal Team). 실기기 빌드는 짧게 만료되므로 주기적으로 다시 설치한다. 데이터는 서버에 있으므로 재설치해도 복구된다.
- 설계에 대한 추가 수정 사항 없음("수정할 게 있어"는 해결됨).
- AI 활용·오케스트레이션 방식은 `ai-workflow.md`에, 제품 결정은 `thoughts.md`에 기록한다.

## 환경 (2026-11-30 확인)

- Xcode 26.4.1. 모든 Swift/Xcode 명령에 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` 필요.
- **iOS 시뮬레이터 런타임이 설치돼 있지 않다**(`xcrun simctl list runtimes`가 비어 있음). 코어·서버 작업에는 영향 없음. 앱 작업(A1) 전에 사용자가 Xcode > Settings > Components에서 iOS 플랫폼을 설치해야 한다. 그 전까지 앱 빌드 확인은 macOS 대상만 가능.
- Docker 데몬 켜짐(서버 29.4.0), Compose v5.1.2.
- xcodegen 2.49.0 설치됨(`/opt/homebrew`).
- Java 21, mvn, python3 3.14, node 있음. gradle 없음.
- Spring Boot: start.spring.io 기본값 4.2.0 (S1에서 이 버전으로 시작. Java 21 지원).
- `~/.claude/hooks/deny-secret-reads.sh`가 명령에 `.env` 문자열이 들어간 Bash 호출을 막는다. `.env.example`류 파일은 Write 도구로 만들고, Bash 명령에는 그 문자열을 쓰지 않는다.
- 사용자가 설치했다는 플러그인(swift-lsp, Java Backend Skills, SwiftUI guidance for macOS, docker-skills)은 2026-11-30 세션의 스킬 목록에 보이지 않았음. 새 세션에서 보이면 작업 브리프에 넣는다.

## 미결

| 언제 필요 | 내용                                                                               | 상태 |
| --------- | ---------------------------------------------------------------------------------- | ---- |
| A1 전     | iOS 플랫폼(시뮬레이터) 설치 — 사용자                                               | 대기 |
| A1        | 무료 계정에서 App Group·위젯 확장이 되는지 실제 빌드로 확인. 안 되면 총괄에게 보고 | 대기 |
| A1        | macOS에서의 앱 그룹 id 형식과 위젯 공유 저장소 경로                                | 대기 |
| S4        | 클라우드 계정·VM·도메인 — 사용자와 함께. 배포 시점에 무료 조건 재확인              | 대기 |
| M2        | 추출 스크립트는 사용자가 직접 실행(todo mate 비밀번호 입력)                        | 대기 |

## 작업 상태

| 작업 | 상태 | 메모                                            |
| ---- | ---- | ----------------------------------------------- |
| P0   | 완료 | 첫 커밋. `.xcodeproj`는 생성물이라 git에서 제외 |
| S1   | 대기 |                                                 |
| C1   | 대기 |                                                 |
| M1   | 대기 |                                                 |
