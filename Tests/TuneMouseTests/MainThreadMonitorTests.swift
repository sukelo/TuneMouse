import Testing
@testable import TuneMouse

@Suite struct MainThreadMonitorTests {
    let main = FakeMain()

    @Test func answeringMainIsNeverStalled() {
        let monitor = main.monitor()
        for _ in 0..<20 {
            main.advance(2)
            #expect(!monitor.isMainStalled())
            main.answer()
        }
        #expect(main.pings > 0)
    }

    @Test func unansweredPingStallsAfterFiveSecondsAndReplyResumes() {
        let monitor = main.monitor()
        main.advance(3.1)
        #expect(!monitor.isMainStalled())
        main.advance(4.9)
        #expect(!monitor.isMainStalled())
        main.advance(0.2)
        #expect(monitor.isMainStalled())
        main.answer()
        #expect(!monitor.isMainStalled())
    }

    @Test func doesNotPingAgainWhileWaiting() {
        let monitor = main.monitor()
        main.advance(3.1)
        for _ in 0..<10 {
            _ = monitor.isMainStalled()
            main.advance(1)
        }
        #expect(main.pings == 1)
    }

    @Test func recentReplyNeedsNoPing() {
        let monitor = main.monitor()
        main.advance(2.9)
        #expect(!monitor.isMainStalled())
        #expect(main.pings == 0)
    }

    @Test func firstEventAfterLongIdleIsNotStalled() {
        let monitor = main.monitor()
        main.advance(3600)
        #expect(!monitor.isMainStalled())
        #expect(main.pings == 1)
    }
}
