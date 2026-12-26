# Phase 9 — 이벤트 탭 전용 스레드

상태: 완료

> 목표: 설정창·메뉴 등 메인 스레드가 멈춰도 휠과 추가 버튼이 막히지 않게 한다.
> 관련: [phase-8-scroll-engine.md](phase-8-scroll-engine.md)(선행), [phase-1-event-tap.md](phase-1-event-tap.md) F6

## 배경

이벤트 탭 콜백, 애니메이터 타이머, 설정 UI, 패닉 키가 모두 메인 런루프에서 돈다. 메인이 멈추면 휠·추가 버튼 이벤트가 콜백을 기다리며 막히고, 탈출구인 패닉 키와 메뉴바도 함께 죽는다. (코드로 본 판단이며 실제 멈춤을 재현해 재지는 않았다. 좌/우 클릭과 커서 이동은 탭 대상이 아니다.)

## 작업 규칙

- 지정된 worktree 안에서만 작업한다. 커밋은 한국어, push·merge 금지.
- **사용자가 메인 체크아웃의 `dist/TuneMouse.app`을 쓰고 있다.** `scripts/run.sh` 실행·앱 실행·`defaults write/delete com.tunemouse.TuneMouse` 금지.
- 테스트는 실제 이벤트를 post하지 않고 실제 탭을 설치하지 않는다.
- `.github/workflows/build.yml` 수정 금지.

## 설계

### 1. 상태는 탭 스레드에 가둔다

- `EventTap/EventTapThread.swift` — 자체 CFRunLoop를 도는 스레드 하나(QoS `userInteractive`). `async(_ block: @escaping @Sendable () -> Void)`는 보낸 순서대로 실행한다. 런루프는 소스가 없어도 끝나지 않아야 하고, 시작 직후에 보낸 블록도 잃지 않아야 한다.
- 탭 포트, `EventPipeline`(엔진·애니메이터·버튼 소비 상태), `AppContextProvider`의 캐시와 frontmost 값은 **탭 스레드에서만** 읽고 쓴다. 자료마다 잠금을 두지 않는다.
- 메인 → 탭 스레드: 값 스냅샷(`ScrollSettings`, `ButtonMappings`, 녹화 중 여부, frontmost bundle id, 종료된 PID)을 `async`로 보낸다. 이 값들은 `Sendable`이어야 한다.
- 탭 스레드 → 메인: 상태 보고(`DispatchQueue.main.async`)만 한다.
- **메인은 탭 스레드를 동기로 기다리지 않는다**(`performAndWait` 류 금지 — 한쪽이 멈추면 둘 다 멈춘다). 예외 없음.
- `NSWorkspace` 알림은 메인에서 받아 탭 스레드로 넘긴다. `CGWindowListCopyWindowInfo`와 `NSRunningApplication(processIdentifier:)`는 탭 스레드에서 부른다.
- 애니메이터 타이머는 탭 스레드의 런루프에 건다.
- `@unchecked Sendable`은 스레드 격리를 책임지는 타입에만 쓰고 이유를 주석으로 남긴다. 격리된 진입점에는 탭 스레드인지 확인하는 단언(debug)을 둔다.

### 2. 끄기는 즉시여야 한다

- 잠금으로 보호한 `engaged` 플래그 하나를 둔다. 끄는 쪽(메인)은 플래그를 먼저 내리고 해제 작업을 `async`로 보낸다.
- 콜백은 맨 앞에서 플래그를 보고, 내려가 있으면 이벤트를 그대로 통과시킨다. 애니메이터의 tick도 같은 플래그를 보고 남은 거리를 버린다.
- 켜기 → 끄기 → 켜기를 빠르게 해도 마지막 의사대로 끝나야 한다(플래그와 명령 순서가 어긋나지 않게).

### 3. 상태 보고는 한 줄기

- 설치 성공·실패·해제·과부하 포기를 하나의 상태값으로 메인에 보고하고, `AppState.setTapActive`는 이것만 따른다. `AppDelegate`가 `isInstalled`를 직접 읽지 않는다.
- 3초 워치독은 메인에서 권한을 갱신하고 탭 스레드에 점검을 보낸다. 점검(재활성화, 미설치면 재설치, 과부하 포기 중이면 아무것도 안 함)은 탭 스레드에서 한다.
- 기존 과부하 백오프(10초 안에 5회)와 "사용자가 다시 켜면 해제" 규칙을 유지한다.

### 4. 메인이 멈추면 손을 뗀다

스레드를 나누면 메인이 멈춰도 탭은 계속 이벤트를 소비하는데, 그동안 패닉 키와 메뉴바는 죽어 있다. 탈출구가 없는 동안에는 가공하지 않는다.

- `EventTap/MainThreadMonitor.swift` — 콜백에서 이벤트가 올 때 마지막 응답이 3초보다 오래됐고 대기 중인 확인이 없으면 `DispatchQueue.main.async`로 확인을 보낸다. 보낸 확인이 5초 넘게 답이 없으면 "멈춤"이다.
- 멈춤으로 판정되면 `EventPipeline.reset()`을 한 번 하고 모든 이벤트를 원본대로 통과시킨다. 답이 오면 자동으로 가공을 재개한다. 전환은 양방향 모두 로그로 남긴다.
- 주기 타이머로 하지 않는 이유: 창 없는 앱의 타이머는 App Nap으로 늦어질 수 있어 멀쩡한데 멈춤으로 오판한다.
- 시계와 확인 전송은 주입해 테스트한다. 시계는 잠자기 동안 멈추는 단조 시계(`CACurrentMediaTime`)를 쓴다.
- 키보드는 여전히 구독하지 않는다(README의 약속).

### 5. 종료

- `applicationWillTerminate`는 플래그를 내리고 바로 끝낸다. 프로세스가 끝나면 OS가 탭을 정리한다.
- C 콜백에 넘기는 포인터의 수명 규칙(설치된 채 해제되면 안 됨)을 새 소유 구조에서도 지키고 주석으로 남긴다.

### 6. 잔여

- `ProcessResult.transformed`는 Phase 8 이후 만드는 곳이 없다 — 케이스와 `EventTapController`의 처리 분기를 삭제한다.

## 테스트

- 스레드: 보낸 순서대로 실행, 시작 직후 블록 유실 없음, **메인을 막아 둔 상태에서도** 탭 스레드의 블록과 타이머가 돈다.
- 모니터: 응답 정상, 5초 초과 시 멈춤, 응답 후 재개, 확인을 중복해서 보내지 않음, 긴 유휴 뒤 첫 이벤트에서 오판하지 않음.
- 끄기: 플래그가 내려간 뒤 처리기가 불리지 않음, 켜기/끄기 연타의 최종 상태.
- 애니메이터: 끈 뒤 추가 출력 없음.
- 빌드 타깃에 Thread Sanitizer를 켠 실행을 한 번 돌려 결과를 적는다(CLT에서 안 되면 그 출력을 적는다).

## 문서

- `CLAUDE.md` 아키텍처·안전 설계 절: 스레드 격리 규칙, 메인에서 동기 대기 금지, 멈춤 시 통과. 단계 목록에 Phase 9.
- `SPEC.md` 백로그의 전용 스레드 항목 완료 표시, `README.md` 안전장치에 "앱이 멈추면 원래 스크롤로 되돌림" 한 줄.
- 메인 런루프를 전제로 한 주석을 모두 고친다(`rg -n '메인 런루프|단일 스레드|메인 단일' Sources`).

## 완료 기준

- [x] `swift build -c debug`·`-c release` 경고 0, `scripts/test.sh` 전부 통과
- [x] `scripts/build.sh`가 worktree에서 번들을 만든다(실행은 하지 않는다)
- [x] 메인에서 탭 스레드를 동기로 기다리는 코드가 없다
- [x] «결과»를 채우고 상태를 `검토 대기`로 바꿔 커밋

## 결과

### 바꾼 것

| 파일 | 역할 |
|---|---|
| `EventTap/EventTapThread` | 탭 스레드(자체 런루프, 보낸 순서대로 실행) |
| `EventTap/EventTapService` | 메인 쪽 입구. 탭 스레드의 객체를 소유하고 명령·스냅샷을 보낸다 |
| `EventTap/EventTapController` | 탭 스레드 전용. 설치 정책·워치독·과부하·멈춤 통과·콜백 |
| `EventTap/SystemEventTap` | 실제 CGEvent 탭. 설치된 동안 컨트롤러를 +1로 붙잡는다 |
| `EventTap/EngageSwitch`, `EventTap/MainThreadMonitor` | 끄기 플래그, 메인 멈춤 판정 |
| `Pipeline/WorkspaceObserver` | 앱 전환·종료 알림을 메인에서 받아 넘긴다 |

`AppContextProvider`와 애니메이터는 탭 스레드에서만 돈다. `ProcessResult.transformed`를 삭제했고, `CLAUDE.md`·`SPEC.md`·`README.md`를 갱신했다.

### 검증

- `swift package clean` 뒤 `swift build -c debug`·`-c release`: 경고 0.
- `scripts/test.sh`: 53개 통과, 경고 0. 반복 40회 실패 0.
- `scripts/build.sh`: 번들 생성, `TuneMouse Dev`로 서명. 실행하지 않았다.
- `rg`로 확인: `Sources`에 `performAndWait`·`main.sync`·`.sync`·세마포어·`CFRunLoopGetMain`·`RunLoop.main.add`가 없고, 메인 런루프를 전제한 주석도 없다. (`StatusItemController`의 `receive(on: RunLoop.main)`은 메인 안의 UI 갱신이다.)
- 장치를 하나씩 망가뜨리고 테스트가 잡는지 확인했다(복원 후 전부 통과).

| 망가뜨린 것 | 실패한 테스트 |
|---|---|
| 콜백의 끄기 스위치 확인 제거 | `disengagedSwitchSkipsProcessorEvenBeforeRemoval` |
| 애니메이터 tick의 스위치 확인 제거 | `disengagedAnimatorDropsTheRemainder` |
| 스위치를 탭 스레드에서 늦게 내림 | `turningOffTakesEffectWithoutWaitingForTapThread` |
| 멈춤 통과 제거 | `stalledMainPassesThroughAndResetsOnce` |
| 확인을 이벤트마다 중복 전송 | `doesNotPingAgainWhileWaiting` |
| 애니메이터 타이머를 메인 런루프에 | `smoothScrollKeepsFlowingWhileMainIsBlocked` |

- `EventTapThread`만 따로 컴파일해 쟀다: 유휴 3초 동안 CPU 0.0001초.
- 스크립트 실행에서 `DispatchQueue.main.async`가 메뉴 트래킹·모달 런루프 모드에서도 실행됐다(실제 메뉴를 연 것은 아니다).

### Thread Sanitizer — 이 맥에서 안 된다

`scripts/test.sh --sanitize=thread`는 Apple 서명 실행기에 런타임을 넣지 못한다.

```
dyld: … libclang_rt.tsan_osx_dynamic.dylib' … not valid for use in process: Sanitizer load violates platform policy
error: Exited with unexpected signal code 6
```

직접 만든 실행기로 돌려도 런타임 초기화에서 죽고, `int main(){return 0;}`과 `print("hi")`를 `-sanitize=thread`로 컴파일한 것도 종료 코드 139다(macOS 26.7.3, Apple clang 17.0.0). 스택: `__tsan::InitializePlatform` → `dyld_shared_cache_iterate_text` → `wrap_dispatch_once` → `__tsan::SlotLock`. 그래서 **데이터 경합은 동적으로 검사하지 못했다.** 근거는 Swift 6 언어 모드의 정적 검사(`@unchecked Sendable` 타입은 제외)와 반복 실행뿐이다.

### 설계와 달라진 점

- 설계에 이름이 없던 파일 4개(`EventTapService`, `SystemEventTap`, `EngageSwitch`, `WorkspaceObserver`)를 두었다. `SystemEventTap`을 분리한 것은 실제 탭 없이 설치 정책을 테스트하려는 것이다.
- 끄기 스위치가 내려가 있으면 워치독 점검도 아무것도 하지 않는다.

### 실제 탭 확인 (검토 때 추가)

실제 소스로 만든 별도 프로그램에서 진짜 이벤트 탭을 설치해 쟀다. 없는 버튼(31번)과 합성 휠을 보내고, 뒤쪽에 둔 받이 탭이 새어 나온 이벤트를 삼켜 다른 앱에는 닿지 않게 했다.

| 상황 | 결과 |
|---|---|
| 켬: 버튼 / 휠 1칸 | 동작 발사·소비 / 138px 합성(54.03 × 2.545) |
| 끔 | 원본 통과, 발사 없음 |
| 다시 켬 | 다시 발사 |
| 메인을 막은 지 1초·4초 | 계속 발사(탭 스레드에서) |
| 메인을 막은 지 9초 | 원본 통과 |
| 메인 복귀 | 자동으로 다시 발사 |

### 확인하지 못한 것

- 실제 앱에서 메인이 멈췄을 때의 통과, 메뉴를 오래 열어 둔 동안이나 App Nap 상태에서 멈춤 오판이 없는지.
- CI(풀 Xcode)에서의 테스트 실행.

사람이 확인할 것: 새 빌드를 실행해 ① 휠·옆 버튼 동작 ② 패닉 키 끄고 켜기 ③ 메뉴를 10초 열어 둔 채 휠 — 설정이 계속 적용되는지 ④ 로그에 «메인 스레드 무응답»이 없는지.
