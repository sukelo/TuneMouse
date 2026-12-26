import CoreGraphics
import Testing
@testable import TuneMouse

@MainActor
@Suite struct PipelineTests {
    let recorder = Recorder()

    @Test func scrollUsesCursorAppAndButtonsUseFrontmostApp() {
        let pipeline = EventPipeline(
            scroll: recorder.scroll(perApp: ["cursor": config { $0.invertVertical = true }]),
            buttons: recorder.buttons(perApp: ["front": [mapping(3, .back)]]),
            appUnderCursor: { _ in "cursor" },
            frontmostApp: { "front" })

        let event = wheel(1)
        _ = pipeline.process(type: .scrollWheel, event: event)
        #expect(Raw.vertical(event).line == -1)
        #expect(pipeline.process(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3)).isDiscard)
    }

    @Test func noAppLookupWithoutOverrides() {
        var lookups = 0
        let pipeline = EventPipeline(
            scroll: recorder.scroll(config { $0.invertVertical = true }),
            buttons: recorder.buttons([mapping(3, .back)]),
            appUnderCursor: { _ in lookups += 1; return nil },
            frontmostApp: { lookups += 1; return nil })
        _ = pipeline.process(type: .scrollWheel, event: wheel(1))
        _ = pipeline.process(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3))
        #expect(lookups == 0)
    }

    @Test func resetClearsButtonsRemainderAndAnimation() {
        let scroll = recorder.scroll(config { $0.speedMultiplier = 0.5 },
                                     perApp: ["smooth": config { $0.smoothEnabled = true }])
        var app = "other"
        let pipeline = EventPipeline(
            scroll: scroll,
            buttons: recorder.buttons([mapping(3, .back)]),
            appUnderCursor: { _ in app },
            frontmostApp: { nil })

        _ = pipeline.process(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3))
        _ = pipeline.process(type: .scrollWheel, event: wheel(1))
        app = "smooth"
        _ = pipeline.process(type: .scrollWheel, event: wheel(1))
        pipeline.reset()

        #expect(recorder.drainAnimation() == 0)
        #expect(pipeline.process(type: .otherMouseUp, event: buttonEvent(.otherMouseUp, 3)).isPass)
        app = "other"
        let event = wheel(1)
        _ = pipeline.process(type: .scrollWheel, event: event)
        #expect(Raw.vertical(event).line == 0)
    }
}
