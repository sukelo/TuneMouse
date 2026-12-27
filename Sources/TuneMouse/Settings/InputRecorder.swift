import AppKit
import Carbon.HIToolbox
import Combine

/// 녹화 모드에서 다음 입력 하나를 잡아 값으로 바꾼다. 설정창이 키 윈도우일 때 local monitor로 동작.
///
/// 창이 닫히거나 포커스를 잃으면 **스스로 멈춘다.** 이게 없으면 모니터가 살아남는다. 모니터는 이벤트를
/// `nil`로 소비하므로, 단축키 녹화 중 설정창을 닫으면 **그 뒤 앱의 모든 키 입력이 삼켜진다**.
/// (설정창은 `isReleasedWhenClosed = false`로 캐시되어 녹화기가 계속 살아 있다.)
@MainActor
final class InputRecorder<Value>: ObservableObject {
    /// 잡아 둔 값. 녹화를 취소하면 전의 값이 남는다.
    @Published var value: Value?
    @Published private(set) var isRecording = false

    private let events: NSEvent.EventTypeMask
    private let convert: (NSEvent) -> Value?
    private var monitor: Any?
    private var lifecycle: AnyCancellable?

    /// `convert`가 nil을 돌려주면 취소다.
    init(events: NSEvent.EventTypeMask, convert: @escaping (NSEvent) -> Value?) {
        self.events = events
        self.convert = convert
    }

    func start() {
        guard !isRecording else { return }
        isRecording = true
        let center = NotificationCenter.default
        lifecycle = center.publisher(for: NSWindow.willCloseNotification)
            .merge(with: center.publisher(for: NSWindow.didResignKeyNotification))
            .sink { [weak self] _ in self?.stop() }
        monitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            self?.capture(event)
            return nil // 이벤트 소비(삑 소리/입력 방지)
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        lifecycle = nil
        isRecording = false
    }

    private func capture(_ event: NSEvent) {
        if let captured = convert(event) { value = captured }
        stop()
    }
}

extension InputRecorder where Value == KeyCombo {
    /// 다음 keyDown → 단축키. Esc(modifier 없이)는 취소 — 엉뚱한 키가 저장되지 않게.
    static func shortcut() -> InputRecorder {
        InputRecorder(events: .keyDown) { event in
            var flags = CGEventFlags()
            if event.modifierFlags.contains(.command) { flags.insert(.maskCommand) }
            if event.modifierFlags.contains(.control) { flags.insert(.maskControl) }
            if event.modifierFlags.contains(.option) { flags.insert(.maskAlternate) }
            if event.modifierFlags.contains(.shift) { flags.insert(.maskShift) }
            if Int(event.keyCode) == kVK_Escape && flags.isEmpty { return nil }
            return KeyCombo(keyCode: Int(event.keyCode), modifiers: flags)
        }
    }
}

extension InputRecorder where Value == Int {
    /// 다음 `otherMouseDown` → 버튼 번호(휠클릭=2, 옆버튼=3,4,…). **좌/우 클릭은 감시하지 않는다.**
    /// 사용자가 CG 번호 체계(0-based)를 몰라도 실제 버튼을 눌러 지정할 수 있다.
    static func mouseButton() -> InputRecorder {
        InputRecorder(events: .otherMouseDown) { $0.buttonNumber }
    }
}
