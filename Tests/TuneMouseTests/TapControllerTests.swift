import CoreGraphics
import Testing
@testable import TuneMouse

@Suite struct TapControllerTests {
    let harness = ControllerHarness()

    // MARK: 끄기

    @Test func disengagedSwitchSkipsProcessorEvenBeforeRemoval() {
        harness.turnOn()
        #expect(harness.scroll())
        harness.engaged.set(false) // 해제 명령은 아직 도착하지 않았다
        #expect(!harness.scroll())
        #expect(harness.processor.processed == 1)
    }

    @Test func turningOffRemovesTapAndResets() {
        harness.turnOn()
        harness.controller.apply(enabled: false)
        #expect(harness.statuses == [.installed, .uninstalled])
        #expect(harness.log.live == 0)
        #expect(harness.processor.resets == 1)
    }

    @Test func bypassedEventsNeverReachProcessor() throws {
        harness.turnOn()
        let trackpad = try #require(ContinuousScroll.makeEvent(vertical: 3, horizontal: 0))
        trackpad.setIntegerValueField(.eventSourceUserData, value: 0) // 우리 표식을 지워 연속 판별만 남긴다
        #expect(harness.controller.handle(type: .scrollWheel, event: trackpad) != nil)
        let ours = wheel(1)
        SynthesizedEvent.mark(ours)
        #expect(harness.controller.handle(type: .scrollWheel, event: ours) != nil)
        #expect(harness.processor.processed == 0)
    }

    // MARK: 설치·워치독

    @Test func watchdogRetriesFailedInstall() {
        harness.installSucceeds = false
        harness.turnOn()
        harness.installSucceeds = true
        harness.controller.check()
        #expect(harness.statuses == [.installFailed, .installed])
        #expect(harness.log.live == 1)
    }

    @Test func watchdogReenablesDisabledTap() {
        harness.turnOn()
        harness.tap?.isEnabled = false
        harness.controller.check()
        #expect(harness.tap?.isEnabled == true)
        #expect(harness.log.installed == 1)
    }

    @Test func watchdogDoesNothingWhileTurnedOff() {
        harness.turnOn()
        harness.controller.apply(enabled: false)
        harness.engaged.set(false)
        harness.controller.check()
        #expect(harness.log.live == 0)
    }

    // MARK: 과부하

    @Test func repeatedTimeoutsGiveUpUntilUserTurnsOnAgain() {
        harness.turnOn()
        harness.timeOut(4)
        #expect(harness.statuses == [.installed])
        #expect(harness.processor.resets == 0)

        harness.timeOut(1)
        #expect(harness.statuses == [.installed, .gaveUpOnOverload])
        #expect(harness.log.live == 0)
        #expect(harness.processor.resets == 1)

        harness.controller.check() // 워치독은 되살리지 않는다
        #expect(harness.log.live == 0)

        harness.turnOn()
        #expect(harness.statuses.last == .installed)
        #expect(harness.log.live == 1)
    }

    // MARK: 메인 멈춤

    @Test func stalledMainPassesThroughAndResetsOnce() {
        harness.turnOn()
        harness.main.advance(4)
        #expect(harness.scroll()) // 확인을 보냄, 아직 정상
        harness.main.advance(5.1)
        #expect(!harness.scroll())
        #expect(!harness.scroll())
        #expect(harness.processor.processed == 1)
        #expect(harness.processor.resets == 1)

        harness.main.answer()
        #expect(harness.scroll())
        #expect(harness.processor.processed == 2)
    }
}
