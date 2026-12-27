import CoreGraphics
@testable import TuneMouse

// 이벤트는 만들기만 하고 **절대 post하지 않는다**(사용자 화면이 스크롤되거나 키가 눌린다).
// 처리기의 출력은 `Recorder`가 클로저로 가로챈다.

/// delta를 ScrollDelta를 거치지 않고 필드에서 직접 읽는다 — 테스트 대상이 자기를 검증하지 않게.
struct Raw: Equatable {
    var line: Int64
    var point: Int64
    var fixed: Double

    init(_ line: Int64, _ point: Int64, _ fixed: Double) {
        self.line = line
        self.point = point
        self.fixed = fixed
    }

    static func vertical(_ e: CGEvent) -> Raw {
        Raw(e.getIntegerValueField(.scrollWheelEventDeltaAxis1),
            e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
            e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1))
    }

    static func horizontal(_ e: CGEvent) -> Raw {
        Raw(e.getIntegerValueField(.scrollWheelEventDeltaAxis2),
            e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2),
            e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2))
    }
}

/// 비연속(휠) 스크롤 이벤트. `units: .line`이라 point = line × 10, fixed = line.
func wheel(_ vertical: Int32, _ horizontal: Int32 = 0) -> CGEvent {
    CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
            wheel1: vertical, wheel2: horizontal, wheel3: 0)!
}

func buttonEvent(_ type: CGEventType, _ button: Int64, flags: CGEventFlags = []) -> CGEvent {
    let event = CGEvent(mouseEventSource: nil, mouseType: type,
                        mouseCursorPosition: .zero, mouseButton: .center)!
    event.setIntegerValueField(.mouseEventButtonNumber, value: button)
    event.flags = flags
    return event
}

func config(_ change: (inout ScrollConfig) -> Void) -> ScrollConfig {
    var c = ScrollConfig()
    change(&c)
    return c
}

func mapping(_ button: Int64, _ preset: ActionPreset, modifiers: UInt64 = 0) -> ButtonMapping {
    ButtonMapping(trigger: ButtonTrigger(button: button, modifiers: modifiers), action: preset.action)
}

extension ProcessResult {
    var isPass: Bool { if case .passUnchanged = self { true } else { false } }
    var isDiscard: Bool { if case .discard = self { true } else { false } }
}

/// 처리기의 출력(합성 픽셀, 동작 발사)을 기록한다.
final class Recorder {
    struct Pixels: Equatable {
        var vertical: Int32
        var horizontal: Int32
    }

    var emitted: [Pixels] = []
    var animated: [Pixels] = []
    var actions: [ActionType] = []

    lazy var animator = SmoothScrollAnimator(post: { [unowned self] v, h in
        animated.append(Pixels(vertical: v, horizontal: h))
    })

    func scroll(_ global: ScrollConfig = ScrollConfig(),
                perApp: [String: ScrollConfig] = [:]) -> ScrollProcessor {
        let processor = ScrollProcessor(animator: animator, emit: { [unowned self] v, h in
            emitted.append(Pixels(vertical: v, horizontal: h))
        })
        processor.settings.global = global
        for (id, config) in perApp { processor.settings[app: id] = config }
        return processor
    }

    func buttons(_ global: [ButtonMapping] = [],
                 perApp: [String: [ButtonMapping]] = [:]) -> ButtonRemapProcessor {
        let processor = ButtonRemapProcessor(perform: { [unowned self] in actions.append($0) })
        processor.mappings = ButtonMappings(global: global, perApp: perApp)
        return processor
    }

    /// 애니메이터를 끝까지 돌려 합성된 세로 거리 합을 얻는다.
    func drainAnimation() -> Int32 {
        for _ in 0..<1000 { animator.tick() }
        return animated.reduce(0) { $0 + $1.vertical }
    }
}
