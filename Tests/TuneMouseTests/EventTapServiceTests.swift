import CoreGraphics
import Foundation
import os
import Testing
@testable import TuneMouse

/// 처리기의 출력 기록. 탭 스레드에서 쓰고 테스트에서 읽는다.
private final class Outputs: Sendable {
    let emitted = OSAllocatedUnfairLock(initialState: [Int32]())
    let didEmit = DispatchSemaphore(value: 0)
    let actions = OSAllocatedUnfairLock(initialState: 0)
}

/// 실제 탭 스레드 위에서 서비스의 배선을 확인한다(탭만 가짜).
@MainActor
@Suite struct EventTapServiceTests {
    private let log = TapLog()
    private let outputs = Outputs()
    private let statuses: AsyncStream<TapStatus>
    private let service: EventTapService

    init() {
        let (stream, continuation) = AsyncStream.makeStream(of: TapStatus.self)
        statuses = stream
        service = EventTapService(
            emit: { [outputs] v, _ in
                outputs.emitted.withLock { $0.append(v) }
                outputs.didEmit.signal()
            },
            perform: { [outputs] _ in outputs.actions.withLock { $0 += 1 } },
            makeTap: { [log] _ in FakeTap(log: log) },
            onStatus: { continuation.yield($0) })
    }

    private func next(_ count: Int) async -> [TapStatus] {
        var received: [TapStatus] = []
        for await status in statuses {
            received.append(status)
            if received.count == count { break }
        }
        return received
    }

    /// 앞서 보낸 명령이 모두 처리될 때까지 기다린 뒤 콜백에 이벤트를 넣는다.
    private func onTapThread(_ work: @escaping @Sendable (EventTapController) -> Void) async {
        await withCheckedContinuation { continuation in
            service.onTapThread { controller in
                work(controller)
                continuation.resume()
            }
        }
    }

    @Test(arguments: [true, false])
    func rapidTogglingEndsAtLastIntent(last: Bool) async {
        for i in 0..<40 { service.setEnabled(i % 2 == 0) }
        service.setEnabled(last)
        let received = await next(41)
        #expect(received.last == (last ? .installed : .uninstalled))
        #expect(service.isEngaged == last)
        #expect(log.live == (last ? 1 : 0))
    }

    @Test func turningOffTakesEffectWithoutWaitingForTapThread() {
        let applied = DispatchSemaphore(value: 0)
        service.setEnabled(true)
        service.onTapThread { _ in applied.signal() }
        #expect(applied.wait(timeout: .now() + 2) == .success)
        #expect(service.isEngaged)

        let gate = DispatchSemaphore(value: 0)
        let released = DispatchSemaphore(value: 0)
        service.onTapThread { _ in
            if gate.wait(timeout: .now() + 5) == .success { released.signal() }
        }
        service.setEnabled(false) // 해제 명령은 막힌 탭 스레드에 밀려 있다
        #expect(!service.isEngaged)
        service.setEnabled(true)
        service.shutdown()
        #expect(!service.isEngaged)
        gate.signal() // 여기까지 메인이 기다렸다면 게이트는 시간 초과로 풀렸을 것이다
        #expect(released.wait(timeout: .now() + 2) == .success)
    }

    /// Phase 9의 목표: 메인이 멈춰도 휠이 처리되고, 애니메이터 타이머도 돈다.
    @Test func smoothScrollKeepsFlowingWhileMainIsBlocked() {
        #expect(Thread.isMainThread) // 아래의 wait가 메인을 막는다
        var settings = ScrollSettings()
        settings.global.smoothEnabled = true
        service.update(settings)
        service.setEnabled(true)
        service.onTapThread { _ = $0.handle(type: .scrollWheel, event: wheel(1)) }
        #expect(outputs.didEmit.wait(timeout: .now() + 2) == .success)
        service.shutdown()
    }

    @Test func snapshotsReachTheCallback() async {
        var settings = ScrollSettings()
        settings.global.linearScroll = true
        var mappings = ButtonMappings()
        mappings.add(mapping(3, .back), bundleID: "front")

        service.update(settings)
        service.update(mappings)
        service.frontmostAppChanged("front")
        service.setEnabled(true)
        await onTapThread { controller in
            _ = controller.handle(type: .scrollWheel, event: wheel(1))
            _ = controller.handle(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3))
        }
        #expect(outputs.emitted.withLock { $0 } == [40])
        #expect(outputs.actions.withLock { $0 } == 1)

        service.setCapturingButton(true)
        await onTapThread { _ = $0.handle(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3)) }
        #expect(outputs.actions.withLock { $0 } == 1)

        service.setCapturingButton(false)
        service.frontmostAppChanged("other")
        await onTapThread { _ = $0.handle(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3)) }
        #expect(outputs.actions.withLock { $0 } == 1)
    }
}
