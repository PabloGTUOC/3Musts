import Foundation
import ThreeMustsKit
import WatchConnectivity

/// Bridges authentication handoff, slim plans/catalogue, and offline Watch events over WatchConnectivity.
@MainActor
final class PhoneWatchConnector: NSObject, WCSessionDelegate {
    static let shared = PhoneWatchConnector()

    private weak var store: AppStore?
    private var lastProvisionedKey: String?
    private var isMintingToken = false
    private var cachedAuthPayload: WatchAuthPayload?

    private static let provisionedKeyDefaultsKey = "watch_provisioned_user_base_key"

    private override init() {
        super.init()
        self.lastProvisionedKey = UserDefaults.standard.string(forKey: Self.provisionedKeyDefaultsKey)
    }

    func configure(store: AppStore) {
        self.store = store
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func syncStateToWatch(forceTokenHandoff: Bool = false) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired else { return }

        guard let store else { return }

        guard let currentUser = store.currentSession else {
            // Signed out: clear Watch session
            lastProvisionedKey = nil
            cachedAuthPayload = nil
            UserDefaults.standard.removeObject(forKey: Self.provisionedKeyDefaultsKey)
            let context = store.exportWatchContextPayload(auth: nil)
            if let dict = try? WatchBridgeCodec.encodeContext(context) {
                try? session.updateApplicationContext(dict)
                session.transferUserInfo(dict)
            }
            return
        }

        let provisionKey = "\(currentUser.userId)|\(store.serverBaseURLString)"
        let needsMint = forceTokenHandoff || lastProvisionedKey != provisionKey

        if needsMint && !isMintingToken {
            isMintingToken = true
            Task { @MainActor [weak self] in
                guard let self, let store = self.store else {
                    self?.isMintingToken = false
                    return
                }
                defer { self.isMintingToken = false }
                do {
                    let watchSession = try await store.fetchWatchDeviceToken()
                    let authPayload = WatchAuthPayload(
                        session: watchSession,
                        baseURL: store.serverBaseURLString
                    )
                    self.cachedAuthPayload = authPayload
                    self.lastProvisionedKey = provisionKey
                    UserDefaults.standard.set(provisionKey, forKey: Self.provisionedKeyDefaultsKey)

                    if let authDict = try? WatchBridgeCodec.encodeAuth(authPayload) {
                        session.transferUserInfo(authDict)
                        if session.isReachable {
                            session.sendMessage(authDict, replyHandler: nil, errorHandler: nil)
                        }
                    }

                    let context = store.exportWatchContextPayload(auth: authPayload)
                    if let ctxDict = try? WatchBridgeCodec.encodeContext(context) {
                        try? session.updateApplicationContext(ctxDict)
                    }
                } catch {
                    self.pushContextOnly(session: session, store: store)
                }
            }
        } else {
            pushContextOnly(session: session, store: store)
        }
    }

    private func pushContextOnly(session: WCSession, store: AppStore) {
        let context = store.exportWatchContextPayload(auth: cachedAuthPayload)
        if let ctxDict = try? WatchBridgeCodec.encodeContext(context) {
            try? session.updateApplicationContext(ctxDict)
        }
    }

    nonisolated private static func decodeSendable(from dict: [String: Any]) -> (events: [WatchForwardedEvent]?, requestAuth: Bool) {
        let events = WatchBridgeCodec.decodeEvents(from: dict)
        let requestAuth = (dict[WatchBridgeCodec.requestAuthKey] as? Bool) == true
        return (events, requestAuth)
    }

    private func handleIncoming(events: [WatchForwardedEvent]?, requestAuth: Bool) {
        if let events {
            store?.ingestForwardedWatchEvents(events)
        }
        if requestAuth {
            syncStateToWatch(forceTokenHandoff: true)
        }
    }

    // MARK: - WCSessionDelegate

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        guard activationState == .activated else { return }
        Task { @MainActor in
            self.syncStateToWatch()
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.syncStateToWatch()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let decoded = Self.decodeSendable(from: userInfo)
        Task { @MainActor in
            self.handleIncoming(events: decoded.events, requestAuth: decoded.requestAuth)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let decoded = Self.decodeSendable(from: message)
        Task { @MainActor in
            self.handleIncoming(events: decoded.events, requestAuth: decoded.requestAuth)
        }
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        let decoded = Self.decodeSendable(from: message)
        replyHandler(["ok": true])
        Task { @MainActor in
            self.handleIncoming(events: decoded.events, requestAuth: decoded.requestAuth)
        }
    }
}
