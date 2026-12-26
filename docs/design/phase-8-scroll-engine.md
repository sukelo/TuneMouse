# Phase 8 — 스크롤 엔진 일원화 + 버튼 규칙 정리 + 테스트

상태: 검토 대기

> 목표: 스크롤을 "한 번 읽기 → 숫자만 계산 → 한 번 내보내기"로 바꾸고, 계산부에 자동 테스트를 붙인다.
> 관련: [SPEC.md](../../SPEC.md), 다음 단계: 이벤트 탭 전용 스레드 이전(Phase 9, 이 문서 범위 아님)

## 배경 — 측정된 결함 (커밋 3c560d9)

실제 소스를 따로 컴파일해 합성 휠 이벤트(`units: .line`)로 쟀다. 실제 마우스로는 재지 않았다.

| 결함 | 측정 |
|---|---|
| 방향 반전 | line 1 / point 10 / fixed 1.0 → line -1 / point **8** / fixed **1.0** (line만 반전) |
| 속도 2배 | point 10 → 32, fixed 1.0 → **4.0** (3배는 9.0) |
| 같은 버튼 재매핑 | 뒤에 추가되고 먼저 것이 발사됨 |
| 앱별 버튼 1개 추가 | 그 앱에서 글로벌 매핑이 전부 꺼짐 |

**원인(스크롤)**: `scrollWheelEventDeltaAxis1`을 쓰면 macOS가 point/fixedPt를 다시 계산해 덮어쓴다. 코드는 그 뒤에 point/fixed를 읽어 한 번 더 계산했다.
**확인된 해법**: 세 필드를 모두 먼저 읽고 line → point → fixed 순으로 쓰면 -1·2·3·0.5배가 모두 정확하다.

## 작업 규칙

- 이 worktree(`.claude/worktrees/phase-8`, 브랜치 `worktree-phase-8`) 안에서만 작업한다. 커밋은 한국어, push·merge 금지.
- **사용자가 지금 메인 체크아웃의 `dist/TuneMouse.app`을 쓰고 있다.** `scripts/run.sh` 실행 금지(`pkill`로 사용자 앱을 끈다). 앱을 띄우지 않는다. `defaults write/delete com.tunemouse.TuneMouse` 금지.
- 테스트는 실제 이벤트를 post하지 않는다(사용자 화면이 스크롤되거나 키가 눌린다). 출력은 클로저로 주입한다.
- `.github/workflows/build.yml` 수정 금지 — 변경안을 이 문서 «CI 변경안»에 적는다.
- CLAUDE.md의 «변경 불가 제약»·«안전 설계»를 지킨다. 의존성 0 유지, 풀 Xcode 없이 빌드.

## 설계

### 1. 스크롤 엔진

- `Scroll/ScrollDelta.swift` — 축 2개 × (line, point, fixed)를 담는 값 타입. `init(event)`는 여섯 필드를 모두 읽고, `write(to:)`는 축마다 line → point → fixed 순으로 쓴다. **CGEvent 스크롤 필드를 아는 코드는 여기 하나뿐이다**(디버그 로그의 입력 표시는 이 타입을 쓴다). 쓰기 순서의 이유를 주석으로 남긴다.
- `Scroll/ScrollEngine.swift` — CGEvent를 모르는 순수 계산. 상태는 정수 line 반올림 잔차뿐. `mutating func process(_ delta, config) -> ScrollOutput`, `mutating func reset()`.

`ScrollOutput`: `passThrough`(원본 그대로) / `rewrite(ScrollDelta)` / `emit(vertical:horizontal:)` 픽셀 즉시 합성 / `animate(vertical:horizontal:fraction:)` 픽셀을 애니메이터로.

계산 순서:

1. `passthrough`이거나 바꿀 것이 없는 설정이면 `passThrough`.
2. 방향 반전: 해당 축의 세 값을 모두 부호 반전.
3. `smoothEnabled` 또는 `linearScroll`이고 어느 축이든 line이 0이 아니면 노치 경로:
   - 노치 수 = linear면 line의 부호(±1), 아니면 line 값.
   - smooth: `노치 × 속도 × smoothStep`을 **실수 그대로** `animate`. (지금은 정수로 깎여 느린 속도에서 노치가 사라지고 원본이 앱으로 새어 나간다.)
   - linear만: `노치 × 속도 × pixelsPerNotch`를 반올림해 `emit`. 0이 아닌 노치는 최소 1px. 기존 사용자의 한 칸 거리가 달라지면 안 되므로 잔차를 넣지 않는다.
4. 그 외: 세 값에 속도를 곱해 `rewrite`. line만 잔차 누적 반올림(방향이 바뀌면 잔차 폐기, 기존 동작 유지).

- `Scroll/ScrollProcessor.swift` — 이벤트에서 `ScrollDelta`를 읽고, 설정을 **이벤트당 한 번** 해석하고, 엔진 결과를 실행한다(rewrite는 원본 수정 후 통과, emit/animate는 원본 소비).
- 연속 픽셀 이벤트 합성은 한 함수로 모은다(지금 `ScrollAccelTransformer.postContinuous`와 `SmoothScrollAnimator.postScroll`이 같은 코드다). `IsContinuous=1`과 `SynthesizedEvent.mark`를 유지한다.
- `Transformers/Scroll*Transformer.swift`, `SmoothScrollTransformer.swift`는 삭제한다.

### 2. 파이프라인

- 스크롤과 버튼은 이벤트 종류가 겹치지 않으므로 체인이 필요 없다. `EventPipeline`은 `.scrollWheel` → `ScrollProcessor`, 그 외 → 버튼 리매핑으로 나누기만 한다. `EventTransformer` 프로토콜과 `isEnabled` 중복 조건은 삭제한다.
- 앱별 해석이 이벤트당 한 번이 되므로 `ProcessingContext`도 없앤다. 대신 `resolved(forBundleID: @autoclosure () -> String?)` 하나로 합치고, **`perApp`이 비어 있으면 인자를 평가하지 않는다**(커서-앱 조회는 WindowServer 동기 IPC — 이 단락 평가는 안전 요구사항이며 테스트로 고정한다).
- 스크롤은 커서 아래 앱, 버튼은 frontmost 앱 기준을 유지한다.
- `debugEventLogging`은 유지하되 입력값과 결정(`ScrollOutput`)을 한 줄로 남긴다.

### 3. "끄기"를 한 곳으로

- `EventProcessor`에 `reset()`을 추가하고 `EventPipeline.reset()`이 버튼 소비 상태·엔진 잔차·애니메이터를 모두 초기화한다.
- `EventTapController.uninstall()`이 이것을 부른다. 사용자가 끔·과부하 포기·종료가 모두 `uninstall()`을 지나므로 `AppDelegate`의 개별 reset 호출은 삭제한다. (지금은 과부하 경로에 정리가 빠져 있다.)

### 4. 버튼 매핑 규칙

- 같은 범위(글로벌 또는 같은 앱)에 같은 트리거를 추가하면 **교체**한다. 이 규칙은 뷰가 아니라 `ButtonMappings`의 메서드에 둔다.
- 앱별 매핑은 글로벌 전체를 대체하지 않고 **지정한 버튼만** 덮어쓴다. 찾는 순서: 앱(modifier 정확히 일치 → modifier 없음) → 글로벌(같은 순서).
- 찾기는 `ButtonMappings`의 순수 메서드로 두고 리매핑 처리기는 그 결과만 쓴다. 동작 발사는 클로저로 주입해 테스트한다.
- 앱별 추가 화면에 "여기서 지정한 버튼만 바뀌고 나머지는 글로벌을 따릅니다"라는 뜻의 짧은 안내를 넣는다.
- 좌/우 클릭 하드 가드(`minRemappableButton`)를 유지하고 테스트로 고정한다.
- `ClickKind`는 쓰이지 않으므로 삭제한다. 기존 저장본의 `clickKind` 키는 무시되어 그대로 읽혀야 한다.

### 5. 테스트

- `Package.swift`에 `TuneMouseTests`(swift-testing)를 추가한다.
- CommandLineTools만 있으면 `swift test`가 `no such module 'Testing'`으로 실패한다. 아래 옵션이면 돈다(측정함). `scripts/test.sh`가 CLT일 때만 이 옵션을 붙인다(풀 Xcode면 그냥 `swift test`):
  `F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib; swift test -Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L`
- 최소 범위: 위 결함 4건 각각, 방향×속도 조합을 **실제 CGEvent에 쓰고 다시 읽어** 확인, 느린 속도+부드러움에서 원본이 새지 않음, linear 거리(예: 54.03 × 2.545 → 138, 방향 반전 시 -138), 통과 앱, `perApp`이 비었을 때 조회 안 함, 버튼 down/up/drag 소비 짝, 버튼 0·1 통과, reset 후 잔여 없음, 구버전 저장본(`clickKind` 포함, 누락 키 포함) 디코드.
- 결함 테스트는 수정 전 동작에서 실제로 실패하는지 확인한다(수정을 잠시 되돌려 보고 «결과»에 적는다).

### 6. 문서·잔여

- `CLAUDE.md`: 아키텍처 절(변환기 체인 설명), `reset()` 연결 규칙(이제 `EventPipeline.reset()`), 빌드 절에 `scripts/test.sh`, 단계 목록에 Phase 8. 파일 수·줄 수는 갱신하지 말고 삭제한다(금방 낡는다).
- `SPEC.md`: 3절의 "맨 앞 앱(frontmost) 감지"를 7절과 맞춘다. 앱별 버튼의 덮어쓰기 규칙을 적는다.
- `README.md`: 테스트 실행법 한 줄. 앱별 버튼 설명이 새 규칙과 맞는지 확인.
- 옛 단계 기준 주석("Phase 1은…", "후속", "frontmost로 해석" 등)은 **건드리는 파일에서** 현재 사실에 맞게 고친다. `AppState.swift` 상단 주석도 포함한다.

## 범위 밖

전용 스레드, 가로·정밀 스크롤 같은 새 기능, 앱별 스크롤의 복사 방식(Phase 6 결정 유지), 부드러움의 느낌 튜닝.

## 완료 기준

- [x] `swift build -c debug`·`-c release` 경고 0, `scripts/test.sh` 전부 통과
- [x] `scripts/build.sh`가 이 worktree에서 번들을 만든다(실행은 하지 않는다)
- [x] 스크롤 필드 이름이 `ScrollDelta.swift`와 연속 이벤트 합성·분류 코드 밖에 없다(`rg scrollWheelEvent Sources`)
- [x] 삭제한 타입의 이름이 소스·현행 문서에 남아 있지 않다(과거 phase 문서는 그대로 둔다)
- [x] 이 문서의 «결과»·«CI 변경안»을 채우고 상태를 `검토 대기`로 바꿔 커밋

## CI 변경안

`.github/workflows/build.yml`의 «빌드 (release)» 다음에 테스트 단계를 넣는다(적용은 사람이 한다).

```yaml
      - name: 테스트
        run: ./scripts/test.sh
```

러너(`macos-latest`)는 풀 Xcode라 `test.sh`가 옵션 없이 `swift test`를 부른다. 이 경로는 이 맥에서 확인하지 못했다.

## 결과

### 바꾼 것

- `Scroll/`: `ScrollDelta`(필드 읽기·쓰기) / `ScrollEngine`(순수 계산) / `ScrollProcessor`(실행) / `ContinuousScroll`(픽셀 이벤트 합성) 추가. `SmoothScrollAnimator`는 픽셀 거리를 받고 출력을 주입받는다.
- `Transformers/`, `EventTransformer.swift`(`ProcessingContext`·`DebugLoggingTransformer` 포함), `ClickKind` 삭제.
- `EventPipeline`은 종류로 나누기만 하고, `reset()`은 `EventTapController.uninstall()` 한 곳에서 부른다.
- 버튼: `ButtonMappings.add`(교체) / `.mapping`(앱의 지정 버튼만 덮어쓰기). 앱별 추가 화면에 안내 문구.
- `Tests/TuneMouseTests`(35개), `scripts/test.sh`, `CLAUDE.md`·`SPEC.md`·`README.md` 갱신.

### 검증

- 전제 재확인: `CGEvent`에 line → point → fixed 순으로 쓰면 값 조합 441개가 모두 그대로 읽혔다. line을 쓰면 point/fixed가 재계산된다.
- `swift package clean` 뒤 `swift build -c debug`·`-c release`: 경고 0.
- `scripts/test.sh`: 35개 통과, 경고 0.
- `scripts/build.sh`: `dist/TuneMouse.app` 생성, `TuneMouse Dev`로 서명. 실행하지 않았다.
- `rg scrollWheelEvent Sources`: `ScrollDelta.swift`, `ContinuousScroll.swift`, `EventClassifier.swift`만 나온다.
- 결함이 테스트에 걸리는지: 옛 동작을 새 코드에 잠시 되살려 돌렸다(옛 커밋을 그대로 돌린 것은 아니다). 13개가 실패했고 복원 후 모두 통과했다.

| 되살린 동작 | 실패한 테스트 |
|---|---|
| 필드를 하나씩 읽고 쓰기 (반전 → `-1/8/1.0`, 2배 → point 32·fixed 4.0, 위 «배경»의 값과 같다) | `invertNegatesAllThreeFields`, `speedIsAppliedOnce`, `directionTimesSpeed`, `fractionalSpeedAccumulatesLineRemainder` |
| 속도를 정수 line으로 깎은 뒤 부드러움 | `slowSmoothScrollDoesNotLeakOriginal`, `smoothDistanceKeepsFraction` |
| 뒤에 추가 + 먼저 것 발사 | `remappingSameTriggerReplaces`, `replacingStaysWithinScope`, `storedDuplicatesFireTheNewest` |
| 앱 목록이 글로벌을 대체 | `appMappingOverridesOnlyItsButtons`, `lookupOrder` |
| `uninstall()`에 정리 없음 | `uninstallResetsProcessor`, `givingUpOnOverloadResetsProcessor` |

### 설계와 달라진 점

- `scripts/test.sh`에 `-disable-cross-import-overlays`를 더했다. CommandLineTools에는 `_Testing_Foundation`의 swiftmodule이 없어, 테스트 파일이 `Foundation`을 함께 import하면 빌드가 실패한다.
- `ButtonRemapTransformer`는 `ButtonRemapProcessor`로 이름을 바꿔 `Actions/`로 옮겼다.
- 설계에 없던 판단: 예전 저장본에 같은 트리거가 이미 겹쳐 있으면 **나중에 추가한 것**이 발사된다(전에는 먼저 것).
- 과부하 경로를 테스트하려고 `EventTapController.handle`의 `fileprivate`를 뗐다.
- 디버그 로그에는 앱을 실제로 조회한 경우 `app=`도 남긴다.

### 알아 둘 것

- **이 빌드에서 버튼 매핑을 저장한 뒤 이전 빌드로 되돌아가면 매핑이 비어 보인다.** 이전 빌드는 `clickKind` 키가 없으면 디코드에 실패한다(같은 모양의 타입으로 확인). 원본은 `buttonMappings.corrupted` 키에 남는다.
- 앱별 매핑이 글로벌을 덮어쓰기만 하므로, 특정 앱에서 글로벌 버튼 매핑을 **끄는** 방법은 없다(전에는 그 앱에 다른 버튼을 하나 지정하면 모두 꺼졌다).

### 확인하지 못한 것

- 실제 마우스로의 동작(탭 설치, 스크롤 방향·속도·부드러움 체감, 옆 버튼 발사)과 설정창의 안내 문구 표시. 앱을 띄우지 않았다.
- 풀 Xcode 환경(CI)에서의 테스트 실행.
