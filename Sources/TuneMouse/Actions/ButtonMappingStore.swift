import Foundation

/// 단일 매핑: 트리거 → 동작.
struct ButtonMapping: Codable, Equatable, Identifiable {
    var id = UUID()
    var trigger: ButtonTrigger
    var action: ActionType
}

/// 글로벌 + 앱별 오버라이드 구조. 앱별 매핑은 **지정한 버튼만** 글로벌을 덮어쓴다.
/// 매핑은 **여기 메서드로만** 바꾼다. 매핑이 없는 앱은 남기지 않는다.
struct ButtonMappings: Codable, Equatable, DefaultInitializable {
    private(set) var global: [ButtonMapping] = []
    private(set) var perApp: [String: [ButtonMapping]] = [:]

    init() {}

    /// 저장본 읽기가 쓰는 생성자(테스트도 쓴다). 겹친 트리거는 그대로 두고(예전 저장본) 빈 앱은 버린다.
    init(global: [ButtonMapping], perApp: [String: [ButtonMapping]] = [:]) {
        setList(global, bundleID: nil)
        for (bundleID, list) in perApp { setList(list, bundleID: bundleID) }
    }

    /// 매핑 추가(`bundleID` nil = 글로벌). 같은 범위에 같은 트리거가 있으면 교체한다.
    mutating func add(_ mapping: ButtonMapping, bundleID: String?) {
        var list = list(bundleID)
        let index = list.firstIndex { $0.trigger == mapping.trigger } ?? list.endIndex
        list.removeAll { $0.trigger == mapping.trigger }
        list.insert(mapping, at: index) // index 앞에는 같은 트리거가 없어 범위를 벗어나지 않는다
        setList(list, bundleID: bundleID)
    }

    /// 그 범위(`bundleID` nil = 글로벌)에서만 지운다.
    mutating func remove(_ id: ButtonMapping.ID, bundleID: String?) {
        setList(list(bundleID).filter { $0.id != id }, bundleID: bundleID)
    }

    var isEmpty: Bool { global.isEmpty && perApp.isEmpty }

    private func list(_ bundleID: String?) -> [ButtonMapping] {
        bundleID.map { perApp[$0] ?? [] } ?? global
    }

    private mutating func setList(_ list: [ButtonMapping], bundleID: String?) {
        if let bundleID {
            perApp[bundleID] = list.isEmpty ? nil : list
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

extension ButtonMappings {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var savedGlobal: [Readable<ButtonMapping>] = []
        var savedApps: [String: Readable<[Readable<ButtonMapping>]>] = [:]
        try c.read(.global, into: &savedGlobal)
        try c.read(.perApp, into: &savedApps)
        self.init(global: savedGlobal.compactMap(\.value),
                  perApp: savedApps.compactMapValues { $0.value?.compactMap(\.value) })
    }
}

extension ButtonMapping {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(trigger: try c.decode(ButtonTrigger.self, forKey: .trigger),
                  action: try c.decode(ActionType.self, forKey: .action))
        try c.read(.id, into: &id)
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
