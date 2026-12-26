import CoreGraphics
import os
@testable import TuneMouse

// 실제 탭은 설치하지 않는다. 가짜 탭과 가짜 메인(시계·확인 응답)을 끼운다.

/// 모니터가 보는 메인: 시계는 손으로 돌리고, 확인에 답할지도 테스트가 정한다.
final class FakeMain: Sendable {
    private struct State {
        var time: CFTimeInterval = 100
        var pings = 0
        var replies: [@Sendable () -> Void] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var pings: Int { state.withLock { $0.pings } }

    func advance(_ seconds: CFTimeInterval) {
        state.withLock { $0.time += seconds }
    }

    func answer() {
        let replies = state.withLock { state in
            defer { state.replies.removeAll() }
            return state.replies
        }
        for reply in replies { reply() }
    }

    func monitor() -> MainThreadMonitor {
        MainThreadMonitor(
            now: { [state] in state.withLock { $0.time } },
            ping: { [state] reply in
                state.withLock {
                    $0.pings += 1
                    $0.replies.append(reply)
                }
            })
    }
}

/// 가짜 탭들이 남기는 기록. 탭 스레드에서 쓰고 테스트에서 읽는다.
final class TapLog: Sendable {
    private struct State {
        var installed = 0
        var removed = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var installed: Int { state.withLock { $0.installed } }
    var live: Int { state.withLock { $0.installed - $0.removed } }

    func didInstall() { state.withLock { $0.installed += 1 } }
    func didRemove() { state.withLock { $0.removed += 1 } }
}

final class FakeTap: InstalledTap {
    var isEnabled = true
    private let log: TapLog

    init(log: TapLog) {
        self.log = log
        log.didInstall()
    }

    func enable() { isEnabled = true }
    func remove() { log.didRemove() }
}

final class CountingProcessor: EventProcessor {
    var processed = 0
    var resets = 0

    func process(type: CGEventType, event: CGEvent) -> ProcessResult {
        processed += 1
        return .discard
    }

    func reset() { resets += 1 }
}

/// 컨트롤러를 탭 스레드 없이 그대로 부른다(격리 단언은 비운다).
final class ControllerHarness {
    let engaged = EngageSwitch()
    let main = FakeMain()
    let processor = CountingProcessor()
    let log = TapLog()
    var tap: FakeTap?
    var installSucceeds = true
    var statuses: [TapStatus] = []

    lazy var controller = EventTapController(
        processor: processor,
        engaged: engaged,
        monitor: main.monitor(),
        makeTap: { [unowned self] _ in
            guard installSucceeds else { return nil }
            tap = FakeTap(log: log)
            return tap
        },
        report: { [unowned self] in statuses.append($0) },
        assertIsolated: {})

    func turnOn() {
        engaged.set(true)
        controller.apply(enabled: true)
    }

    /// 콜백에 휠 이벤트 하나를 넣는다. 처리기가 소비하면 true.
    func scroll() -> Bool {
        controller.handle(type: .scrollWheel, event: wheel(1)) == nil
    }

    func timeOut(_ times: Int) {
        for _ in 0..<times {
            _ = controller.handle(type: .tapDisabledByTimeout, event: wheel(1))
        }
    }
}
