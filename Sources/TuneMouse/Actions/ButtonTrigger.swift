import Foundation

/// 버튼 트리거: 버튼 번호 + 요구 modifier(CGEventFlags rawValue의 device-independent 부분).
struct ButtonTrigger: Codable, Equatable {
    var button: Int64
    var modifiers: UInt64 = 0
}
