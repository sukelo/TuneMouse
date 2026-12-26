import CoreGraphics
import Foundation
import QuartzCore

/// 탭의 실동작 상태. 탭 스레드가 메인에 보고하고, 메뉴바 표시는 이것만 따른다.
enum TapStatus: Sendable, Equatable {
    case installed
    case installFailed
    case uninstalled
    case gaveUpOnOverload
}

/// 설치된 탭 하나. 실제는 `SystemEventTap`, 테스트는 가짜.
protocol InstalledTap: AnyObject {
    var isEnabled: Bool { get }
    func enable()
    func remove()
}

/// 탭의 설치 정책(과부하 백오프·워치독·상태 보고)과 콜백 처리. **탭 스레드 전용.**
final class EventTapController {
    typealias MakeTap = (EventTapController) -> InstalledTap?

    private let processor: EventProcessor
    private let engaged: EngageSwitch
    private let monitor: MainThreadMonitor
    private let makeTap: MakeTap
    private let report: (TapStatus) -> Void
    private let assertIsolated: () -> Void

    private var tap: InstalledTap?

    /// 과부하로 스스로 포기한 상태. 워치독은 재설치하지 않고, 사용자가 다시 켜면 해제된다.
    private var isDisabledByOverload = false

    /// 메인이 멈춰 원본을 통과시키는 중.
    private var isBypassing = false

    /// 최근 타임아웃 시각들 — 짧은 시간에 반복되면 재활성화를 포기한다.
    private var recentTimeouts: [CFTimeInterval] = []
    private static let timeoutWindow: CFTimeInterval = 10.0
    private static let maxTimeoutsInWindow = 5

    init(processor: EventProcessor,
         engaged: EngageSwitch,
         monitor: MainThreadMonitor,
         makeTap: @escaping MakeTap,
         report: @escaping (TapStatus) -> Void,
         assertIsolated: @escaping () -> Void) {
        self.processor = processor
        self.engaged = engaged
        self.monitor = monitor
        self.makeTap = makeTap
        self.report = report
        self.assertIsolated = assertIsolated
    }

    /// 사용자의 의사 반영. 끌 때는 완전 해제(오버헤드 0, 콜백 미호출).
    /// 켜는 것은 명시적 의사이므로 과부하 포기 상태를 해제하고 재시도한다.
    func apply(enabled: Bool) {
        assertIsolated()
        if enabled {
            isDisabledByOverload = false
            recentTimeouts.removeAll()
            install()
        } else {
            removeTap()
            report(.uninstalled)
        }
    }

    /// 워치독. 설치 실패(권한 허용 직후 TCC 전파 지연 등)는 다시 시도하고,
    /// OS가 비활성화한 탭은 되살린다(콜백의 tapDisabled 신호를 놓치는 드문 경우 대비).
    func check() {
        assertIsolated()
        guard engaged.isOn, !isDisabledByOverload else { return }
        guard let tap else {
            install()
            if self.tap != nil { Log.tap.notice("워치독: 탭 미설치 감지 → 재설치 성공") }
            return
        }
        if !tap.isEnabled {
            tap.enable()
            Log.tap.notice("워치독: 탭 비활성 감지 → 재활성화")
        }
    }

    /// 콜백 핫패스.
    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        assertIsolated()
        let original = Unmanaged.passUnretained(event)

        // 끄는 쪽(메인)은 해제를 보내기 전에 스위치부터 내린다 — 그 사이의 이벤트도 원본대로.
        guard engaged.isOn else { return original }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            recover(from: type)
            return original
        }

        // 우리가 합성한 이벤트는 무조건 통과 — 재진입/무한 재귀 방지의 1차 방어선.
        if SynthesizedEvent.isOurs(event) {
            Log.tap.debug("합성 이벤트 마커 감지 → 통과(재진입 차단)")
            return original
        }

        // 트랙패드/연속 스크롤은 절대 건드리지 않고 통과 (변경 불가 제약)
        if type == .scrollWheel, EventClassifier.isContinuousScroll(event) {
            return original
        }

        if bypassesForStalledMain() { return original }

        switch processor.process(type: type, event: event) {
        case .passUnchanged:
            // 원본(또는 in-place 수정된 동일 객체) 통과 — 시스템이 이미 소유
            return original
        case .discard:
            return nil
        }
    }

    private func bypassesForStalledMain() -> Bool {
        let stalled = monitor.isMainStalled()
        guard stalled != isBypassing else { return stalled }
        isBypassing = stalled
        if stalled {
            processor.reset()
            Log.tap.error("메인 스레드 무응답 → 가공을 멈추고 원본을 통과시킵니다")
        } else {
            Log.tap.notice("메인 스레드 응답 → 가공 재개")
        }
        return stalled
    }

    /// 탭이 OS에 의해 비활성화되면 재활성화 (안전 설계).
    /// 단, 무조건 즉시 재활성화하면 콜백이 느릴 때 "멈춤 → 해제 → 재설치 → 멈춤"이 반복되어
    /// 사용자에게는 시스템 전체 마우스가 얼어붙은 것으로 보인다. 반복되면 포기하고 알린다.
    private func recover(from type: CGEventType) {
        let now = CACurrentMediaTime()
        recentTimeouts.removeAll { now - $0 > Self.timeoutWindow }
        recentTimeouts.append(now)

        guard recentTimeouts.count < Self.maxTimeoutsInWindow else {
            Log.tap.error("탭 비활성 \(self.recentTimeouts.count)회 반복 — 재활성화 포기(과부하). 기능을 다시 켜면 재시도.")
            recentTimeouts.removeAll()
            isDisabledByOverload = true
            removeTap()
            report(.gaveUpOnOverload)
            return
        }
        tap?.enable()
        Log.tap.notice("탭 비활성 감지(type=\(type.rawValue)) → 재활성화")
    }

    private func install() {
        if tap == nil { tap = makeTap(self) }
        report(tap == nil ? .installFailed : .installed)
    }

    /// 사용자가 끔·과부하 포기가 모두 여기를 지난다 — "끄면 꺼진다"는 정리를 여기 한 곳에서 한다.
    private func removeTap() {
        processor.reset()
        tap?.remove()
        tap = nil
    }
}
