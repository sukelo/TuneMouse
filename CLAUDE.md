# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## 프로젝트 현황

TuneMouse는 Mac Mouse Fix 류의 macOS 마우스 향상 앱(메뉴바 앱)이다. **Phase 0~10 구현 완료** — `Sources/TuneMouse/`에서 세 축(스크롤 엔진/액션 매핑/앱별 오버라이드)이 모두 동작한다. `SPEC.md`(협의 정리)가 설계 단일 진실 공급원이고, `docs/design/phase-N-*.md`가 단계별 작업/완료 기준 기록이다. 결정/계획을 바꾸면 해당 문서도 갱신한다.

언어는 협의/문서 모두 한국어다. 커밋 메시지도 한국어로 작성한다.

## 기술 스택 / 빌드

- Swift 6 + SwiftUI(설정창) + AppKit(`NSStatusItem` 메뉴바). 빌드는 **SwiftPM** (`Package.swift`, `executableTarget`, `.macOS(.v14)`). 타깃 arm64.
- **중요**: **풀 Xcode 없이 CommandLineTools만으로 빌드되어야 한다**(개발 환경 제약). `xcodebuild`/Xcode 프로젝트 워크플로우를 가정하지 말 것. 빌드 검증은 `swift build`.
- 테스트는 `scripts/test.sh`(swift-testing). CommandLineTools에서는 맨 `swift test`가 `Testing` 모듈을 못 찾는다. 테스트는 이벤트를 **post하지 않는다** — 처리기의 출력 클로저에 기록용 클로저를 넣는다. **CI/CD는 쓰지 않는다(사용자 결정)** — 빌드와 테스트는 로컬에서 하므로 커밋하기 전에 직접 돌린다.
- 실행 파일은 SwiftPM 산출물을 `.app` 번들 구조(`TuneMouse.app/Contents/{MacOS,Resources}` + 주입된 Info.plist)로 수동 조립해야 동작한다. SwiftPM은 GUI 앱 번들을 자동 생성하지 않는다.
- 개발 루프: `scripts/build.sh`(빌드+번들 조립+self-signed 서명) → `scripts/run.sh`(기존 인스턴스 종료 후 `.app` 실행). 이 두 스크립트는 로컬 개발 도구이므로 직접 작성/수정해도 된다.

## 아키텍처 — 세 축(확장형)

설계 철학은 "처음부터 다 만들지 않고, 세 축을 확장형으로 깔아두고 쓰면서 하나씩 튜닝"이다. 새 기능은 이 세 축 중 하나에 끼워 넣는 형태로 설계한다.

1. **스크롤 엔진**(`Scroll/`) — 휠 이벤트를 한 번 읽고(`ScrollDelta`) → 숫자만 계산하고(`ScrollEngine`: 방향/속도/균일/부드러움) → 결과를 한 번 실행한다(`ScrollProcessor`). 계산은 CGEvent를 모르는 순수 로직이라 새 스크롤 동작은 `ScrollConfig` 값 + 엔진의 계산 단계로 넣는다. CGEvent의 스크롤 delta 필드는 `ScrollDelta`에서만 읽고 쓴다(line → point → fixed 순서를 지켜야 값이 덮어써지지 않는다).
2. **액션 매핑 엔진**(`Actions/`) — 트리거(버튼/클릭/홀드/드래그 + modifier) → 액션(단축키 발사/내비게이션/미션컨트롤 등). 지금 구현된 트리거는 버튼 클릭 + modifier. `KeystrokeEngine` 하나로 대부분 커버, 액션 종류는 확장형. 매핑의 교체·삭제·찾기 규칙은 `ButtonMappings`의 메서드에 있고, 매핑은 그 메서드로만 바꾼다.
3. **앱별 오버라이드 레이어**(`Pipeline/AppContextProvider.swift`, `Settings/AppScrollOverrideView.swift`) — bundle id로 규칙 resolve. 모드: 수정 / 통과(예외) / 커스텀. 위 두 축 모두 이 레이어로 앱별 조정 가능. 스크롤 오버라이드는 글로벌 설정을 통째로 대체하고, 버튼 매핑은 **지정한 버튼만** 덮어쓴다. 앱별 규칙은 `ScrollSettings`·`ButtonMappings`의 메서드로만 바꾼다(화면·메뉴바가 저장 구조를 직접 만지지 않게 `private(set)`). 스크롤 "끔"은 값(`ScrollConfig`)이 아니라 `offApps`에 따로 둔다 — 풀면 원래 설정(없으면 글로벌)으로 돌아간다.
   - **주의**: 이벤트 타입별로 resolve 기준이 다르다. 스크롤은 **커서 아래 창의 앱**(macOS가 휠 이벤트를 커서 위치로 라우팅하기 때문, `docs/design/phase-7-scroll-cursor-target.md` 참고), 버튼은 frontmost 앱(`NSWorkspace`) 기준. 새 축을 앱별 오버라이드에 연결할 땐 어느 기준이 맞는지 먼저 판단할 것.

설정 데이터 모델은 **글로벌 기본 + 앱별 override** 구조로 짜여 있다(`Settings/ScrollSettings.swift`, `Actions/ButtonMappingStore.swift`; 나중에 멀티 마우스 프로필도 같은 패턴으로 확장 가능). 저장은 `UserDefaults`(추후 JSON 가져오기/내보내기 예정)이고, 저장본을 읽는 규칙(없는 값은 기본값, 못 읽는 값은 그것만 버리고 원본 백업)은 `Support/SettingsStorage.swift`에만 있다.

이벤트 처리는 전용 스레드에서 돈다. `EventTap/SystemEventTap.swift`의 CoreGraphics `CGEvent` Tap이 전역 마우스 이벤트를 가로채 `EventTapController`(설치 정책·콜백)에 넘기고, `Pipeline/EventPipeline.swift`가 스크롤은 `ScrollProcessor`, 버튼은 `ButtonRemapProcessor`로 나눠 가공 후 재전송한다. 메인(UI)은 `EventTapService`를 통해서만 여기에 닿는다.

### 스레드 규칙 (위반 금지)

- 탭 포트·파이프라인(엔진/애니메이터/버튼 소비 상태)·`AppContextProvider`는 **탭 스레드에서만** 읽고 쓴다. 자료마다 잠금을 두지 말고, `EventTapService`가 값 스냅샷(`Sendable`)을 탭 스레드로 보낸다.
- **메인은 탭 스레드를 동기로 기다리지 않는다**(`performAndWait`·세마포어 대기 금지 — 한쪽이 멈추면 둘 다 멈춘다). 탭 스레드 → 메인은 `DispatchQueue.main.async` 보고만 한다.
- `@unchecked Sendable`은 스레드 격리를 책임지는 타입에만 쓰고 이유를 주석으로 남긴다.

## 변경 불가 제약 (위반 금지)

- **트랙패드 이벤트는 절대 건드리지 않는다.** 마우스 휠/버튼만 가공, 트랙패드 제스처는 OS 기본 통과.
- **접근성(Accessibility) 권한 필수** — `AXIsProcessTrusted()`로 확인, 미허용 시 안내 UI + 시스템 설정 딥링크(`x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility`).
- **App Store 배포 불가** — 전역 이벤트 탭은 샌드박스에서 차단. 직접 배포(공증 DMG)가 전제.
- **권한이 코드 서명 정체성에 묶인다** — 개인용 단계는 안정적 self-signed 인증서로 서명해 리빌드 시 권한 재허용을 막는다. ad-hoc(`-`) 서명은 리빌드마다 권한 재요청 위험.
- 메뉴바 전용 앱: `LSUIElement = true`, `.accessory` activation policy(Dock 미표시). Bundle ID `com.tunemouse.TuneMouse`.

## 안전 설계 (필수 동작)

이 앱은 전역 입력 핫패스에 있다. 아래는 "사용자 맥의 마우스를 먹통으로 만들지 않는다"는 약속이며, 기능 추가보다 우선한다.

- 이벤트 탭이 느리면 macOS가 자동 비활성화 → **재활성화 로직** 필요. 단 **무조건 즉시 재활성화 금지** — 콜백이 지속적으로 느리면 "멈춤 → 해제 → 재설치 → 멈춤"이 반복되어 시스템 전체 마우스가 얼어붙는다. 반복 시 포기하고 꺼진 채로 두는 백오프가 있다(`EventTapController.recentTimeouts`).
- **패닉 키**(전역 토글 단축키 ⌃⌥⌘M) + 메뉴바 토글로 언제든 전체 기능을 즉시 끌 수 있어야 한다. "끔"은 잔여 상태까지 즉시 중단을 뜻한다 — 처리기에 상태(소비한 버튼/잔차/타이머/애니메이터)를 새로 두면 `EventPipeline.reset()`에 반드시 연결할 것(사용자가 끔·과부하 포기는 `EventTapController.removeTap()`에서, 메인 멈춤은 콜백에서 이것을 부른다). 끄기는 잠금 플래그(`EngageSwitch`)를 먼저 내리므로, 타이머처럼 콜백 밖에서 출력하는 것은 이 플래그도 봐야 한다. 종료는 플래그만 내리고 탭 정리는 OS에 맡긴다.
- **메인이 멈추면 손을 뗀다** — 메인이 5초 넘게 응답하지 않으면(`MainThreadMonitor`) 패닉 키·메뉴바가 죽어 있으므로 모든 이벤트를 원본대로 통과시키고, 응답이 돌아오면 재개한다.
- **좌/우 클릭(버튼 0·1)은 절대 소비하지 않는다.** 소비되면 사용자가 우리 메뉴바조차 누를 수 없어 복구 수단이 사라진다. 이벤트 마스크에서 제외 + `ButtonRemapProcessor.minRemappableButton` 하드 가드, 이중으로 막혀 있다.
- **핫패스에서 비싼 조회 금지.** 커서-앱 조회는 WindowServer 동기 IPC다. `resolved(forBundleID:)`(스크롤)와 `ButtonMappings.mapping`(버튼)이 `bundleID`를 `@autoclosure`로 받아 앱별 규칙이 하나도 없으면(스크롤은 `perApp`·`offApps`가 모두 빔, 버튼은 `perApp`이 빔) 평가하지 않으므로, 오버라이드가 없으면 조회 자체가 일어나지 않는다. 이 구조를 깨지 말 것.
- 메뉴바 표시는 사용자의 의사(`isEnabled`)가 아니라 **탭 실동작 여부**(`isTapActive`)를 따른다. 동작하지 않는데 켜졌다고 표시하지 않는다.

## 항목을 더할 때

- **스크롤 옵션**: `ScrollConfig` 프로퍼티(기본값·숫자 범위는 여기만) → `init(from:)`에 `read` 한 줄 → `ScrollEngine`의 계산 → `ScrollConfigEditor` → 요약(`ScrollSettings.summary`). 테스트의 표본 둘에도 값을 넣는다.
- **버튼 동작**: `ActionType`에 케이스를 더하면 컴파일러가 알려 주는 곳(`ActionType.displayString`, `ButtonRemapProcessor.fire`) + 화면의 동작 고르기(`ButtonMappingView`).
- **저장되는 타입의 항목**: 기본값을 프로퍼티 선언에 주고 `read`로 읽는다. `CodingKeys`를 손으로 쓰지 않는다(컴파일러가 만들어야 저장에서 빠지지 않는다). `decode`로 읽는 필수 항목을 새로 만들면 옛 저장본의 그 항목이 버려진다.

읽기·표본·요약을 빠뜨리면 `SettingsStorageTests`가 실패한다. 계산과 편집기는 테스트가 알려 주지 않는다.

## 구현 순서 (전 단계 완료)

Phase 0(셋업: 실행되는 메뉴바 골격 + 권한 플로우 + 빌드 스크립트) → Phase 1(이벤트 탭 인프라) → Phase 2(스크롤 방향/속도) → Phase 3(버튼 리매핑) → Phase 4(부드러운 스크롤) → Phase 5(앱별 스크롤 오버라이드) → Phase 6(앱별 개별값 편집 UI) → Phase 7(스크롤 오버라이드 판단 기준을 frontmost → 커서 아래 앱으로 수정) → Phase 8(스크롤 엔진 일원화 + 버튼 규칙 정리 + 테스트) → Phase 9(이벤트 탭 전용 스레드) → Phase 10(설정 저장·앱별 규칙 정리). 기능 우선순위는 버튼 리매핑이 1순위였지만, **탭 동작을 빠르게 검증하기 위해 스크롤 방향/속도(Phase 2)를 먼저** 구현하는 순서를 택했다. 각 단계 세부는 `docs/design/phase-N-*.md` 참고. 다음 단계를 시작할 때는 이 목록에 이어서 Phase 11부터 문서를 추가한다.

## 라이선스

GPL-3.0-or-later. 외부 코드를 가져올 때는 라이선스 호환성을 먼저 확인하고, 출처를 주석과 커밋 메시지에 남긴다. 현재 이 저장소는 의존성 0개이며 전량 직접 작성된 코드다 — 그 상태를 유지한다.

## 금지 구역

배포/공증/릴리스 스크립트, `.env` 류 환경 파일은 에이전트가 직접 수정하지 않는다 — 변경안을 제안하고 사람이 적용한다. (`build.sh`/`run.sh`는 로컬 개발 도구라 예외.)
