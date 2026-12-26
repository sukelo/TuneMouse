import Foundation
import os
import QuartzCore

/// 메인 스레드가 멈췄는지 판정한다. 메인이 멈추면 패닉 키와 메뉴바가 죽으므로,
/// 탈출구가 없는 동안에는 이벤트를 가공하지 않기 위해서다.
///
/// 주기 타이머가 아니라 **이벤트가 올 때** 확인을 보낸다 — 창 없는 앱의 타이머는 App Nap으로
/// 늦어질 수 있어 멀쩡한데 멈춤으로 오판한다.
final class MainThreadMonitor: Sendable {
    /// 마지막 응답이 이보다 오래되면 다시 확인을 보낸다.
    static let refreshAfter: CFTimeInterval = 3
    /// 보낸 확인이 이 시간을 넘겨 답이 없으면 멈춤.
    static let stallAfter: CFTimeInterval = 5

    private struct State {
        var lastReply: CFTimeInterval
        var pendingSince: CFTimeInterval?
    }

    private let state: OSAllocatedUnfairLock<State>
    private let now: @Sendable () -> CFTimeInterval
    private let ping: @Sendable (_ reply: @escaping @Sendable () -> Void) -> Void

    /// `now`는 잠자기 동안 멈추는 단조 시계여야 한다. `ping`은 `reply`를 메인에서 실행시킨다.
    init(now: @escaping @Sendable () -> CFTimeInterval = { CACurrentMediaTime() },
         ping: @escaping @Sendable (_ reply: @escaping @Sendable () -> Void) -> Void = { reply in
             DispatchQueue.main.async(execute: reply)
         }) {
        self.now = now
        self.ping = ping
        state = OSAllocatedUnfairLock(initialState: State(lastReply: now()))
    }

    /// 이벤트마다 부른다. 필요하면 확인을 보내고, 지금 멈춤 상태인지 돌려준다.
    func isMainStalled() -> Bool {
        let time = now()
        let (stalled, needsPing) = state.withLock { state -> (Bool, Bool) in
            if let since = state.pendingSince {
                return (time - since > Self.stallAfter, false)
            }
            guard time - state.lastReply > Self.refreshAfter else { return (false, false) }
            state.pendingSince = time
            return (false, true)
        }
        if needsPing {
            ping { [weak self] in self?.replied() }
        }
        return stalled
    }

    private func replied() {
        let time = now()
        state.withLock {
            $0.lastReply = time
            $0.pendingSince = nil
        }
    }
}
