import SwiftUI
import AppKit

/// 앱별 스크롤 설정 섹션. 지정 앱에서 방향/속도/가속제거/부드러움을 개별 편집하거나,
/// 스크롤 가공 전체를 끈다. 전역과 동일한 `ScrollConfigEditor`를 공유.
/// 규칙을 바꾸는 방법은 `ScrollSettings`의 메서드가 정한다.
struct AppScrollOverrideSection: View {
    @ObservedObject var store: ScrollSettingsStore
    @StateObject private var apps = RunningAppsModel()

    @State private var bundleID = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if store.settings.appIDs.isEmpty {
                Text("아래에서 앱을 골라 추가하세요").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(store.settings.appIDs, id: \.self) { id in
                    DisclosureGroup {
                        appEditor(id).padding(.top, 4)
                    } label: {
                        HStack {
                            apps.info(for: id).label.font(.callout)
                            Spacer()
                            Text(store.settings.summary(forApp: id))
                                .font(.caption).foregroundStyle(.secondary)
                            Button { store.settings.removeApp(id) } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            HStack {
                AppPicker(apps: apps, selection: $bundleID)
                Button("설정 추가") { store.settings.addApp(bundleID) }
                    .disabled(bundleID.isEmpty || store.settings.appIDs.contains(bundleID))
            }
        }
    }

    private func appEditor(_ id: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $store.settings[isOff: id]) {
                Text("이 앱에서는 끄기")
                Text("스크롤을 가공하지 않고 그대로 둡니다")
                    .font(.caption).foregroundStyle(.secondary)
            }
            // 끈 앱은 나머지 컨트롤이 의미 없으므로 비활성.
            ScrollConfigEditor(config: $store.settings[app: id])
                .disabled(store.settings[isOff: id])
        }
    }
}

extension ScrollSettings {
    /// 앱 목록의 한 줄 상태 요약.
    func summary(forApp id: String) -> String {
        if self[isOff: id] { return "이 앱에서는 끔" }
        let c = self[app: id]
        if c == global { return "기본과 동일" }
        var parts: [String] = []
        if c.invertVertical || c.invertHorizontal { parts.append("방향 뒤집기") }
        if c.speedMultiplier != 1.0 { parts.append(String(format: "속도 %.2g×", c.speedMultiplier)) }
        if c.linearScroll { parts.append("균일 스크롤") }
        if c.smoothEnabled { parts.append("부드럽게") }
        return parts.isEmpty ? "원래 스크롤" : parts.joined(separator: "·")
    }
}
