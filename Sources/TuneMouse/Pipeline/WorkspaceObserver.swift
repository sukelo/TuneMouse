import AppKit

/// 워크스페이스 알림(앱 전환·종료)을 메인에서 받아 값으로 넘긴다.
@MainActor
final class WorkspaceObserver: NSObject {
    private let onActivate: (String?) -> Void
    private let onTerminate: (pid_t) -> Void

    /// 만들자마자 지금의 frontmost 앱을 `onActivate`로 한 번 알린다.
    init(onActivate: @escaping (String?) -> Void, onTerminate: @escaping (pid_t) -> Void) {
        self.onActivate = onActivate
        self.onTerminate = onTerminate
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(appActivated(_:)),
                           name: NSWorkspace.didActivateApplicationNotification, object: nil)
        center.addObserver(self, selector: #selector(appTerminated(_:)),
                           name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        onActivate(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    @objc private func appActivated(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        onActivate(app?.bundleIdentifier ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
    }

    @objc private func appTerminated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        onTerminate(app.processIdentifier)
    }
}
