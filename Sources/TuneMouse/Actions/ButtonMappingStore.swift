import Foundation

/// 단일 매핑: 트리거 → 동작.
struct ButtonMapping: Codable, Equatable, Identifiable {
    var id = UUID()
    var trigger: ButtonTrigger
    var action: ActionType
}

/// 글로벌 + 앱별 오버라이드 구조. 앱별 매핑은 **지정한 버튼만** 글로벌을 덮어쓴다.
struct ButtonMappings: Codable, Equatable, DefaultInitializable {
    var global: [ButtonMapping] = []
    var perApp: [String: [ButtonMapping]] = [:]

    /// 매핑 추가(`bundleID` nil = 글로벌). 같은 범위에 같은 트리거가 있으면 교체한다.
    mutating func add(_ mapping: ButtonMapping, bundleID: String?) {
        var list = bundleID.map { perApp[$0] ?? [] } ?? global
        let index = list.firstIndex { $0.trigger == mapping.trigger } ?? list.endIndex
        list.removeAll { $0.trigger == mapping.trigger }
        list.insert(mapping, at: index) // index 앞에는 같은 트리거가 없어 범위를 벗어나지 않는다
        if let bundleID {
            perApp[bundleID] = list
        } else {
            global = list
        }
    }

    /// 눌린 버튼에 적용할 매핑. 앱 → 글로벌 순.
    /// 앱별 매핑이 하나도 없으면 `bundleID`를 평가하지 않는다(핫패스에서 앱 조회 생략).
    func mapping(button: Int64, modifiers: UInt64, bundleID: @autoclosure () -> String?) -> ButtonMapping? {
        if !perApp.isEmpty, let id = bundleID(), let list = perApp[id],
           let found = Self.match(list, button: button, modifiers: modifiers) {
            return found
        }
        return Self.match(global, button: button, modifiers: modifiers)
    }

    /// modifier 조합이 정확히 일치하는 매핑을 우선, 없으면 modifier 없는 매핑으로 폴백.
    /// 폴백이 없으면 Shift 등을 누른 채 옆버튼을 눌렀을 때 매핑이 조용히 안 먹는다
    /// (현재 UI는 trigger.modifiers를 항상 0으로 만든다).
    /// 예전 저장본에 같은 트리거가 겹쳐 있으면 나중에 추가한 것이 사용자의 마지막 의도다.
    private static func match(_ list: [ButtonMapping], button: Int64, modifiers: UInt64) -> ButtonMapping? {
        list.last { $0.trigger == ButtonTrigger(button: button, modifiers: modifiers) }
            ?? list.last { $0.trigger == ButtonTrigger(button: button) }
    }
}

/// 버튼 매핑의 영속화 + 관찰 가능 상태.
@MainActor
final class ButtonMappingStore: ObservableObject {
    @Published var mappings: ButtonMappings {
        didSet { save() }
    }

    private let key = "buttonMappings"

    init() {
        mappings = SettingsStorage.load(ButtonMappings.self, key: key, label: "버튼 매핑")
    }

    private func save() {
        SettingsStorage.save(mappings, key: key, label: "버튼 매핑")
    }
}
