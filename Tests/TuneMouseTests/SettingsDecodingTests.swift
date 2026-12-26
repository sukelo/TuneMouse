import Foundation
import Testing
@testable import TuneMouse

@Suite struct SettingsDecodingTests {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    @Test func buttonMappingsFromOlderVersionsStillLoad() throws {
        let mappings = try decode(ButtonMappings.self, """
        {"global":[{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF",
                    "trigger":{"button":3,"clickKind":"click","modifiers":0},
                    "action":{"keystroke":{"_0":{"keyCode":33,"modifiers":1048576}}}}],
         "perApp":{}}
        """)
        #expect(mappings.global.map(\.trigger) == [ButtonTrigger(button: 3)])
        #expect(mappings.global.map(\.action) == [ActionPreset.back.action])
    }

    @Test func scrollSettingsWithMissingKeysUseDefaults() throws {
        let settings = try decode(ScrollSettings.self, """
        {"global":{"invertVertical":true},"perApp":{"a":{"speedMultiplier":99}}}
        """)
        var expected = ScrollConfig()
        expected.invertVertical = true
        #expect(settings.global == expected)
        #expect(settings.perApp["a"]?.speedMultiplier == 10)
        #expect(settings.perApp["a"]?.passthrough == false)
    }
}
