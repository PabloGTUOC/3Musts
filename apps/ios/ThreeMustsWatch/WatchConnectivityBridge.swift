import Foundation
import ThreeMustsKit
import WatchConnectivity

/// Watch-side WatchConnectivity receiver for auth handoff, slim plans/catalogue, and offline event forwarding.
@MainActor
final class WatchConnectivityBridge: NSObject, WCSessionDelegate {
    static let shared = WatchConnectivityBridge()

    private weak var store: AppStore?
    private var didRequestAuth = false

    private override init() {
        super.init()
    }

    func configure(store: AppStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func requestAuthFromPhone() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let payload: [String: Any] = [WatchBridgeCodec.requestAuthKey: true]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
        session.transferUserInfo(payload)
    }

    func forwardPendingEventsToPhoneIfNeeded() {
        guard WCSession.isSupported(), let store else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        let pending = store.collectPendingWatchEvents()
        guard !pending.isEmpty else { return }
        guard let dict = try? WatchBridgeCodec.encodeEvents(pending) else { return }

        if session.isReachable {
            session.sendMessage(dict, replyHandler: nil, errorHandler: nil)
        }
        session.transferUserInfo(dict)
    }

    private func applyDecoded(auth: WatchAuthPayload?, context: WatchContextPayload?) async {
        guard let store else { return }
        if let auth, let url = URL(string: auth.baseURL) {
            await store.installWatchSession(auth.session, baseURL: url)
        }
        if let context {
            await store.applyWatchContext(context)
        }
    }

    nonisolated private static func decodeSendable(from dict: [String: Any]) -> (auth: WatchAuthPayload?, context: WatchContextPayload?) {
        guard !dict.isEmpty else { return (nil, nil) }
        return (
            auth: WatchBridgeCodec.decodeAuth(from: dict),
            context: WatchBridgeCodec.decodeContext(from: dict)
        )
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        let decoded = Self.decodeSendable(from: session.receivedApplicationContext)
        Task { @MainActor in
            await self.applyDecoded(auth: decoded.auth, context: decoded.context)
            if self.store?.currentSession == nil && !self.didRequestAuth {
                self.didRequestAuth = true
                self.requestAuthFromPhone()
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let decoded = Self.decodeSendable(from: applicationContext)
        Task { @MainActor in
            await self.applyDecoded(auth: decoded.auth, context: decoded.context)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let decoded = Self.decodeSendable(from: userInfo)
        Task { @MainActor in
            await self.applyDecoded(auth: decoded.auth, context: decoded.context)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let decoded = Self.decodeSendable(from: message)
        Task { @MainActor in
            await self.applyDecoded(auth: decoded.auth, context: decoded.context)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            if reachable {
                if self.store?.currentSession == nil {
                    self.requestAuthFromPhone()
                } else if self.store?.isOffline == true {
                    self.forwardPendingEventsToPhoneIfNeeded()
                }
            }
        }
    }
}
