import Foundation
import os

/// 설정의 UserDefaults(JSON) 영속화 공통 처리. **저장본을 읽는 규칙은 이 파일에만 있다.**
///
/// - 없는 값은 기본값으로.
/// - 못 읽는 값은 **그것만** 버린다(`Readable`).
/// - 하나라도 못 읽었으면 원본을 `<key>.corrupted`에 백업하고 로그를 남긴다 —
///   다음 저장이 덮어쓰면 복구할 길이 없다.
///
/// 저장되는 타입은 기본값을 프로퍼티 선언에만 두고, `CodingKeys`는 컴파일러가 만들게 하며(새 항목이
/// 저장에서 빠지지 않는다), 확장의 `init(from:)`에서 `read`로 덮어쓴다.
enum SettingsStorage {
    /// 읽기 실패 시 원본을 옮겨 둘 키의 접미사.
    private static let backupSuffix = ".corrupted"

    static func load<T: Decodable>(_ type: T.Type, key: String, label: String,
                                   from defaults: UserDefaults = .standard) -> T where T: DefaultInitializable {
        guard let data = defaults.data(forKey: key) else {
            return T() // 최초 실행 — 정상 경로
        }
        let unreadable = UnreadableValues()
        let decoder = JSONDecoder()
        decoder.userInfo[UnreadableValues.userInfoKey] = unreadable

        var loaded = T()
        do {
            loaded = try decoder.decode(T.self, from: data)
        } catch {
            unreadable.add("전체(\(error.localizedDescription))")
        }

        if !unreadable.entries.isEmpty {
            let backupKey = key + backupSuffix
            defaults.set(data, forKey: backupKey)
            Log.app.error("""
                \(label, privacy: .public) 읽기 실패: \(unreadable.entries.joined(separator: ", "), privacy: .public) — \
                읽지 못한 값은 빼고 시작합니다. 원본은 '\(backupKey, privacy: .public)' 키에 보존했습니다.
                """)
        }
        return loaded
    }

    static func save<T: Encodable>(_ value: T, key: String, label: String, to defaults: UserDefaults = .standard) {
        do {
            defaults.set(try JSONEncoder().encode(value), forKey: key)
        } catch {
            Log.app.error("\(label, privacy: .public) 저장 실패 — 변경이 유지되지 않습니다: \(error.localizedDescription, privacy: .public)")
        }
    }
}

/// 기본값으로 생성 가능한 설정 타입(읽기 실패 시 폴백에 필요).
protocol DefaultInitializable {
    init()
}

/// 읽지 못하고 버린 값의 위치. `JSONDecoder.userInfo`로 넘긴다(`Sendable`이어야 한다).
final class UnreadableValues: Sendable {
    static let userInfoKey = CodingUserInfoKey(rawValue: "unreadableValues")!

    private let state = OSAllocatedUnfairLock(initialState: [String]())

    var entries: [String] { state.withLock { $0 } }

    func add(_ entry: String) { state.withLock { $0.append(entry) } }
}

/// 못 읽으면 nil이 되는 값. 못 읽은 사실은 `UnreadableValues`에 남는다.
struct Readable<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        do {
            value = try decoder.singleValueContainer().decode(Value.self)
        } catch {
            value = nil
            let unreadable = decoder.userInfo[UnreadableValues.userInfoKey] as? UnreadableValues
            unreadable?.add(decoder.codingPath.map(\.stringValue).joined(separator: "."))
        }
    }
}

extension KeyedDecodingContainer {
    /// 읽을 수 있는 값이 저장돼 있을 때만 덮어쓴다. 아니면 `target`(기본값)이 그대로 남는다.
    func read<Value: Decodable>(_ key: Key, into target: inout Value) throws {
        if let saved = try decodeIfPresent(Readable<Value>.self, forKey: key)?.value { target = saved }
    }

    /// 숫자는 범위로 자른다 — 저장본은 손으로 고칠 수 있고, 하류에서 정수 변환이 일어난다.
    func read(_ key: Key, into target: inout Double, in range: ClosedRange<Double>) throws {
        try read(key, into: &target)
        target = min(max(target, range.lowerBound), range.upperBound)
    }
}
