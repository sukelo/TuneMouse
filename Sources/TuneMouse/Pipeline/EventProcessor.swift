import CoreGraphics

/// 이벤트 처리 결과.
enum ProcessResult {
    case passUnchanged          // 원본 통과. **in-place 수정(필드 변경)도 이 케이스** — 동일 객체라 소유권 이동 없음
    case discard                // 이벤트 소비(재전송 안 함)
}

/// EventTapController가 호출하는 단일 진입점. `EventPipeline` 이 구현한다.
protocol EventProcessor: AnyObject {
    func process(type: CGEventType, event: CGEvent) -> ProcessResult
    /// 처리 중이던 상태(소비한 버튼, 잔차, 애니메이션)를 모두 버린다. 탭을 해제하거나 가공을 멈출 때 불린다.
    func reset()
}
