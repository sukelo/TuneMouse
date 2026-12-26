import os

/// "지금 이벤트를 가공해도 되는가". 메인이 쓰고 탭 스레드가 읽는다.
/// 끌 때 탭 해제 명령보다 먼저 내려가므로, 탭 스레드가 바빠도 끄기가 바로 먹는다.
final class EngageSwitch: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    var isOn: Bool { state.withLock { $0 } }

    func set(_ on: Bool) { state.withLock { $0 = on } }
}
