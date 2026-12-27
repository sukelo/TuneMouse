import CoreGraphics
import Foundation

/// 부드러운 스크롤 애니메이터. 축별 잔여 거리(픽셀)를 누적하고, 탭 스레드 런루프의 타이머(~60Hz)로
/// 매 프레임 일부를 소진하며 **연속(픽셀) 스크롤 이벤트**를 합성·post 한다.
///
/// 합성 이벤트는 IsContinuous=1 → 우리 탭에서 파이프라인을 우회(재진입/이중 처리 없음).
/// 입력(add)과 타이머 모두 `add`를 부른 스레드(탭 스레드)에서 동작한다.
final class SmoothScrollAnimator: NSObject {
    /// 프레임당 소진 비율(작을수록 부드럽고 길다).
    private var perTickFraction = 0.2

    private var remainingV = 0.0
    private var remainingH = 0.0
    private var timer: Timer?
    private let isEngaged: () -> Bool
    private let post: (Int32, Int32) -> Void

    init(isEngaged: @escaping () -> Bool = { true },
         post: @escaping (Int32, Int32) -> Void = ContinuousScroll.poster()) {
        self.isEngaged = isEngaged
        self.post = post
        super.init()
    }

    /// 픽셀 거리(부호 포함)를 누적하고 루프를 가동한다.
    func add(vertical: Double, horizontal: Double, fraction: Double) {
        perTickFraction = fraction
        remainingV += vertical
        remainingH += horizontal
        startIfNeeded()
    }

    private func startIfNeeded() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.current.add(t, forMode: .common)
        timer = t
    }

    private func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// 기능 비활성/패닉 키에서 호출 — 잔여 거리를 버리고 즉시 멈춘다.
    /// 이게 없으면 "끔" 이후에도 합성 스크롤이 최대 1초 이상 계속 나간다.
    func reset() {
        remainingV = 0
        remainingH = 0
        stop()
    }

    /// 한 프레임. 타이머가 부른다(테스트는 직접 부른다).
    @objc func tick() {
        // 끄기가 탭 해제보다 먼저 도착한다 — 남은 거리를 버려 "끄면 꺼진다"를 지킨다.
        guard isEngaged() else { return reset() }
        let moveV = consume(&remainingV)
        let moveH = consume(&remainingH)
        if moveV == 0 && moveH == 0 {
            stop()
            return
        }
        post(moveV, moveH)
    }

    private func consume(_ remaining: inout Double) -> Int32 {
        if abs(remaining) < 0.5 { remaining = 0; return 0 }
        var move = remaining * perTickFraction
        if abs(move) < 1 { move = remaining > 0 ? 1 : -1 } // 꼬리 구간 최소 1px 보장
        let stepInt = move.rounded(.towardZero)
        remaining -= stepInt
        // 거리가 말도 안 되게 쌓여도 변환이 트랩(크래시)하지 않게 끝값으로 자른다.
        return Int32(max(Double(Int32.min), min(Double(Int32.max), stepInt)))
    }
}
