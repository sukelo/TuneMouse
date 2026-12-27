import Foundation
import Testing
@testable import TuneMouse

private let key = "settings"

/// 겹치지 않는 임시 suite에서 실제 저장 경로를 지난다. 끝나면 지운다.
/// suite 이름을 임시 폴더의 절대 경로로 둔다 — 이름만 주면 지워도 `~/Library/Preferences`에 빈 plist가 남는다.
private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let suite = FileManager.default.temporaryDirectory
        .appendingPathComponent("com.tunemouse.tests.\(UUID().uuidString)").path
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(atPath: suite + ".plist")
    }
    try body(defaults)
}

private func load<T: Decodable & DefaultInitializable>(_ type: T.Type, _ defaults: UserDefaults) -> T {
    SettingsStorage.load(type, key: key, label: "테스트", from: defaults)
}

private func store(_ json: String, _ defaults: UserDefaults) -> Data {
    let data = Data(json.utf8)
    defaults.set(data, forKey: key)
    return data
}

private func backup(_ defaults: UserDefaults) -> Data? {
    defaults.data(forKey: key + ".corrupted")
}

private func object(_ value: some Encodable) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
}

private func decode<T: Decodable>(_ type: T.Type, _ object: [String: Any]) throws -> T {
    try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
}

private func mappingJSON(button: Int, keyCode: Int = 33, action: String = "keystroke") -> String {
    """
    {"id":"\(UUID().uuidString)","trigger":{"button":\(button),"modifiers":0},
     "action":{"\(action)":{"_0":{"keyCode":\(keyCode),"modifiers":1048576}}}}
    """
}

// MARK: - 저장되는 타입의 표본 — 둘은 **모든 저장 키의 값이 서로 다르다**

private let configs = (
    config {
        $0.invertVertical = true
        $0.invertHorizontal = true
        $0.speedMultiplier = 2
        $0.linearScroll = true
        $0.pixelsPerNotch = 50
        $0.smoothEnabled = true
        $0.smoothStep = 70
        $0.smoothness = 0.7
    },
    ScrollConfig()
)

private let scrollSettings = {
    var a = ScrollSettings()
    a.global = configs.0
    a[app: "a"] = configs.1
    a[isOff: "b"] = true
    var b = ScrollSettings()
    b.global = configs.1
    b[app: "c"] = configs.0
    b[isOff: "d"] = true
    return (a, b)
}()

private let triggers = (ButtonTrigger(button: 3, modifiers: 1), ButtonTrigger(button: 4))
private let buttonMappings = (
    ButtonMapping(trigger: triggers.0, action: ActionPreset.back.action),
    ButtonMapping(trigger: triggers.1, action: ActionPreset.forward.action)
)
private let mappingSets = (
    ButtonMappings(global: [buttonMappings.0], perApp: ["a": [buttonMappings.1]]),
    ButtonMappings(global: [buttonMappings.1], perApp: ["b": [buttonMappings.0]])
)

@Suite struct SettingsStorageTests {
    // MARK: 항목을 더하다 빠뜨리면 걸리는 검사

    /// 하나씩 빼 봤을 때 읽지 못하게 되는 키.
    private func requiredKeys<T: Codable>(_ sample: T) throws -> Set<String> {
        let full = try object(sample)
        return Set(full.keys.filter { name in
            var partial = full
            partial[name] = nil
            return (try? decode(T.self, partial)) == nil
        })
    }

    @Test func olderSavesStayReadable() throws {
        #expect(try requiredKeys(configs.0) == [])
        #expect(try requiredKeys(scrollSettings.0) == [])
        #expect(try requiredKeys(mappingSets.0) == [])
        #expect(try requiredKeys(buttonMappings.0) == ["trigger", "action"])
        #expect(try requiredKeys(triggers.0) == ["button"])
    }

    private func expectDifferentEverywhere(_ a: some Any, _ b: some Any) {
        for (x, y) in zip(Mirror(reflecting: a).children, Mirror(reflecting: b).children) {
            #expect(String(describing: x.value) != String(describing: y.value),
                    "\(type(of: a)).\(x.label ?? "?"): 두 표본의 값이 같다 — 새 항목을 표본에 넣을 것")
        }
    }

    private func expectSurvives<T: Codable & Equatable>(_ sample: T) throws {
        #expect(try JSONDecoder().decode(T.self, from: JSONEncoder().encode(sample)) == sample)
    }

    private func expectStored<T: Codable & Equatable & DefaultInitializable>(_ sample: T) throws {
        try withDefaults { defaults in
            SettingsStorage.save(sample, key: key, label: "테스트", to: defaults)
            #expect(load(T.self, defaults) == sample)
            #expect(backup(defaults) == nil)
        }
    }

    @Test func everyKeySurvivesSaving() throws {
        expectDifferentEverywhere(configs.0, configs.1)
        expectDifferentEverywhere(scrollSettings.0, scrollSettings.1)
        expectDifferentEverywhere(mappingSets.0, mappingSets.1)
        expectDifferentEverywhere(buttonMappings.0, buttonMappings.1)
        expectDifferentEverywhere(triggers.0, triggers.1)

        for sample in [configs.0, configs.1] { try expectSurvives(sample) }
        for sample in [buttonMappings.0, buttonMappings.1] { try expectSurvives(sample) }
        for sample in [triggers.0, triggers.1] { try expectSurvives(sample) }
        for sample in [scrollSettings.0, scrollSettings.1] { try expectStored(sample) }
        for sample in [mappingSets.0, mappingSets.1] { try expectStored(sample) }
    }

    @Test func everyToggleShowsInSummary() throws {
        var checked = 0
        for name in try object(ScrollConfig()).keys {
            let option = try decode(ScrollConfig.self, [name: true])
            guard option != ScrollConfig() else { continue } // 켜고 끄는 옵션이 아니다
            var settings = ScrollSettings()
            settings[app: "a"] = option
            #expect(settings.summary(forApp: "a") != "원래 스크롤", "\(name)이 요약에 없다")
            checked += 1
        }
        #expect(checked >= 4)
    }

    @Test func summaryComparesWithGlobal() {
        var settings = ScrollSettings()
        settings.global = config { $0.invertVertical = true; $0.speedMultiplier = 2.5 }
        settings.addApp("same")
        settings[app: "raw"] = ScrollConfig()
        settings[isOff: "off"] = true
        #expect(settings.summary(forApp: "same") == "기본과 동일")
        #expect(settings.summary(forApp: "raw") == "원래 스크롤")
        #expect(settings.summary(forApp: "off") == "이 앱에서는 끔")
    }

    // MARK: 못 읽는 값

    @Test(arguments: [mappingJSON(button: 4, action: "launchApp"), mappingJSON(button: 4, keyCode: 70000),
                      #"{"trigger":{"button":4,"modifiers":-1},"action":{"keystroke":{"_0":{"keyCode":1,"modifiers":0}}}}"#,
                      #"{"action":{"keystroke":{"_0":{"keyCode":1,"modifiers":0}}}}"#, "null"])
    func unreadableMappingIsDroppedAlone(bad: String) throws {
        try withDefaults { defaults in
            let original = store("""
                {"global":[\(mappingJSON(button: 3)),\(bad),\(mappingJSON(button: 5))],"perApp":{}}
                """, defaults)
            let loaded = load(ButtonMappings.self, defaults)
            #expect(loaded.global.map(\.trigger.button) == [3, 5])
            #expect(backup(defaults) == original)

            SettingsStorage.save(loaded, key: key, label: "테스트", to: defaults)
            #expect(load(ButtonMappings.self, defaults) == loaded)
            #expect(backup(defaults) == original) // 정상 저장본을 읽어도 백업은 남는다
        }
    }

    @Test func unreadableAppMappingKeepsTheRest() throws {
        try withDefaults { defaults in
            let original = store("""
                {"global":[\(mappingJSON(button: 3))],
                 "perApp":{"a":[\(mappingJSON(button: 4, action: "launchApp")),\(mappingJSON(button: 5))],
                           "b":[\(mappingJSON(button: 4, action: "launchApp"))],
                           "c":7}}
                """, defaults)
            let loaded = load(ButtonMappings.self, defaults)
            #expect(loaded.global.map(\.trigger.button) == [3])
            #expect(loaded.perApp.mapValues { $0.map(\.trigger.button) } == ["a": [5]])
            #expect(backup(defaults) == original)
        }
    }

    @Test(arguments: [#""fast""#, "1e999", "[]"])
    func unreadableScrollValueKeepsTheRest(bad: String) throws {
        try withDefaults { defaults in
            let original = store("""
                {"global":{"invertVertical":true,"speedMultiplier":\(bad),"smoothStep":80},
                 "perApp":{"a":{"linearScroll":true},"b":3},"offApps":["c",5]}
                """, defaults)
            let loaded = load(ScrollSettings.self, defaults)
            #expect(loaded.global == config { $0.invertVertical = true; $0.smoothStep = 80 })
            #expect(loaded.perApp == ["a": config { $0.linearScroll = true }])
            #expect(loaded.offApps == ["c"])
            #expect(backup(defaults) == original)
        }
    }

    @Test(arguments: ["not json", "[1,2]", ""])
    func brokenSaveFallsBackToDefaultsAndKeepsOriginal(bad: String) throws {
        try withDefaults { defaults in
            let original = store(bad, defaults)
            #expect(load(ScrollSettings.self, defaults) == ScrollSettings())
            #expect(backup(defaults) == original)
        }
    }

    @Test func numbersAreClampedToSliderRange() throws {
        try withDefaults { defaults in
            _ = store("""
                {"global":{"speedMultiplier":99,"pixelsPerNotch":-5,"smoothStep":1e9,"smoothness":2}}
                """, defaults)
            #expect(load(ScrollSettings.self, defaults).global == config {
                $0.speedMultiplier = 5
                $0.pixelsPerNotch = 10
                $0.smoothStep = 200
                $0.smoothness = 1
            })
            #expect(backup(defaults) == nil)
        }
    }

    // MARK: 옛 저장본

    @Test func buttonMappingsFromOlderVersionsStillLoad() throws {
        try withDefaults { defaults in
            _ = store("""
                {"global":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF",
                            "trigger":{"button":3,"clickKind":"click","modifiers":0},
                            "action":{"keystroke":{"_0":{"keyCode":33,"modifiers":1048576}}}}],
                 "perApp":{}}
                """, defaults)
            let mappings = load(ButtonMappings.self, defaults)
            #expect(mappings.global.map(\.trigger) == [ButtonTrigger(button: 3)])
            #expect(mappings.global.map(\.action) == [ActionPreset.back.action])
            #expect(backup(defaults) == nil)
        }
    }

    @Test func missingKeysUseDefaults() throws {
        try withDefaults { defaults in
            _ = store(#"{"global":{"invertVertical":true}}"#, defaults)
            let settings = load(ScrollSettings.self, defaults)
            #expect(settings.global == config { $0.invertVertical = true })
            #expect(settings.appIDs.isEmpty)
            #expect(backup(defaults) == nil)
        }
    }

    /// 예전에는 "끔"이 값 안에 있었다. 글로벌과 같은 복사본은 끄려고 만든 것이라 버린다.
    @Test func oldPassthroughMovesToOffApps() throws {
        try withDefaults { defaults in
            _ = store("""
                {"global":{"speedMultiplier":2,"passthrough":false},
                 "perApp":{"copy":{"speedMultiplier":2,"passthrough":true},
                           "custom":{"speedMultiplier":3,"passthrough":true},
                           "on":{"speedMultiplier":2,"passthrough":false}}}
                """, defaults)
            let settings = load(ScrollSettings.self, defaults)
            #expect(settings.offApps == ["copy", "custom"])
            #expect(settings.perApp.keys.sorted() == ["custom", "on"])
            #expect(settings.perApp["custom"]?.speedMultiplier == 3)
            #expect(backup(defaults) == nil)

            SettingsStorage.save(settings, key: key, label: "테스트", to: defaults)
            #expect(load(ScrollSettings.self, defaults) == settings)
        }
    }
}
