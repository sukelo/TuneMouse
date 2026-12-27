import CoreGraphics
import Testing
@testable import TuneMouse

@MainActor
@Suite struct ScrollTests {
    let recorder = Recorder()

    private func run(_ processor: ScrollProcessor, _ event: CGEvent, app: String? = nil) -> ProcessResult {
        processor.process(event, bundleID: app)
    }

    // MARK: 방향·속도 (실제 CGEvent에 쓰고 다시 읽는다)

    @Test func invertNegatesAllThreeFields() {
        let event = wheel(1)
        #expect(Raw.vertical(event) == Raw(1, 10, 1.0))
        #expect(run(recorder.scroll(config { $0.invertVertical = true }), event).isPass)
        #expect(Raw.vertical(event) == Raw(-1, -10, -1.0))
    }

    @Test(arguments: [(2.0, Raw(2, 20, 2.0)), (3.0, Raw(3, 30, 3.0))])
    func speedIsAppliedOnce(speed: Double, expected: Raw) {
        let event = wheel(1)
        _ = run(recorder.scroll(config { $0.speedMultiplier = speed }), event)
        #expect(Raw.vertical(event) == expected)
    }

    @Test(arguments: [(false, false), (true, false), (false, true), (true, true)], [0.5, 1.0, 2.0, 3.0])
    func directionTimesSpeed(invert: (Bool, Bool), speed: Double) {
        for (v, h) in [(1, 0), (-1, 0), (3, -2), (0, 5), (-7, 4)] as [(Int32, Int32)] {
            let event = wheel(v, h)
            let before = (Raw.vertical(event), Raw.horizontal(event))
            _ = run(recorder.scroll(config {
                $0.invertVertical = invert.0
                $0.invertHorizontal = invert.1
                $0.speedMultiplier = speed
            }), event)

            func expected(_ raw: Raw, inverted: Bool) -> Raw {
                let sign: Int64 = inverted ? -1 : 1
                return Raw(Int64((Double(sign * raw.line) * speed).rounded(.towardZero)),
                           Int64((Double(sign * raw.point) * speed).rounded()),
                           Double(sign) * raw.fixed * speed)
            }
            #expect(Raw.vertical(event) == expected(before.0, inverted: invert.0))
            #expect(Raw.horizontal(event) == expected(before.1, inverted: invert.1))
        }
    }

    @Test func fractionalSpeedAccumulatesLineRemainder() {
        let processor = recorder.scroll(config { $0.speedMultiplier = 0.5 })
        let lines = (0..<4).map { _ -> Int64 in
            let event = wheel(1)
            _ = run(processor, event)
            #expect(Raw.vertical(event).point == 5)
            return Raw.vertical(event).line
        }
        #expect(lines == [0, 1, 0, 1])
    }

    @Test func directionChangeDropsRemainder() {
        let processor = recorder.scroll(config { $0.speedMultiplier = 1.5 })
        _ = run(processor, wheel(1)) // 잔차 +0.5
        let back = wheel(-1)
        _ = run(processor, back)
        #expect(Raw.vertical(back).line == -1)
    }

    @Test func defaultConfigLeavesEventUntouched() {
        let event = wheel(3, -1)
        let before = (Raw.vertical(event), Raw.horizontal(event))
        #expect(run(recorder.scroll(), event).isPass)
        #expect(Raw.vertical(event) == before.0)
        #expect(Raw.horizontal(event) == before.1)
    }

    // MARK: 부드러운 스크롤

    @Test func slowSmoothScrollDoesNotLeakOriginal() {
        let processor = recorder.scroll(config {
            $0.smoothEnabled = true
            $0.speedMultiplier = 0.25
        })
        #expect(run(processor, wheel(1)).isDiscard)
        #expect(recorder.drainAnimation() > 0)
        #expect(recorder.emitted.isEmpty)
    }

    @Test func smoothDistanceKeepsFraction() {
        var engine = ScrollEngine()
        let settings = config {
            $0.smoothEnabled = true
            $0.speedMultiplier = 0.25
            $0.smoothStep = 30
            $0.smoothness = 0
            $0.invertVertical = true
        }
        let delta = ScrollDelta(event: wheel(1))
        #expect(engine.process(delta, config: settings) == .animate(vertical: -7.5, horizontal: 0, fraction: 0.35))
    }

    @Test func linearSmoothUsesNotchSignOnly() {
        var engine = ScrollEngine()
        let settings = config {
            $0.smoothEnabled = true
            $0.linearScroll = true
            $0.smoothness = 0
        }
        let delta = ScrollDelta(event: wheel(5, -3))
        #expect(engine.process(delta, config: settings) == .animate(vertical: 60, horizontal: -60, fraction: 0.35))
    }

    // MARK: 균일 스크롤

    @Test(arguments: [(false, Int32(138)), (true, Int32(-138))])
    func linearNotchDistance(invert: Bool, expected: Int32) {
        let processor = recorder.scroll(config {
            $0.linearScroll = true
            $0.pixelsPerNotch = 54.03
            $0.speedMultiplier = 2.545
            $0.invertVertical = invert
        })
        // 가속된 line 크기와 무관하게, 반복해도 노치당 거리가 같다(잔차 없음).
        for line in [1, 6, 1] as [Int32] {
            #expect(run(processor, wheel(line)).isDiscard)
        }
        #expect(recorder.emitted == Array(repeating: .init(vertical: expected, horizontal: 0), count: 3))
    }

    @Test func linearNotchMovesAtLeastOnePixel() {
        var engine = ScrollEngine()
        let settings = config {
            $0.linearScroll = true
            $0.pixelsPerNotch = 1
            $0.speedMultiplier = 0.1
        }
        let delta = ScrollDelta(event: wheel(1, -1))
        #expect(engine.process(delta, config: settings) == .emit(vertical: 1, horizontal: -1))
    }

    // MARK: 앱별

    @Test func offAppKeepsOriginal() {
        let processor = recorder.scroll(config {
            $0.invertVertical = true
            $0.linearScroll = true
        }, perApp: ["game": config { $0.smoothEnabled = true }])
        processor.settings[isOff: "game"] = true
        let event = wheel(2)
        #expect(run(processor, event, app: "game").isPass)
        #expect(Raw.vertical(event) == Raw(2, 20, 2.0))
        #expect(recorder.emitted.isEmpty)
        #expect(run(processor, wheel(2), app: "other").isDiscard)
    }

    @Test func appLookupOnlyWhenRulesExist() {
        var lookups = 0
        func app() -> String? {
            lookups += 1
            return "a"
        }
        var settings = ScrollSettings()
        _ = settings.resolved(forBundleID: app())
        _ = recorder.scroll(config { $0.invertVertical = true }).process(wheel(1), bundleID: app())
        #expect(lookups == 0)

        settings.addApp("a")
        _ = settings.resolved(forBundleID: app())
        #expect(lookups == 1)

        // 끈 앱만 있어도 조회해야 끔이 먹는다.
        settings.removeApp("a")
        settings[isOff: "a"] = true
        #expect(settings.resolved(forBundleID: app()) == nil)
        #expect(lookups == 2)
    }

    @Test func turningBackOnFollowsCurrentGlobal() {
        var settings = ScrollSettings()
        settings.global.speedMultiplier = 2
        settings[isOff: "a"] = true
        settings.global.speedMultiplier = 3
        #expect(settings.resolved(forBundleID: "a") == nil) // 글로벌만 바꿔도 끔은 유지
        #expect(settings.appIDs == ["a"])

        settings[isOff: "a"] = false
        #expect(settings.resolved(forBundleID: "a")?.speedMultiplier == 3)
        #expect(settings.appIDs.isEmpty)
    }

    @Test func turningBackOnKeepsAppSettings() {
        var settings = ScrollSettings()
        settings[app: "a"] = config { $0.speedMultiplier = 2 }
        settings[isOff: "a"].toggle()
        settings.global.speedMultiplier = 3
        settings[isOff: "a"].toggle()
        #expect(settings.resolved(forBundleID: "a")?.speedMultiplier == 2)
    }

    @Test func addAppCopiesGlobalOnceAndRemoveClearsBoth() {
        var settings = ScrollSettings()
        settings.global.invertVertical = true
        settings.addApp("b")
        #expect(settings.perApp["b"] == settings.global)

        settings.global.speedMultiplier = 3
        settings.addApp("b")
        #expect(settings.perApp["b"]?.speedMultiplier == 1)

        settings[isOff: "b"] = true
        settings[isOff: "a"] = true
        #expect(settings.appIDs == ["a", "b"])
        settings.removeApp("b")
        #expect(settings.appIDs == ["a"])
        #expect(settings.perApp.isEmpty)
    }

    // MARK: 바꾸는 것이 없을 때

    @Test func nothingToChangePassesEvenWithLeftoverRemainder() {
        var engine = ScrollEngine()
        let delta = ScrollDelta(event: wheel(1, -1))
        _ = engine.process(delta, config: config { $0.speedMultiplier = 1.5 }) // 잔차가 남는다
        #expect(engine.process(delta, config: ScrollConfig()) == .passThrough)
    }

    // MARK: 끄기

    @Test func resetDropsRemainder() {
        let processor = recorder.scroll(config { $0.speedMultiplier = 0.5 })
        _ = run(processor, wheel(1))
        processor.reset()
        let event = wheel(1)
        _ = run(processor, event)
        #expect(Raw.vertical(event).line == 0)
    }

    @Test func resetStopsAnimation() {
        let processor = recorder.scroll(config { $0.smoothEnabled = true })
        _ = run(processor, wheel(3, 3))
        processor.reset()
        #expect(recorder.drainAnimation() == 0)
        #expect(recorder.animated.isEmpty)
    }

    @Test func disengagedAnimatorDropsTheRemainder() {
        var engaged = true
        var posts = 0
        let animator = SmoothScrollAnimator(isEngaged: { engaged }, post: { _, _ in posts += 1 })
        animator.add(vertical: 60, horizontal: 0, fraction: 0.35)
        animator.tick()
        engaged = false
        animator.tick()
        engaged = true
        animator.tick()
        #expect(posts == 1)
    }

    @Test func hugeAccumulatedDistanceDoesNotTrap() {
        for sign in [1.0, -1.0] {
            var posted: [(Int32, Int32)] = []
            let animator = SmoothScrollAnimator(post: { posted.append(($0, $1)) })
            // line 32767 × 노치당 200px × 5배가 200번 쌓인 거리
            animator.add(vertical: sign * 32767 * 1000 * 200, horizontal: -sign * 1e300, fraction: 0.35)
            animator.tick()
            animator.reset()
            #expect(posted.map(\.0) == [sign > 0 ? .max : .min])
            #expect(posted.map(\.1) == [sign > 0 ? .min : .max])
        }
    }

    @Test func synthesizedScrollIsContinuousAndMarked() throws {
        let event = try #require(ContinuousScroll.makeEvent(vertical: 7, horizontal: -3))
        #expect(EventClassifier.isContinuousScroll(event))
        #expect(SynthesizedEvent.isOurs(event))
        #expect(Raw.vertical(event).point == 7)
        #expect(Raw.horizontal(event).point == -3)
    }
}
