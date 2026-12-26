/// 스크롤 엔진이 내린 결정. 실행은 `ScrollProcessor`가 한다.
enum ScrollOutput: Equatable {
    /// 원본 그대로.
    case passThrough
    /// 원본의 delta를 이 값으로 바꿔 통과.
    case rewrite(ScrollDelta)
    /// 원본을 버리고 픽셀 이벤트를 즉시 합성.
    case emit(vertical: Int32, horizontal: Int32)
    /// 원본을 버리고 픽셀 거리를 애니메이터에 넘긴다. `fraction` = 프레임당 소진 비율.
    case animate(vertical: Double, horizontal: Double, fraction: Double)
}

/// 스크롤 계산. CGEvent를 모르는 순수 로직 — 입력 값과 설정만으로 결과를 정한다.
/// 상태는 line 반올림 잔차뿐.
struct ScrollEngine {
    private var residualVertical = 0.0
    private var residualHorizontal = 0.0

    mutating func process(_ delta: ScrollDelta, config: ScrollConfig) -> ScrollOutput {
        guard !config.passthrough, Self.changesScroll(config) else { return .passThrough }

        var delta = delta
        if config.invertVertical { delta.vertical.negate() }
        if config.invertHorizontal { delta.horizontal.negate() }

        // 균일/부드러움은 휠 노치(line)를 픽셀 거리로 바꾼다. line이 없는 이벤트는 아래 배율 경로.
        if config.smoothEnabled || config.linearScroll,
           delta.vertical.line != 0 || delta.horizontal.line != 0 {
            return Self.notched(delta, config: config)
        }

        Self.scale(&delta.vertical, by: config.speedMultiplier, residual: &residualVertical)
        Self.scale(&delta.horizontal, by: config.speedMultiplier, residual: &residualHorizontal)
        return .rewrite(delta)
    }

    mutating func reset() {
        residualVertical = 0
        residualHorizontal = 0
    }

    private static func changesScroll(_ c: ScrollConfig) -> Bool {
        c.invertVertical || c.invertHorizontal || c.speedMultiplier != 1.0
            || c.linearScroll || c.smoothEnabled
    }

    /// 비연속(휠) 이벤트는 앱이 line만 honor하는 경우가 많아, 필드를 고치는 대신 연속 픽셀로 합성한다.
    private static func notched(_ delta: ScrollDelta, config: ScrollConfig) -> ScrollOutput {
        // 균일 스크롤은 OS가 가속한 line 크기를 버리고 방향(±1)만 쓴다.
        func notches(_ line: Int64) -> Double { Double(config.linearScroll ? line.signum() : line) }
        let vertical = notches(delta.vertical.line)
        let horizontal = notches(delta.horizontal.line)

        if config.smoothEnabled {
            // 실수 그대로 넘긴다 — 정수로 깎으면 느린 속도에서 노치가 사라진다.
            let distance = config.speedMultiplier * config.smoothStep
            return .animate(vertical: vertical * distance,
                            horizontal: horizontal * distance,
                            fraction: fraction(smoothness: config.smoothness))
        }

        // 균일만: 노치당 거리가 늘 같아야 하므로 잔차를 넣지 않는다. 움직인 노치는 최소 1px.
        func pixels(_ notch: Double) -> Int32 {
            let px = (notch * config.speedMultiplier * config.pixelsPerNotch).rounded()
            return Int32(px == 0 ? notch : px)
        }
        return .emit(vertical: pixels(vertical), horizontal: pixels(horizontal))
    }

    /// line은 정수라 분수 배율의 나머지를 잔차로 누적한다(0.5배에서 두 칸에 한 번은 움직이게).
    private static func scale(_ axis: inout ScrollDelta.Axis, by multiplier: Double, residual: inout Double) {
        if axis.line != 0 {
            // 스크롤 방향이 바뀌면 반대 방향 잔차를 버린다(첫 틱이 먹히는 문제 방지)
            if residual != 0, (axis.line < 0) != (residual < 0) {
                residual = 0
            }
            let scaled = Double(axis.line) * multiplier + residual
            let whole = scaled.rounded(.towardZero)
            residual = scaled - whole
            axis.line = Int64(whole)
        }
        axis.point = Int64((Double(axis.point) * multiplier).rounded())
        axis.fixed *= multiplier
    }

    /// smoothness(0..1, 높을수록 부드러움) → 프레임당 소진 비율(0.35 거침 .. 0.08 부드러움).
    private static func fraction(smoothness: Double) -> Double {
        0.35 - 0.27 * max(0, min(1, smoothness))
    }
}
