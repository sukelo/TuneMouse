import CoreGraphics

/// 휠 이벤트 처리: 값을 한 번 읽고 → 엔진이 계산하고 → 결과를 한 번 실행한다.
/// (연속 스크롤은 탭에서 이미 우회되어 여기 도달하지 않음 → 합성 스트림 재처리 없음.)
final class ScrollProcessor {
    var settings = ScrollSettings()

    private var engine = ScrollEngine()
    private let animator: SmoothScrollAnimator
    private let emit: (Int32, Int32) -> Void
    private let logsEvents: Bool

    init(animator: SmoothScrollAnimator = SmoothScrollAnimator(),
         emit: @escaping (Int32, Int32) -> Void = ContinuousScroll.poster(),
         logsEvents: Bool = false) {
        self.animator = animator
        self.emit = emit
        self.logsEvents = logsEvents
    }

    /// `bundleID`는 커서 아래 앱. 앱별 규칙이 있을 때만 평가된다.
    func process(_ event: CGEvent, bundleID: @autoclosure () -> String?) -> ProcessResult {
        var target: String?
        let config = settings.resolved(forBundleID: { target = bundleID(); return target }())
        let input = ScrollDelta(event: event)
        let output = config.map { engine.process(input, config: $0) } ?? .passThrough // nil = 끈 앱

        if logsEvents {
            Log.tap.debug("scroll \(input.description, privacy: .public) → \(String(describing: output), privacy: .public) app=\(target ?? "-", privacy: .public)")
        }

        switch output {
        case .passThrough:
            return .passUnchanged
        case .rewrite(let delta):
            delta.write(to: event)
            return .passUnchanged
        case .emit(let vertical, let horizontal):
            emit(vertical, horizontal)
            return .discard
        case .animate(let vertical, let horizontal, let fraction):
            animator.add(vertical: vertical, horizontal: horizontal, fraction: fraction)
            return .discard
        }
    }

    /// 잔차와 진행 중인 애니메이션을 버린다.
    func reset() {
        engine.reset()
        animator.reset()
    }
}
