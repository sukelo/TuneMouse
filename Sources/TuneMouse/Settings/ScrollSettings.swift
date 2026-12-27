import Foundation

/// 스크롤 설정 값 묶음(글로벌 기본 또는 앱별 설정에 공통).
struct ScrollConfig: Codable, Equatable {
    /// 숫자 값의 범위 — 편집기의 슬라이더와 저장본 읽기가 함께 쓴다.
    enum Limits {
        static let speed = 0.25...5.0
        static let pixelsPerNotch = 10.0...120.0
        static let smoothStep = 20.0...200.0
        static let smoothness = 0.0...1.0
    }

    var invertVertical = false
    var invertHorizontal = false
    var speedMultiplier = 1.0

    // 가속 제거 (선형 스크롤) — true면 OS 휠 가속 곡선을 버리고 노치당 고정 거리로 덮어쓴다.
    var linearScroll = false
    var pixelsPerNotch = 40.0   // 노치당 픽셀(linearScroll일 때만 사용)

    // 부드러운 스크롤 (Phase 4)
    var smoothEnabled = false
    var smoothStep = 60.0       // 노치당 픽셀 거리
    var smoothness = 0.5        // 0..1, 높을수록 부드럽고 길게
}

extension ScrollConfig {
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try c.read(.invertVertical, into: &invertVertical)
        try c.read(.invertHorizontal, into: &invertHorizontal)
        try c.read(.speedMultiplier, into: &speedMultiplier, in: Limits.speed)
        try c.read(.linearScroll, into: &linearScroll)
        try c.read(.pixelsPerNotch, into: &pixelsPerNotch, in: Limits.pixelsPerNotch)
        try c.read(.smoothEnabled, into: &smoothEnabled)
        try c.read(.smoothStep, into: &smoothStep, in: Limits.smoothStep)
        try c.read(.smoothness, into: &smoothness, in: Limits.smoothness)
    }
}

/// 글로벌 기본 + 앱별 규칙(SPEC의 데이터 모델 원칙). 앱별 규칙은 **여기 메서드로만** 바꾼다.
struct ScrollSettings: Codable, Equatable, DefaultInitializable {
    var global = ScrollConfig()
    /// bundleID → 그 앱의 설정. 글로벌을 통째로 대체한다.
    private(set) var perApp: [String: ScrollConfig] = [:]
    /// 스크롤을 가공하지 않는 앱. 값과 따로 두어, 다시 켜면 원래 설정으로 돌아간다.
    private(set) var offApps: Set<String> = []

    /// 적용할 설정. nil = 이 앱의 스크롤은 가공하지 않는다.
    /// 앱별 규칙이 하나도 없으면 `bundleID`를 **평가하지 않는다** — 커서-앱 창 조회
    /// (WindowServer 동기 IPC)를 핫패스에서 건너뛰기 위한 안전 요구사항.
    func resolved(forBundleID bundleID: @autoclosure () -> String?) -> ScrollConfig? {
        guard !perApp.isEmpty || !offApps.isEmpty, let id = bundleID() else { return global }
        return self[isOff: id] ? nil : self[app: id]
    }

    /// 규칙이 있는 앱(따로 설정했거나 끈 앱), 정렬.
    var appIDs: [String] { offApps.union(perApp.keys).sorted() }

    /// 읽기: 따로 설정한 것이 없으면 글로벌. 쓰기: 그 앱만의 설정이 된다.
    subscript(app id: String) -> ScrollConfig {
        get { perApp[id] ?? global }
        set { perApp[id] = newValue }
    }

    subscript(isOff id: String) -> Bool {
        get { offApps.contains(id) }
        set {
            if newValue {
                offApps.insert(id)
            } else {
                offApps.remove(id)
            }
        }
    }

    /// 지금의 글로벌을 복사해 시작한다(대체 모델 → "같게 두고 다른 것만 수정"). 이미 있으면 그대로.
    mutating func addApp(_ id: String) {
        if perApp[id] == nil { perApp[id] = global }
    }

    /// 설정과 끔을 모두 지운다.
    mutating func removeApp(_ id: String) {
        perApp[id] = nil
        offApps.remove(id)
    }
}

extension ScrollSettings {
    /// 예전 저장본은 "끔"이 앱 설정 값의 하나였다.
    private struct SavedApp: Decodable {
        private enum LegacyKeys: String, CodingKey { case passthrough }

        let config: ScrollConfig
        var wasOff = false

        init(from decoder: Decoder) throws {
            config = try ScrollConfig(from: decoder)
            try decoder.container(keyedBy: LegacyKeys.self).read(.passthrough, into: &wasOff)
        }
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try c.read(.global, into: &global)

        var savedOff: [Readable<String>] = []
        try c.read(.offApps, into: &savedOff)
        offApps = Set(savedOff.compactMap(\.value))

        var savedApps: [String: Readable<SavedApp>] = [:]
        try c.read(.perApp, into: &savedApps)
        for (id, app) in savedApps.compactMapValues(\.value) {
            if app.wasOff {
                offApps.insert(id)
                // 끄려고 복사해 둔 것뿐이면 버린다 — 다시 켰을 때 지금의 글로벌을 따른다.
                if app.config == global { continue }
            }
            perApp[id] = app.config
        }
    }
}

/// 스크롤 설정의 영속화(UserDefaults + JSON) + 관찰 가능 상태.
@MainActor
final class ScrollSettingsStore: ObservableObject {
    @Published var settings: ScrollSettings {
        didSet { save() }
    }

    private let key = "scrollSettings"

    init() {
        settings = SettingsStorage.load(ScrollSettings.self, key: key, label: "스크롤 설정")
    }

    private func save() {
        SettingsStorage.save(settings, key: key, label: "스크롤 설정")
    }
}
