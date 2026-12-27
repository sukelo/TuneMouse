import SwiftUI

/// 버튼 매핑 편집 섹션. 버튼을 직접 눌러 지정 + 동작(프리셋/단축키) + 적용 범위(글로벌/앱별).
/// 트리거는 클릭만 지원한다(홀드/더블/드래그 없음).
struct ButtonMappingSection: View {
    @ObservedObject var store: ButtonMappingStore
    @ObservedObject var appState: AppState
    @StateObject private var apps = RunningAppsModel()

    @State private var scopeIsGlobal = true
    @State private var bundleID = ""
    @State private var preset: ActionPreset = .back
    @State private var usePreset = true
    @StateObject private var recorder = InputRecorder<KeyCombo>.shortcut()
    @StateObject private var buttonRecorder = InputRecorder<Int>.mouseButton()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            mappingList

            Divider().opacity(0.3)

            addForm
        }
        // 녹화 중에는 버튼 리매핑을 중단해야 이미 매핑된 버튼도 다시 지정할 수 있다.
        .onChange(of: buttonRecorder.isRecording) { _, recording in
            appState.isCapturingButton = recording
        }
        // 프리셋으로 바꾸면 캡처 버튼이 사라진다 — 녹화를 남기면 보이지 않는 채로 키를 삼킨다.
        .onChange(of: usePreset) { _, isPreset in
            if isPreset { recorder.stop() }
        }
        .onDisappear {
            recorder.stop()
            buttonRecorder.stop()
            appState.isCapturingButton = false
        }
    }

    // MARK: 목록

    @ViewBuilder
    private var mappingList: some View {
        if store.mappings.isEmpty {
            Text("매핑 없음").font(.caption).foregroundStyle(.secondary)
        } else {
            ForEach(store.mappings.global) { mapping in
                row(scope: "글로벌", mapping: mapping) { store.mappings.remove(mapping.id, bundleID: nil) }
            }
            ForEach(store.mappings.perApp.sorted { $0.key < $1.key }, id: \.key) { bundleID, list in
                ForEach(list) { mapping in
                    row(scope: apps.info(for: bundleID).name, mapping: mapping) {
                        store.mappings.remove(mapping.id, bundleID: bundleID)
                    }
                }
            }
        }
    }

    private func row(scope: String, mapping: ButtonMapping, delete: @escaping () -> Void) -> some View {
        HStack {
            Text("\(scope) · \(MouseButtonNames.name(Int(mapping.trigger.button))) → \(mapping.action.displayString)")
                .font(.callout)
            Spacer()
            Button(action: delete) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: 추가 폼

    private var addForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("적용 범위", selection: $scopeIsGlobal) {
                Text("글로벌").tag(true)
                Text("앱별").tag(false)
            }
            .pickerStyle(.segmented)

            if !scopeIsGlobal {
                AppPicker(apps: apps, selection: $bundleID)
                Text("여기서 지정한 버튼만 바뀌고 나머지는 글로벌 매핑을 따릅니다")
                    .font(.caption).foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                Button(buttonRecorderLabel) {
                    buttonRecorder.isRecording ? buttonRecorder.stop() : buttonRecorder.start()
                }
                if !buttonRecorder.isRecording, let text = buttonCaption {
                    Text(text).font(.caption).foregroundStyle(.secondary)
                }
            }

            Picker("동작 종류", selection: $usePreset) {
                Text("프리셋").tag(true)
                Text("단축키").tag(false)
            }
            .pickerStyle(.segmented)

            if usePreset {
                Picker("동작", selection: $preset) {
                    ForEach(ActionPreset.allCases) { Text($0.label).tag($0) }
                }
            } else {
                Button(recorderLabel) { recorder.isRecording ? recorder.stop() : recorder.start() }
            }

            Button("매핑 추가") { add() }
                .disabled(addDisabled)
        }
    }

    /// 버튼 지정 아래의 설명. 지정한 버튼에 흔한 용도가 없으면 없다.
    private var buttonCaption: String? {
        guard let button = buttonRecorder.value else {
            return "리매핑할 옆 버튼/휠 클릭을 누르세요 (좌·우 클릭은 안 잡힘)"
        }
        return MouseButtonNames.hint(button)
    }

    private var buttonRecorderLabel: String {
        if buttonRecorder.isRecording { return "버튼을 누르세요… (취소하려면 다시 클릭)" }
        if let b = buttonRecorder.value { return "지정됨: \(MouseButtonNames.name(b))" }
        return "버튼 지정하기"
    }

    private var recorderLabel: String {
        if recorder.isRecording { return "키를 누르세요… (취소하려면 다시 클릭)" }
        if let combo = recorder.value { return "단축키: \(combo.displayString)" }
        return "단축키 캡처"
    }

    private var addDisabled: Bool {
        // 녹화 중에는 화면에 잡아 둔 값이 보이지 않는다 — 안 보이는 값으로 추가하지 않는다.
        if buttonRecorder.isRecording || recorder.isRecording { return true }
        if buttonRecorder.value == nil { return true }
        if !scopeIsGlobal && bundleID.isEmpty { return true }
        if !usePreset && recorder.value == nil { return true }
        return false
    }

    // MARK: 동작

    private func add() {
        guard let button = buttonRecorder.value else { return }
        let action: ActionType
        if usePreset {
            action = preset.action
        } else {
            guard let combo = recorder.value else { return }
            action = .keystroke(combo)
        }
        let mapping = ButtonMapping(trigger: ButtonTrigger(button: Int64(button)), action: action)
        guard scopeIsGlobal || !bundleID.isEmpty else { return }
        store.mappings.add(mapping, bundleID: scopeIsGlobal ? nil : bundleID)
        recorder.value = nil
        buttonRecorder.value = nil
    }
}
