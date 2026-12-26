import Foundation

/// 자체 CFRunLoop를 도는 스레드 하나. 이벤트 탭 콜백·애니메이터 타이머·메인이 보낸 명령이 모두 여기서 돈다.
///
/// `@unchecked Sendable`: `pending`·`runLoop`는 `lock`이 보호하고, `source`·`thread`는 init에서
/// 스레드를 시작하기 전에 한 번만 쓴다.
final class EventTapThread: @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [@Sendable () -> Void] = []
    private var runLoop: CFRunLoop?
    private var source: CFRunLoopSource?
    private var thread: Thread?

    init() {
        var context = CFRunLoopSourceContext()
        context.info = Unmanaged.passUnretained(self).toOpaque() // 스레드가 self를 붙잡고 있어 안전
        context.perform = { info in
            guard let info else { return }
            Unmanaged<EventTapThread>.fromOpaque(info).takeUnretainedValue().drain()
        }
        source = CFRunLoopSourceCreate(kCFAllocatorDefault, 0, &context)

        let thread = Thread { self.run() }
        thread.name = "TuneMouse.EventTap"
        thread.qualityOfService = .userInteractive
        self.thread = thread
        thread.start()
    }

    /// 보낸 순서대로 탭 스레드에서 실행한다. **끝나기를 기다리지 않는다.**
    func async(_ block: @escaping @Sendable () -> Void) {
        lock.lock()
        defer { lock.unlock() }
        pending.append(block)
        // 런루프가 아직 없으면 `run()`이 시작하면서 꺼낸다.
        guard let runLoop, let source else { return }
        CFRunLoopSourceSignal(source)
        CFRunLoopWakeUp(runLoop)
    }

    /// 격리된 진입점의 debug 단언.
    func assertCurrent() {
        assert(Thread.current === thread, "탭 스레드에서만 호출해야 한다")
    }

    private func run() {
        let current = CFRunLoopGetCurrent()
        // 이 소스가 있어 다른 소스(탭)가 없어도 런루프가 끝나지 않는다.
        CFRunLoopAddSource(current, source, .commonModes)
        lock.withLock { runLoop = current }
        drain()
        while true {
            // 소스를 하나 처리할 때마다 돌아와 autorelease 객체를 비운다(보조 스레드엔 자동 풀이 없다).
            _ = autoreleasepool { CFRunLoopRunInMode(.defaultMode, 1e10, true) }
        }
    }

    private func drain() {
        let blocks = lock.withLock {
            defer { pending.removeAll() }
            return pending
        }
        for block in blocks { block() }
    }
}
