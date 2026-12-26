import CoreGraphics
import Foundation

/// 이벤트 탭의 메인 쪽 입구. 탭 스레드를 만들고 거기 사는 객체(탭·파이프라인·앱 컨텍스트)를 소유한다.
/// 메인은 값 스냅샷과 명령을 **보내기만 하고 기다리지 않는다** — 기다리면 한쪽이 멈출 때 둘 다 멈춘다.
///
/// `@unchecked Sendable`: `thread`·`engaged`는 스스로 스레드 안전하고,
/// 나머지(`apps`·`scroll`·`buttons`·`controller`)는 init 뒤로 **탭 스레드에서만** 만진다.
final class EventTapService: @unchecked Sendable {
    private let thread = EventTapThread()
    private let engaged = EngageSwitch()

    private let apps = AppContextProvider()
    private let scroll: ScrollProcessor
    private let buttons: ButtonRemapProcessor
    private let controller: EventTapController

    /// `emit`·`perform`·`makeTap`은 바깥 세상에 닿는 곳이라 테스트가 갈아 끼운다.
    init(emit: @escaping (Int32, Int32) -> Void = ContinuousScroll.poster(),
         perform: @escaping (ActionType) -> Void = ButtonRemapProcessor.fire,
         makeTap: @escaping EventTapController.MakeTap = { SystemEventTap(controller: $0) },
         logsEvents: Bool = false,
         onStatus: @escaping @MainActor @Sendable (TapStatus) -> Void) {
        let thread = thread
        let engaged = engaged
        let apps = apps
        let animator = SmoothScrollAnimator(isEngaged: { engaged.isOn }, post: emit)
        scroll = ScrollProcessor(animator: animator, emit: emit, logsEvents: logsEvents)
        buttons = ButtonRemapProcessor(perform: perform, logsEvents: logsEvents)
        let pipeline = EventPipeline(
            scroll: scroll,
            buttons: buttons,
            appUnderCursor: { apps.bundleID(atScreenPoint: $0) },
            frontmostApp: { apps.currentBundleID }
        )
        controller = EventTapController(
            processor: pipeline,
            engaged: engaged,
            monitor: MainThreadMonitor(),
            makeTap: makeTap,
            report: { status in DispatchQueue.main.async { onStatus(status) } },
            assertIsolated: { thread.assertCurrent() }
        )
        Log.tap.notice("파이프라인 구성 (debug=\(logsEvents, privacy: .public))")
    }

    /// 지금 가공이 켜져 있는가(사용자 의사). 실동작 여부는 `onStatus`를 따를 것.
    var isEngaged: Bool { engaged.isOn }

    func setEnabled(_ enabled: Bool) {
        engaged.set(enabled)
        onTapThread { $0.apply(enabled: enabled) }
    }

    /// 종료할 때. 가공만 즉시 멈춘다 — 탭은 프로세스가 끝나면 OS가 정리한다.
    func shutdown() {
        engaged.set(false)
    }

    /// 워치독 점검.
    func check() {
        onTapThread { $0.check() }
    }

    func update(_ settings: ScrollSettings) {
        thread.async { self.scroll.settings = settings }
    }

    func update(_ mappings: ButtonMappings) {
        thread.async { self.buttons.mappings = mappings }
    }

    /// 설정창이 버튼을 녹화하는 중이면 리매핑이 이벤트를 삼키지 않는다.
    func setCapturingButton(_ capturing: Bool) {
        thread.async { self.buttons.isSuspended = capturing }
    }

    func frontmostAppChanged(_ bundleID: String?) {
        thread.async { self.apps.currentBundleID = bundleID }
    }

    func appTerminated(pid: pid_t) {
        thread.async { self.apps.appTerminated(pid: pid) }
    }

    /// 탭 스레드에서 실행. 모든 명령과 같은 줄에 서므로 보낸 순서가 지켜진다.
    func onTapThread(_ work: @escaping @Sendable (EventTapController) -> Void) {
        thread.async { work(self.controller) }
    }
}
