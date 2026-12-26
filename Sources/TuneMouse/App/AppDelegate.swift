import AppKit
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let appState = AppState()
    private let scrollSettings = ScrollSettingsStore()
    private let buttonMappings = ButtonMappingStore()
    private var statusController: StatusItemController?
    private var settingsWindow: SettingsWindowController?

    private lazy var tapService = EventTapService(
        logsEvents: UserDefaults.standard.bool(forKey: "debugEventLogging"),
        onStatus: { [weak self] status in self?.appState.setTapActive(status == .installed) }
    )
    private var workspaceObserver: WorkspaceObserver?
    private var panicHotKey: PanicHotKey?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Log.app.notice("앱 시작 (accessory 정책)")
        statusController = StatusItemController(
            appState: appState,
            scrollSettings: scrollSettings,
            onOpenSettings: { [weak self] in self?.openSettings() },
            onQuit: { NSApp.terminate(nil) }
        )
        appState.refreshAccessibility()

        // 권한이 없으면 시작 시 한 번 시스템 프롬프트로 요청 — 손쉬운 사용 목록에 앱이 등록된다.
        if !appState.hasAccessibility {
            AccessibilityPermission.promptIfNeeded()
            Log.permission.notice("접근성 권한 미허용 — 시작 시 권한 요청")
        }

        // 앱 전환·종료를 탭 스레드의 앱 컨텍스트에 전달
        workspaceObserver = WorkspaceObserver(
            onActivate: { [tapService] in tapService.frontmostAppChanged($0) },
            onTerminate: { [tapService] in tapService.appTerminated(pid: $0) }
        )

        // 탭은 (기능 활성화 && 접근성 권한)일 때만 설치한다.
        // DispatchQueue.main: 메뉴 트래킹 등 비기본 런루프 모드에서도 지연 없이 전달.
        Publishers.CombineLatest(appState.$isEnabled, appState.$hasAccessibility)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled, hasAccessibility in
                Log.tap.notice("상태 갱신: enabled=\(enabled, privacy: .public) hasAX=\(hasAccessibility, privacy: .public)")
                self?.tapService.setEnabled(enabled && hasAccessibility)
            }
            .store(in: &cancellables)

        // 패닉 키: 전역 단축키로 기능 즉시 on/off
        let hotKey = PanicHotKey(onTrigger: { [weak self] in
            self?.appState.isEnabled.toggle()
        })
        let registered = hotKey.register()
        appState.setPanicHotKeyRegistered(registered)
        panicHotKey = hotKey

        // 워치독(3초): 런타임 권한 변화 반영(F2) + 탭이 죽었으면 재활성화(F4)
        Timer.publish(every: 3, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.watchdogTick() }
            .store(in: &cancellables)

        // 스크롤 설정 → 탭 스레드에 라이브 반영
        scrollSettings.$settings
            .sink { [weak self] settings in self?.tapService.update(settings) }
            .store(in: &cancellables)

        // 버튼 매핑 → 탭 스레드에 라이브 반영
        buttonMappings.$mappings
            .sink { [weak self] mappings in self?.tapService.update(mappings) }
            .store(in: &cancellables)

        // 버튼 녹화 중에는 리매핑이 이벤트를 삼키지 않게 일시 중단 — 재지정을 가능하게.
        appState.$isCapturingButton
            .sink { [weak self] capturing in self?.tapService.setCapturingButton(capturing) }
            .store(in: &cancellables)
    }

    /// 주기적 건강 점검. refreshAccessibility가 권한 변화를 @Published로 알리면
    /// 위 CombineLatest가 설치/해제를 처리한다. 탭 자체의 점검·재설치는 탭 스레드가 한다 —
    /// 재시도가 없으면 앱이 재실행 전까지 조용히 무동작 상태로 남는다.
    private func watchdogTick() {
        appState.refreshAccessibility()
        if appState.isEnabled && appState.hasAccessibility {
            tapService.check()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        panicHotKey?.unregister()
        tapService.shutdown()
    }

    private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(
                appState: appState,
                scrollSettings: scrollSettings,
                buttonMappings: buttonMappings
            )
        }
        settingsWindow?.show()
    }
}
