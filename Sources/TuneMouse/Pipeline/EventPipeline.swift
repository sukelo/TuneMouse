import CoreGraphics

/// EventTapController가 쓰는 단일 `EventProcessor`. 이벤트 종류로 스크롤/버튼을 나눈다.
///
/// 앱별 오버라이드의 대상 앱은 종류마다 다르다: 스크롤은 커서 아래 창으로 라우팅되므로 **커서 아래 앱**,
/// 버튼은 **포커스 앱**. 조회는 처리기가 필요할 때만 평가한다(오버라이드가 없으면 조회 없음).
final class EventPipeline: EventProcessor {
    private let scroll: ScrollProcessor
    private let buttons: ButtonRemapProcessor
    private let appUnderCursor: (CGPoint) -> String?
    private let frontmostApp: () -> String?

    init(scroll: ScrollProcessor,
         buttons: ButtonRemapProcessor,
         appUnderCursor: @escaping (CGPoint) -> String?,
         frontmostApp: @escaping () -> String?) {
        self.scroll = scroll
        self.buttons = buttons
        self.appUnderCursor = appUnderCursor
        self.frontmostApp = frontmostApp
    }

    func process(type: CGEventType, event: CGEvent) -> ProcessResult {
        if type == .scrollWheel {
            return scroll.process(event, bundleID: appUnderCursor(event.location))
        }
        return buttons.process(type: type, event: event, bundleID: frontmostApp())
    }

    func reset() {
        scroll.reset()
        buttons.reset()
    }
}
