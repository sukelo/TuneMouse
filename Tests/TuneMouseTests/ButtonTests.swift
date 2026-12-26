import CoreGraphics
import Testing
@testable import TuneMouse

@MainActor
@Suite struct ButtonTests {
    let recorder = Recorder()

    private func send(_ processor: ButtonRemapProcessor, _ type: CGEventType, _ button: Int64,
                      flags: CGEventFlags = [], app: String? = nil) -> ProcessResult {
        processor.process(type: type, event: buttonEvent(type, button, flags: flags), bundleID: app)
    }

    // MARK: 매핑 규칙

    @Test func remappingSameTriggerReplaces() {
        var mappings = ButtonMappings()
        mappings.add(mapping(3, .back), bundleID: nil)
        mappings.add(mapping(4, .forward), bundleID: nil)
        mappings.add(mapping(3, .missionControl), bundleID: nil)
        #expect(mappings.global.map(\.trigger.button) == [3, 4])

        let processor = recorder.buttons(mappings.global)
        _ = send(processor, .otherMouseDown, 3)
        #expect(recorder.actions == [ActionPreset.missionControl.action])
    }

    @Test func replacingStaysWithinScope() {
        var mappings = ButtonMappings()
        mappings.add(mapping(3, .back), bundleID: nil)
        mappings.add(mapping(3, .forward), bundleID: "safari")
        mappings.add(mapping(3, .appExpose), bundleID: "safari")
        #expect(mappings.global.map(\.action) == [ActionPreset.back.action])
        #expect(mappings.perApp["safari"]?.map(\.action) == [ActionPreset.appExpose.action])
    }

    @Test func differentModifiersAreDifferentTriggers() {
        var mappings = ButtonMappings()
        mappings.add(mapping(3, .back), bundleID: nil)
        mappings.add(mapping(3, .forward, modifiers: CGEventFlags.maskShift.rawValue), bundleID: nil)
        #expect(mappings.global.count == 2)
    }

    @Test func storedDuplicatesFireTheNewest() {
        let processor = recorder.buttons([mapping(3, .back), mapping(3, .forward)])
        _ = send(processor, .otherMouseDown, 3)
        #expect(recorder.actions == [ActionPreset.forward.action])
    }

    @Test func appMappingOverridesOnlyItsButtons() {
        let processor = recorder.buttons([mapping(3, .back), mapping(4, .forward)],
                                         perApp: ["safari": [mapping(3, .appExpose)]])
        _ = send(processor, .otherMouseDown, 3, app: "safari")
        _ = send(processor, .otherMouseDown, 4, app: "safari")
        _ = send(processor, .otherMouseDown, 3, app: "other")
        #expect(recorder.actions == [ActionPreset.appExpose, .forward, .back].map(\.action))
    }

    @Test func lookupOrder() {
        let shift = CGEventFlags.maskShift.rawValue
        var mappings = ButtonMappings()
        mappings.global = [mapping(3, .back), mapping(3, .forward, modifiers: shift)]
        mappings.perApp = ["a": [mapping(3, .spaceLeft)],
                           "b": [mapping(3, .spaceRight, modifiers: shift)]]
        func action(_ app: String?, _ modifiers: UInt64) -> ActionType? {
            mappings.mapping(button: 3, modifiers: modifiers, bundleID: app)?.action
        }
        #expect(action("a", shift) == ActionPreset.spaceLeft.action) // 앱(modifier 없음)이 글로벌 정확 일치보다 먼저
        #expect(action("b", shift) == ActionPreset.spaceRight.action)
        #expect(action("b", 0) == ActionPreset.back.action)
        #expect(action(nil, shift) == ActionPreset.forward.action)
        #expect(action(nil, CGEventFlags.maskCommand.rawValue) == ActionPreset.back.action)
    }

    @Test func appLookupOnlyWhenAppMappingsExist() {
        var lookups = 0
        func app() -> String? {
            lookups += 1
            return "a"
        }
        var mappings = ButtonMappings(global: [mapping(3, .back)])
        _ = mappings.mapping(button: 3, modifiers: 0, bundleID: app())
        _ = recorder.buttons([mapping(3, .back)])
            .process(type: .otherMouseDown, event: buttonEvent(.otherMouseDown, 3), bundleID: app())
        #expect(lookups == 0)

        mappings.perApp["a"] = [mapping(4, .back)]
        _ = mappings.mapping(button: 3, modifiers: 0, bundleID: app())
        #expect(lookups == 1)
    }

    // MARK: 소비

    @Test func mappedButtonConsumesDownDragUp() {
        let processor = recorder.buttons([mapping(3, .back)])
        #expect(send(processor, .otherMouseDown, 3).isDiscard)
        #expect(send(processor, .otherMouseDragged, 3).isDiscard)
        #expect(send(processor, .otherMouseUp, 3).isDiscard)
        #expect(send(processor, .otherMouseUp, 3).isPass)
        #expect(send(processor, .otherMouseDragged, 3).isPass)
        #expect(recorder.actions.count == 1)
    }

    @Test func unmappedButtonPasses() {
        let processor = recorder.buttons([mapping(3, .back)])
        #expect(send(processor, .otherMouseDown, 4).isPass)
        #expect(send(processor, .otherMouseUp, 4).isPass)
        #expect(recorder.actions.isEmpty)
    }

    @Test(arguments: [(CGEventType.leftMouseDown, CGEventType.leftMouseUp, Int64(0)),
                      (.rightMouseDown, .rightMouseUp, 1),
                      (.otherMouseDown, .otherMouseUp, 0),
                      (.otherMouseDown, .otherMouseUp, 1)])
    func leftAndRightClickAreNeverConsumed(down: CGEventType, up: CGEventType, button: Int64) {
        let processor = recorder.buttons([mapping(button, .back)], perApp: ["a": [mapping(button, .back)]])
        #expect(send(processor, down, button, app: "a").isPass)
        #expect(send(processor, up, button, app: "a").isPass)
        #expect(recorder.actions.isEmpty)
    }

    @Test func suspendedPassesAndForgets() {
        let processor = recorder.buttons([mapping(3, .back)])
        _ = send(processor, .otherMouseDown, 3)
        processor.isSuspended = true
        #expect(send(processor, .otherMouseDown, 3).isPass)
        processor.isSuspended = false
        #expect(send(processor, .otherMouseUp, 3).isPass)
        #expect(recorder.actions.count == 1)
    }

    @Test func resetForgetsConsumedButtons() {
        let processor = recorder.buttons([mapping(3, .back)])
        _ = send(processor, .otherMouseDown, 3)
        processor.reset()
        #expect(send(processor, .otherMouseUp, 3).isPass)
    }
}
