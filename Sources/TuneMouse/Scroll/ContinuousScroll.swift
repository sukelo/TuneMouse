import CoreGraphics

/// 연속(정밀) 픽셀 스크롤 이벤트 합성.
enum ContinuousScroll {
    /// IsContinuous=1 → 탭에서 우회(재처리 없음). 우리 표식 → 이중 방어.
    static func makeEvent(vertical: Int32, horizontal: Int32, source: CGEventSource? = nil) -> CGEvent? {
        guard let event = CGEvent(
            scrollWheelEvent2Source: source,
            units: .pixel,
            wheelCount: 2,
            wheel1: vertical,
            wheel2: horizontal,
            wheel3: 0
        ) else { return nil }
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        SynthesizedEvent.mark(event)
        return event
    }

    /// 합성해 post하는 실제 출력. 테스트는 이 자리에 기록용 클로저를 넣는다.
    static func poster() -> (_ vertical: Int32, _ horizontal: Int32) -> Void {
        let source = CGEventSource(stateID: .combinedSessionState)
        return { vertical, horizontal in
            makeEvent(vertical: vertical, horizontal: horizontal, source: source)?
                .post(tap: .cgSessionEventTap)
        }
    }
}
