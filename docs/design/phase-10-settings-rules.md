# Phase 10 — 설정 저장·앱별 규칙을 한 곳으로

상태: 완료

> 목표: 기능을 더할 때 ① 저장된 설정을 잃지 않고 ② 고칠 곳이 적고 ③ 빠뜨리면 테스트나 컴파일러가 알려 주게 한다.
> 관련: [SPEC.md](../../SPEC.md), 이전: [phase-9-tap-thread.md](phase-9-tap-thread.md), 앱별 스크롤 결정: [phase-5](phase-5-app-scroll-override.md)·[phase-6](phase-6-app-scroll-editor.md)

## 배경 — 측정한 것 (커밋 232e3a8)

실제 소스를 따로 컴파일해 쟀다. 설정 화면은 화면 밖 창에 띄워 그림으로 뽑고 단추를 눌렀다. 전역 이벤트는 보내지 않았다.

| 증상 | 측정 |
|---|---|
| **항목 하나를 못 읽으면 설정을 전부 잃는다** | 매핑 3개 중 1개가 모르는 동작이거나 키코드가 범위 밖 → 3개 모두 사라짐. 앱별에만 있어도 글로벌까지 사라짐. `perApp`·`global`·`modifiers` 키가 없어도, 스크롤 숫자 하나가 문자열이어도 같다 |
| **"이 앱에서 스크롤 끄기"를 풀면 옛 설정이 남는다** | 끄기 → 글로벌 속도 2→3 → 풀기: 그 앱만 속도 2로 남는다 |
| **새 스크롤 옵션을 빠뜨려도 조용하다** | 프로퍼티와 계산만 넣었더니 경고 0, 테스트 전부 통과, 저장 안 됨, 단독으로는 동작도 안 함 |
| **앱별 요약이 거짓말을 한다** | 글로벌이 반전+2.5배+균일인데 아무 가공도 없는 앱이 "기본과 동일"로 나온다. 글로벌과 완전히 같은 앱은 "방향 뒤집기·속도 2.5×…"로 나온다 |
| **녹화한 단축키가 목록에 안 보인다** | ⌘W를 매핑해도 "키스트로크". 동작 종류를 새로 더해도 컴파일러가 이 자리를 알려 주지 않는다 |
| **설정창을 닫아도 권한 확인이 계속 돈다** | 닫은 뒤 6초에 4번(1.5초마다). 워치독(3초)이 이미 같은 확인을 한다 |
| **설정창을 다시 열면 로그인 항목 상태가 옛것이다** | 첫 열기 1회, 닫았다 다시 열기 0회 읽음(`onAppear`는 처음 한 번만 온다) |
| **극단적인 휠 값이 쌓이면 앱이 죽는다** | line 32767이 200번 쌓이면 애니메이터의 `Int32(...)` 변환이 트랩. 실제 마우스로는 나오기 어려운 값이다 |
| 테스트가 지나가는 줄 | 전체 24.6%. 스크롤 계산과 탭 제어는 77~100%지만 **설정 저장(`SettingsStorage`)은 0%**. 커서 아래 앱 조회(5%), 실제 탭 설치(0%), 화면(0%)도 테스트가 지나가지 않는다 |

Phase 8에서 `clickKind`를 지웠을 때 "이전 빌드로 돌아가면 매핑이 비어 보인다"고 적은 것이 첫 번째 증상이다.

**원인**

1. "없는 값은 기본값으로"라는 규칙이 `ScrollConfig` 한 곳에만 손으로 적혀 있고, 읽기는 전부 아니면 전무다.
2. "끔"이 스크롤 **값**의 하나(`passthrough`)로 들어 있어, 끄기만 해도 글로벌 전체를 복사해 둔다. 원래 따로 설정한 앱인지 끄기만 한 앱인지 구분할 수 없다.
3. 같은 사실을 여러 곳에 적는다: 기본값 2~3번, 숫자 범위 2벌(주석은 같다고 하지만 0.1~10과 0.25~5로 다르다), "바꾸는 설정인가" 조건(`changesScroll`), 앱별 추가·삭제·끄기 규칙(화면 2곳 + 메뉴바).

## 작업 규칙

- 이 worktree(`.claude/worktrees/phase-10`, 브랜치 `worktree-phase-10`) 안에서만 작업한다. 커밋은 한국어, push·merge 금지.
- **사용자가 메인 체크아웃의 `dist/TuneMouse.app`을 쓰고 있다.** `scripts/run.sh` 실행·앱 실행·`defaults write/delete com.tunemouse.TuneMouse` 금지.
- 테스트는 실제 이벤트를 post하지 않는다. `UserDefaults`가 필요한 테스트는 이름이 겹치지 않는 임시 suite를 쓰고 끝나면 지운다.
- `.github/workflows/build.yml` 수정 금지.
- 이 맥은 다른 작업으로 바쁘다. 빌드·테스트에 `-j 4`를 준다(`scripts/test.sh -j 4`, `swift build -j 4`).
- CLAUDE.md의 «스레드 규칙»·«변경 불가 제약»·«안전 설계»를 지킨다. 의존성 0, 풀 Xcode 없이 빌드.

## 설계

아래 문법(확장에 둔 `init(from:)`에서 자동 생성된 `CodingKeys` 쓰기, `private(set)`이어도 값을 넣어 만들기, `$store.settings[app: id]` 바인딩, 제네릭 녹화기를 `@StateObject`로)은 이 컴파일러(Swift 6.2.3)에서 되는 것을 확인했다.

### 1. 저장본 읽기 규칙 — `Support/SettingsStorage.swift`

규칙은 셋이고 이 파일에만 있다.

- 없는 값은 기본값으로.
- 못 읽는 값은 **그것만** 버린다.
- 하나라도 못 읽었으면 원본을 `<key>.corrupted`에 백업하고 로그를 남긴다(다음 저장이 덮어쓰기 전에). 전체를 못 읽은 경우도 같은 길을 지난다.

```swift
/// 못 읽으면 nil이 되는 값. 못 읽은 사실은 UnreadableValues에 남는다.
struct Readable<Value: Decodable>: Decodable { let value: Value? … }

extension KeyedDecodingContainer {
    /// 읽을 수 있는 값이 저장돼 있을 때만 덮어쓴다. 아니면 target(기본값)이 그대로 남는다.
    func read<Value: Decodable>(_ key: Key, into target: inout Value) throws {
        if let saved = try decodeIfPresent(Readable<Value>.self, forKey: key)?.value { target = saved }
    }
    /// 숫자는 범위로 자른다 — 저장본은 손으로 고칠 수 있다.
    func read(_ key: Key, into target: inout Double, in range: ClosedRange<Double>) throws
}
```

- `UnreadableValues`는 `JSONDecoder.userInfo`로 넘긴다. `userInfo`가 `Sendable`을 요구하므로 `EngageSwitch`처럼 `OSAllocatedUnfairLock`을 쓴다(`@unchecked Sendable` 금지).
- `load`·`save`는 `UserDefaults`를 인자로 받는다(기본값 `.standard`). 테스트가 실제 경로를 지나게 하려는 것이다.

이 규칙을 쓰는 타입은 다섯이다: `ScrollConfig`, `ScrollSettings`, `ButtonMappings`, `ButtonMapping`, `ButtonTrigger`. 모두 **기본값은 프로퍼티 선언에만** 두고, `CodingKeys`는 쓰지 않으며(컴파일러가 만들어야 새 항목이 저장에서 빠지지 않는다), 확장의 `init(from:)`에서 `read`로 덮어쓴다. 기본값이 없는 값(`button`, `trigger`, `action`)은 `decode`로 읽어, 없으면 그 매핑만 버려진다.

목록은 `[Readable<ButtonMapping>]`, `[String: [Readable<ButtonMapping>]]`, `[String: Readable<…>]`로 읽고 `value`가 있는 것만 남긴다.

### 2. 스크롤 옵션

- `ScrollConfig.Limits`를 **슬라이더 범위와 같은 값으로 하나만** 둔다: 속도 0.25~5, 노치당 거리 10~120, 부드러움 거리 20~200, 부드러운 정도 0~1. `ScrollConfigEditor`의 슬라이더와 저장본 읽기가 이것을 함께 쓴다. (슬라이더 범위는 처음부터 이 값이어서, 화면으로 만든 저장본은 달라지지 않는다.)
- `sanitize`는 없앤다. JSON에는 NaN·무한대가 없고 `1e999`는 읽기 실패라 기본값이 된다.
- `ScrollEngine.changesScroll`을 없앤다. 계산한 뒤 **결과가 입력과 같으면** `passThrough`, 다르면 `rewrite`다. 새 옵션이 이 조건에서 빠질 수 없다.

### 3. 앱별 스크롤 규칙 — `ScrollSettings`

"끔"을 값에서 떼어 낸다. `ScrollConfig.passthrough`는 없앤다.

```swift
struct ScrollSettings {
    var global = ScrollConfig()
    /// bundleID → 그 앱의 설정. 글로벌을 통째로 대체한다.
    private(set) var perApp: [String: ScrollConfig] = [:]
    /// 스크롤을 가공하지 않는 앱. 값과 따로 두어, 다시 켜면 원래 설정으로 돌아간다.
    private(set) var offApps: Set<String> = []

    func resolved(forBundleID: @autoclosure () -> String?) -> ScrollConfig?   // nil = 가공하지 않는다
    var appIDs: [String]                       // 규칙이 있는 앱(따로 설정했거나 끈 앱), 정렬
    subscript(app id: String) -> ScrollConfig  // 읽기: 없으면 글로벌 / 쓰기: 그 앱만의 설정
    subscript(isOff id: String) -> Bool
    mutating func addApp(_ id: String)         // 지금의 글로벌을 복사해 시작(Phase 6 결정). 이미 있으면 그대로
    mutating func removeApp(_ id: String)      // 설정과 끔을 모두 지운다
    func summary(forApp id: String) -> String
}
```

- 화면과 메뉴바는 이 메서드만 쓴다(`private(set)`이 강제한다). 메뉴바의 토글은 `settings[isOff: id].toggle()` 한 줄이다. 메뉴에서 끄기만 한 앱은 복사본을 만들지 않으므로, 풀면 목록에서도 사라지고 지금의 글로벌을 따른다. 따로 설정한 앱은 그 설정으로 돌아간다.
- **앱별 규칙이 하나도 없으면(`perApp`과 `offApps`가 모두 비면) `bundleID`를 평가하지 않는다** — 안전 요구사항이며 테스트로 고정한다.
- `ScrollProcessor`는 nil이면 `passThrough`로 처리한다(디버그 로그는 그대로 남긴다). `ScrollEngine`은 "끔"을 모른다.
- 옛 저장본: 앱 설정 안의 `passthrough: true`는 `offApps`로 옮기고, 나머지 값이 글로벌과 같으면 복사본은 버린다. 다르면 앱 설정으로 남긴다.
- `summary`: 끔 → "이 앱에서는 끔" / 글로벌과 같음 → "기본과 동일" / 켜진 옵션 나열(지금 문구) / 켜진 것이 없음 → "원래 스크롤". 화면 문구이므로 `AppScrollOverrideView.swift`의 확장에 둔다.
- `ScrollConfigEditor`의 `includePassthrough`를 없앤다. "이 앱에서는 끄기" 토글은 앱별 화면이 가지며, 끄면 편집기가 비활성이다(문구·모양은 지금과 같게).

### 4. 버튼 매핑 규칙 — `ButtonMappings`

- `remove(_ id:, bundleID:)`를 더하고 `global`·`perApp`을 `private(set)`으로 한다. "매핑이 없는 앱은 남기지 않는다"는 규칙은 추가·삭제·읽기가 함께 지키게 한 곳에 둔다. `isEmpty`를 두어 화면의 `hasAny` 조건을 대신한다.
- 찾기·교체 규칙은 바꾸지 않는다.

### 5. 버튼 화면

- `ActionType.displayString`을 `ActionTypes.swift`에 둔다: 프리셋이면 그 이름, 아니면 `combo.displayString`. **`switch`로 써서** 동작을 새로 더하면 컴파일러가 알려 주게 한다.
- `ShortcutRecorder`·`MouseButtonRecorder`·`AutoStoppingRecorder`를 `Settings/InputRecorder.swift`의 `InputRecorder<Value>` 하나로 합친다(감시할 이벤트와 "이벤트 → 값" 변환만 다르다). 창이 닫히거나 포커스를 잃으면 멈추는 규칙과 그 이유(남은 모니터가 키 입력을 삼킨다)를 유지한다. 좌/우 클릭은 감시하지 않는다. Esc(modifier 없이)는 취소다.
  - 취소하면 전에 잡아 둔 값이 남는다(지금은 단축키만 그렇다). 녹화 중에는 "매핑 추가"를 누를 수 없고 버튼 설명 문구를 감춘다.
- `MouseButtonNames`는 `Actions/ButtonTrigger.swift`로 옮긴다.
- 앱 고르기(목록 + 새로고침 + 처음에 첫 앱 고르기)는 두 화면에 같은 코드가 있다. `RunningApps.swift`의 `AppPicker` 하나로 합친다.
- `ButtonMappingView.swift`에는 화면만 남는다.

### 6. 권한·창 상태

- `SettingsView`의 1.5초 타이머를 없앤다. 권한 확인은 워치독(3초) 한 곳이 한다(허용 뒤 화면 반영이 최대 1.5초 → 3초).
- 설정창을 **열 때마다** `SettingsWindowController.show()`가 권한과 로그인 항목 상태를 다시 읽는다. `SettingsView`의 `onAppear`는 없앤다.
- "시스템 프롬프트 + 설정 열기" 두 줄이 세 곳에 있다. `AccessibilityPermission.request()` 하나로 합친다. 시작할 때의 `promptIfNeeded()`는 그대로 둔다.

### 7. 애니메이터

`SmoothScrollAnimator.consume`의 `Int32(stepInt)`를 범위를 넘으면 끝값이 되는 변환으로 바꾼다.

## 테스트

`SettingsDecodingTests.swift`는 `SettingsStorageTests.swift`로 이름을 바꿔 넓힌다. 저장 테스트는 `SettingsStorage.load`·`save`를 실제로 지난다.

**빠뜨리면 걸리는 검사** — 다섯 타입 모두에:

- 필수 키: 저장본에서 키를 하나씩 빼 보고, 읽지 못하게 되는 키의 집합이 `ButtonTrigger`는 `button`, `ButtonMapping`은 `trigger`·`action`, 나머지는 빈 집합인지 본다. 새 항목이 옛 저장본을 못 읽게 만들면 그 이름이 나타난다.
- 모든 키 보존: **모든 저장 키의 값이 서로 다른 표본 둘**을 두고, 정말 모든 키가 다른지(새 항목을 표본에 안 넣으면 실패) + 저장했다 읽어도 그대로인지(읽기 한 줄을 빠뜨리면 실패) 본다.
- 요약: `ScrollConfig`의 저장 키마다 `{"키": true}`로 읽어, 기본값과 달라지는 것(켜고 끄는 옵션)은 요약이 "원래 스크롤"이 아니어야 한다. 하나도 검사하지 않고 통과하지 않게 개수도 본다.

**동작**

- 못 읽는 매핑 하나 → 그것만 사라지고 백업이 원본과 같다. 그 뒤 저장해도 백업은 남는다. 앱별에만 있을 때, 스크롤 값 하나가 틀렸을 때, 전체가 깨졌을 때도 본다. 정상 저장본은 백업을 만들지 않는다.
- 옛 저장본: `clickKind`가 있는 것(지금 테스트), 누락 키, `passthrough: true`(글로벌과 같은 복사본 / 다른 설정 두 경우).
- 끄기 → 글로벌 변경 → 풀기: 지금의 글로벌을 따른다. 따로 설정한 앱은 끄고 풀어도 자기 설정이 남는다. 글로벌만 바꿔도 끔은 유지된다.
- 끈 앱만 있어도 조회하고, 규칙이 하나도 없으면 조회하지 않는다.
- `addApp`은 글로벌을 복사하고 두 번 불러도 덮어쓰지 않는다. `removeApp`은 끔까지 지운다.
- `ButtonMappings.remove`: 그 범위에서만 지우고 빈 앱을 남기지 않는다.
- 엔진: 바꾸는 것이 없으면 다른 앱이 남긴 잔차가 있어도 `passThrough`.
- `ActionType.displayString`: 프리셋 / ⌘W.
- 애니메이터: 아주 큰 거리가 쌓여도 죽지 않고 방향이 맞다.

새 검사들은 규칙을 하나씩 망가뜨려 실제로 실패하는지 확인하고 «결과»에 표로 적는다.

## 문서

- `CLAUDE.md`: 단계(0~10), 액션·앱별 레이어 설명(규칙은 `ScrollSettings`·`ButtonMappings`의 메서드, 끔은 값과 따로), 핫패스 항목의 조건, 그리고 짧은 «항목을 더할 때» 절 — 스크롤 옵션(프로퍼티 + 읽기 한 줄 + 계산 + 편집기 + 요약), 버튼 동작(케이스를 더하면 컴파일러가 알려 주는 곳 + 화면의 고르기), 저장되는 타입의 항목(기본값을 주고 `read`로 읽는다).
- `SPEC.md`: 앱별 "통과"의 뜻(값과 따로 저장, 풀면 원래 설정), 백로그의 `passthrough` 이름, «구조 개선»에 Phase 10.
- `README.md` «설정 저장»: 읽지 못한 설정은 그 항목만 건너뛰고 원본을 `*.corrupted` 키에 남긴다는 한 줄.
- 옛 이름(`passthrough`, `includePassthrough`, `changesScroll`, `ShortcutRecorder`, `MouseButtonRecorder`)이 소스와 현행 문서에 남지 않게 한다. 과거 phase 문서는 그대로 둔다.

## 범위 밖

- 수식 키에 반응하는 스크롤, 버튼 홀드·더블클릭·드래그: 아직 없는 기능이라 자리를 미리 만들지 않는다.
- 앱별 스크롤이 글로벌을 통째로 대체하는 방식과 추가할 때 글로벌을 복사하는 방식(Phase 6 결정 유지).
- 저장소 두 개(`ScrollSettingsStore`, `ButtonMappingStore`)의 통합.

## 완료 기준

- [x] `swift build -c debug`·`-c release` 경고 0, `scripts/test.sh` 전부 통과
- [x] `scripts/build.sh`가 이 worktree에서 번들을 만든다(실행은 하지 않는다)
- [x] 화면과 메뉴바에 앱별 규칙을 직접 바꾸는 코드가 없다(`rg 'perApp\[|offApps\.' Sources`가 모델 파일만 가리킨다)
- [x] 숫자 범위와 기본값이 `ScrollConfig` 선언 한 곳에만 있다
- [x] «결과»를 채우고 상태를 `검토 대기`로 바꿔 커밋

## CI 변경안

적용하지 않는다. 테스트는 로컬 기준으로 돌리고 CI에는 넣지 않기로 했다(사용자 결정). Phase 8 문서의 «CI 변경안»도 이 결정으로 대신한다. 이번 단계의 검사들은 커밋하기 전에 `scripts/test.sh`를 돌려야 뜻이 있다.

## 결과

### 바꾼 것

| 파일 | 내용 |
|---|---|
| `Support/SettingsStorage` | 읽기 규칙 셋(`Readable`, `read`, `UnreadableValues`), 백업, `UserDefaults` 인자 |
| `Settings/ScrollSettings` | `Limits` 한 벌, `offApps`, 앱별 규칙 메서드, 옛 `passthrough` 옮기기. `sanitize` 삭제 |
| `Actions/ButtonMappingStore`, `ButtonTrigger` | 항목 단위 읽기, `remove`·`isEmpty`, `private(set)`. `MouseButtonNames` 이동 |
| `Actions/ActionTypes` | `ActionType.displayString` |
| `Scroll/*` | `changesScroll` 삭제(결과가 같으면 통과), 끈 앱은 통과, 애니메이터 변환 |
| `Settings/InputRecorder` (새 파일) | 녹화기 셋을 하나로 |
| `Settings/*View`, `RunningApps`, `MenuBar` | 모델 메서드만 사용, `AppPicker` |
| `Permissions`, `SettingsWindowController` | `request()`, 열 때마다 다시 읽기, 1.5초 타이머 삭제 |

`CLAUDE.md`·`SPEC.md`·`README.md`를 갱신했다. 테스트는 53개 → 71개.

### 검증

- 빈 빌드 폴더에서 `swift build -c debug`·`-c release`: 경고 0.
- `scripts/test.sh`: 71개 통과, 경고 0. 20회 반복 실패 0.
- `scripts/build.sh`: 이 worktree에 번들 생성, `TuneMouse Dev`로 서명. 실행하지 않았다.
- `rg 'perApp\[|offApps\.' Sources`는 모델 파일 2개만, 숫자 범위는 `ScrollConfig.Limits`에만 나온다.
- 화면: 실제 소스로 별도 프로그램을 만들어 두 설정 섹션을 화면 밖 창에 띄우고 접근성 API로 눌렀다. 입력은 그 프로그램 안에만 보냈고 앱 설정 도메인은 건드리지 않았다.

| 누른 것 | 결과 |
|---|---|
| 끈 앱의 편집기 펼치기 | 편집기 비활성, 설정 복사본이 생기지 않는다 |
| 끄기 → 풀기 (따로 설정한 앱) | 자기 설정(속도 2.0)이 남는다 |
| 풀기 (끄기만 한 앱) | 목록에서 사라진다 |
| 버튼 녹화 → 옆 버튼 | 녹화 중 리매핑 중단·«매핑 추가» 비활성, 잡으면 해제 |
| 녹화 다시 눌러 취소, 단축키 Esc | 전에 잡은 값이 남는다 |
| ⌘W로 매핑 추가, 휴지통 | 목록에 «⌘W», 그 범위만 삭제, 빈 앱 없음 |

### 망가뜨려 본 표

하나씩 망가뜨려 테스트를 돌리고 원복했다.

| 망가뜨린 것 | 실패한 테스트 |
|---|---|
| 스크롤 옵션을 프로퍼티만 추가 | `everyKeySurvivesSaving` |
| 옵션 + 표본 추가, 읽기 한 줄 빠뜨림 | `everyKeySurvivesSaving` |
| 읽기 한 줄 삭제(`smoothness`) | `everyKeySurvivesSaving`, `numbersAreClampedToSliderRange` |
| 요약에서 «부드럽게» 삭제 | `everyToggleShowsInSummary` |
| 요약의 «원래 스크롤»을 «기본과 동일»로 | `summaryComparesWithGlobal` |
| 새 항목을 필수로(`modifiers`를 `decode`) | `olderSavesStayReadable` |
| 깨진 modifier를 0으로(`read` 사용) | `unreadableMappingIsDroppedAlone` |
| 못 읽는 값을 버리지 않고 throw | `unreadable…` 3개, `everyToggleShowsInSummary` |
| 백업 저장 삭제 | `unreadable…` 3개, `brokenSave…` |
| 숫자 범위 자르기 삭제 | `numbersAreClampedToSliderRange` |
| 끈 앱만 있으면 조회 안 함 | `appLookupOnlyWhenRulesExist`, `turningBackOnFollowsCurrentGlobal` |
| 규칙이 없어도 조회 | `appLookupOnlyWhenRulesExist`, `noAppLookupWithoutOverrides` |
| 끄면 글로벌 복사본 생성 | `turningBackOnFollowsCurrentGlobal`, `addAppCopies…` |
| `addApp`이 덮어씀 / `removeApp`이 끔을 남김 | `addAppCopiesGlobalOnceAndRemoveClearsBoth` |
| 옛 `passthrough`를 안 옮김 / 복사본을 안 버림 | `oldPassthroughMovesToOffApps` |
| 빈 앱을 남김 | `removeStaysWithinScopeAndDropsEmptyApps`, `unreadableAppMapping…` |
| 바꿀 것이 없어도 `rewrite` | `nothingToChangePassesEvenWithLeftoverRemainder` |
| 동작 이름이 항상 키 조합 | `actionNamesShowPresetOrKeys` |
| 애니메이터 변환 원복 | 테스트 프로세스 크래시(`Int32` 변환 트랩) |
| 녹화기의 창 닫힘 구독 삭제 | `recordingStopsWhenTheWindowGoesAway` |

### 검토에서 확인한 것 (검토 때 추가)

구현과 따로 만든 프로그램으로 변경 전 커밋과 나란히 쟀다. 실제 이벤트는 보내지 않았고, 창과 메뉴 막대 아이콘은 그 프로그램 안에서 숨겼다.

| 확인 | 변경 전 | 변경 후 |
|---|---|---|
| 실제 `StatusItemController`의 메뉴 항목으로 끄기 → 글로벌 2→3 → 풀기 | 그 앱의 속도 2, 앱별 설정 1개 | 속도 3, 0개 |
| 실제 `SettingsWindowController.show()`를 3번 | 권한·로그인 항목을 1번 읽음 | 3번 읽음 |
| 설정창을 닫은 뒤 6초 동안 창이 하던 권한 확인 | 4번 | 0번(워치독 3초는 그대로) |
| 쓰고 있는 저장본(읽기만) | — | 모든 값이 같다. `passthrough`가 빠지고 빈 `offApps`가 생긴 것만 다르다 |
| 휠 이벤트 1건 처리 | 0.09~0.12µs | 0.09~0.14µs |
| 버튼 추가 흐름의 화면 그림 7장 | — | 6장은 픽셀까지 같고, 나머지는 «키스트로크»가 «⌘W»로 바뀐 것 |

- 규칙 22가지를 위 표와 따로 망가뜨렸다: 테스트가 20가지, 컴파일러가 2가지(동작 종류만 추가, 화면이 `perApp`을 직접 바꿈)를 잡았다. 놓친 것은 없다.
- 이번에 바꾸지 않은 «커서 아래 앱 조회»도 쟀다: 화면 격자 1,204점에서 macOS가 알려 주는 창과 비교해 메뉴 막대 자리 43점을 빼고 모두 같았다. 떠 있는 작은 창(일반 창보다 위층)은 그때 화면에 없어 재지 못했다.

### 설계와 달라진 점

- **못 읽는 modifier는 0으로 채우지 않고 그 매핑을 버린다.** 0으로 채우면 ⇧+버튼 매핑이 일반 버튼 매핑으로 바뀌어 원래 것을 가린다. 키가 없는 것은 기본값 0이다.
- 앱별 매핑은 `[String: Readable<[Readable<ButtonMapping>]>]`, 끈 앱은 `[Readable<String>]`로 읽는다. 설계의 형태로는 앱 하나의 값이 틀리면 앱별 매핑 전부가 사라진다.
- 동작 종류를 «프리셋»으로 바꾸면 단축키 녹화를 멈춘다. 캡처 버튼이 사라진 채 녹화가 남으면 «매핑 추가»가 이유 없이 비활성이고 키 입력이 삼켜진다.
- `ScrollEngine.fraction`의 0~1 자르기를 지웠다(부드러움 범위의 두 번째 사본).
- 옛 이름 `passthrough`는 옛 저장본을 읽는 자리(`ScrollSettings`의 `LegacyKeys`)와 그 테스트에만 남는다.
- `ButtonMappings`에 `init()`·`init(global:perApp:)`를 두었다(`private(set)`이라 읽기와 테스트가 쓴다).
- 모든 키 보존 검사는 저장 키 대신 `Mirror`의 프로퍼티를 비교한다. 값이 없는 옵셔널 항목도 잡는다.
- 테스트의 임시 suite는 임시 폴더의 절대 경로를 이름으로 쓴다. 이름만 주면 지운 뒤에도 `~/Library/Preferences`에 빈 plist가 남았다.

### 알아 둘 것

- 이전 빌드로 돌아가면 끈 앱이 다시 가공되고, 거기서 설정을 바꾸면 끈 목록이 사라진다. 글로벌과 앱별 설정은 그대로 읽힌다(이전 코드로 새 저장본을 읽고 다시 저장해 확인).
- 예전에 끄기만 했더라도 그 뒤 글로벌을 바꾼 앱은 «따로 설정한 끈 앱»으로 남는다(구분할 값이 없다). 다시 켜서 옛 값이 나오면 휴지통으로 지운다.
- 설정창에서 끄기만 한 앱의 토글을 풀면 그 행이 바로 사라진다(남은 규칙이 없으므로).
- 백업은 키마다 하나라 나중의 실패가 앞의 백업을 덮어쓴다. 못 읽는 값이 있는 저장본은 설정을 바꾸기 전까지 실행할 때마다 다시 백업·로그한다.
- 손으로 고쳐 슬라이더 범위를 벗어난 숫자는 이제 그 범위로 잘린다(속도 8 → 5).

### 확인하지 못한 것

- 새 빌드를 실제 앱으로 실행한 것(사용 중인 앱이 있어 금지). 실제 마우스로의 동작과 권한 허용 뒤 3초 안 반영은 확인하지 않았다.

사람이 확인할 것: 새 빌드를 실행해 ① 기존 설정(앱별 끔 포함)이 그대로인지 ② 메뉴바에서 끄고 켜기 ③ 옆 버튼 녹화와 단축키 녹화.
