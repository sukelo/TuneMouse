import Foundation

/// 버튼 트리거: 버튼 번호 + 요구 modifier(CGEventFlags rawValue의 device-independent 부분).
struct ButtonTrigger: Codable, Equatable {
    var button: Int64
    var modifiers: UInt64 = 0
}

extension ButtonTrigger {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(button: try c.decode(Int64.self, forKey: .button))
        // `read`를 쓰지 않는다: 못 읽는 modifier를 0으로 바꾸면 다른 트리거가 된다(⇧+버튼 → 버튼).
        // 읽기에 실패하면 그 매핑만 버려진다.
        modifiers = try c.decodeIfPresent(UInt64.self, forKey: .modifiers) ?? modifiers
    }
}

/// 버튼 번호(CGEvent 0-based) → 사람이 읽는 이름. 옆 버튼의 흔한 용도까지 힌트로.
enum MouseButtonNames {
    static func name(_ n: Int) -> String {
        switch n {
        case 2: return "휠 클릭"
        case 3: return "옆 버튼 ①"
        case 4: return "옆 버튼 ②"
        default: return "버튼 \(n)"
        }
    }

    static func hint(_ n: Int) -> String? {
        switch n {
        case 2: return "휠(가운데) 클릭"
        case 3: return "보통 ‘뒤로’ 버튼"
        case 4: return "보통 ‘앞으로’ 버튼"
        default: return nil
        }
    }
}
