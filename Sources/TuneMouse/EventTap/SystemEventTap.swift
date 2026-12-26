import CoreGraphics
import Foundation

/// 실제 CGEvent 탭. 만든 스레드의 런루프에 붙으므로 콜백도 그 스레드(탭 스레드)에서 온다.
final class SystemEventTap: InstalledTap {
    private let port: CFMachPort
    private let source: CFRunLoopSource?
    private let runLoop: CFRunLoop?
    /// 콜백에 넘긴 포인터의 수명: 탭이 붙어 있는 동안 컨트롤러가 해제되면 C 콜백에서
    /// use-after-free가 된다. 설치할 때 +1 해 두고 `remove()`에서 푼다.
    private let controller: Unmanaged<EventTapController>

    /// 관심 이벤트: 스크롤 + **추가 버튼(2번 이상)** 만.
    /// 좌/우 클릭과 그 드래그는 매핑 대상이 아니므로(ButtonRemapProcessor가 button >= 2만 처리)
    /// 아예 캡처하지 않는다 — 드래그 중 핫패스 부하를 없애고, 좌클릭이 소비될 여지를 원천 차단.
    private static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .scrollWheel,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged
        ]
        return types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    }()

    /// 탭 생성 + 런루프 등록 + 활성화. 권한이 없으면 nil.
    init?(controller: EventTapController) {
        let retained = Unmanaged.passRetained(controller)
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: eventTapCallback,
            userInfo: retained.toOpaque()
        ) else {
            retained.release()
            Log.tap.error("CGEvent.tapCreate 실패 — 접근성 권한 미허용 가능성")
            return nil
        }

        self.port = port
        self.controller = retained
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        runLoop = CFRunLoopGetCurrent()
        CFRunLoopAddSource(runLoop, source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Log.tap.notice("이벤트 탭 설치됨")
    }

    var isEnabled: Bool { CGEvent.tapIsEnabled(tap: port) }

    func enable() { CGEvent.tapEnable(tap: port, enable: true) }

    /// 비활성화 + 런루프에서 제거 + 무효화. 한 번만 부른다.
    func remove() {
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(runLoop, source, .commonModes)
        CFMachPortInvalidate(port)
        controller.release()
        Log.tap.notice("이벤트 탭 해제됨")
    }
}

/// C 콜백 트램펄린. `@convention(c)` 호환을 위해 컨텍스트를 캡처하지 않고,
/// refcon으로 받은 포인터에서 컨트롤러를 복원해 위임한다.
private func eventTapCallback(proxy: CGEventTapProxy,
                              type: CGEventType,
                              event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<EventTapController>.fromOpaque(refcon).takeUnretainedValue()
    return controller.handle(type: type, event: event)
}
