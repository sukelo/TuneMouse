import CoreGraphics

/// 휠 이벤트의 delta 값 — 축 2개 × (line, point, fixed).
/// **CGEvent의 스크롤 delta 필드를 읽고 쓰는 코드는 여기 하나뿐이다.**
struct ScrollDelta: Equatable, CustomStringConvertible {
    struct Axis: Equatable {
        var line: Int64 = 0
        var point: Int64 = 0
        var fixed: Double = 0

        mutating func negate() {
            line = -line
            point = -point
            fixed = -fixed
        }
    }

    var vertical = Axis()
    var horizontal = Axis()

    init(vertical: Axis = Axis(), horizontal: Axis = Axis()) {
        self.vertical = vertical
        self.horizontal = horizontal
    }

    init(event: CGEvent) {
        vertical = Self.read(event, .vertical)
        horizontal = Self.read(event, .horizontal)
    }

    /// 축마다 **line → point → fixed 순서를 지켜야 한다.** line 필드를 쓰면 macOS가 point/fixed를
    /// line에서 다시 계산해 덮어쓰므로, line을 나중에 쓰면 먼저 쓴 값이 사라진다. 같은 이유로
    /// 읽기는 쓰기 전에 전부 끝내야 한다(쓴 뒤 읽으면 재계산된 값을 한 번 더 가공하게 된다).
    func write(to event: CGEvent) {
        Self.write(vertical, to: event, .vertical)
        Self.write(horizontal, to: event, .horizontal)
    }

    var description: String {
        func text(_ a: Axis) -> String { "\(a.line)/\(a.point)/\(String(format: "%.2f", a.fixed))" }
        return "v(\(text(vertical))) h(\(text(horizontal)))"
    }

    private struct Fields {
        let line, point, fixed: CGEventField

        static let vertical = Fields(line: .scrollWheelEventDeltaAxis1,
                                     point: .scrollWheelEventPointDeltaAxis1,
                                     fixed: .scrollWheelEventFixedPtDeltaAxis1)
        static let horizontal = Fields(line: .scrollWheelEventDeltaAxis2,
                                       point: .scrollWheelEventPointDeltaAxis2,
                                       fixed: .scrollWheelEventFixedPtDeltaAxis2)
    }

    private enum Direction {
        case vertical, horizontal
        var fields: Fields { self == .vertical ? .vertical : .horizontal }
    }

    private static func read(_ event: CGEvent, _ direction: Direction) -> Axis {
        let f = direction.fields
        return Axis(line: event.getIntegerValueField(f.line),
                    point: event.getIntegerValueField(f.point),
                    fixed: event.getDoubleValueField(f.fixed))
    }

    private static func write(_ axis: Axis, to event: CGEvent, _ direction: Direction) {
        let f = direction.fields
        event.setIntegerValueField(f.line, value: axis.line)
        event.setIntegerValueField(f.point, value: axis.point)
        event.setDoubleValueField(f.fixed, value: axis.fixed)
    }
}
