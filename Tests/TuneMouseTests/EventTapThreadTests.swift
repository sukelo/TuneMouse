import Foundation
import os
import Testing
@testable import TuneMouse

@MainActor
@Suite struct EventTapThreadTests {
    /// 스레드를 만들자마자 보낸 블록까지, 보낸 순서대로 실행된다.
    @Test func runsEveryBlockInOrderFromTheStart() {
        for _ in 0..<20 {
            let thread = EventTapThread()
            let ran = OSAllocatedUnfairLock(initialState: [Int]())
            let done = DispatchSemaphore(value: 0)
            for i in 0..<200 {
                thread.async { ran.withLock { $0.append(i) } }
            }
            thread.async { done.signal() }
            #expect(done.wait(timeout: .now() + 2) == .success)
            #expect(ran.withLock { $0 } == Array(0..<200))
        }
    }

    @Test func blocksAndTimersRunWhileMainIsBlocked() {
        #expect(Thread.isMainThread) // 아래의 wait가 메인을 막는다
        let thread = EventTapThread()
        let done = DispatchSemaphore(value: 0)
        thread.async {
            let timer = Timer(timeInterval: 0.02, repeats: false) { _ in done.signal() }
            RunLoop.current.add(timer, forMode: .common)
        }
        #expect(done.wait(timeout: .now() + 2) == .success)
    }
}
