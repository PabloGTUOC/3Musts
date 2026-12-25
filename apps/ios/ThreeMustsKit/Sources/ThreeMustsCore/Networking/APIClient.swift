import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession
import ThreeMustsAPI

// MARK: - Flexible ISO8601 Date Transcoder

public struct FlexibleISO8601DateTranscoder: DateTranscoder, Sendable {
    public init() {}

    public func encode(_ date: Date) throws -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    public func decode(_ dateString: String) throws -> Date {
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = withFractional.date(from: dateString) {
            return d
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        if let d = standard.date(from: dateString) {
            return d
        }
        throw DecodingError.dataCorrupted(
            .init(codingPath: [], debugDescription: "Invalid ISO8601 date: \(dateString)")
        )
    }
}

// MARK: - Errors

public enum APIError: Error, LocalizedError, Sendable {
    case invalidCredentials(String)
    case unauthorized
    case notFound(String)
    case conflict(String)
    case rateLimited(String)
    case network(String)
    case server(Int, String)
    case decoding(String)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials(let msg): return msg
        case .unauthorized: return L10n.string("Session expired. Please sign in again.")
        case .notFound(let msg): return msg
        case .conflict(let msg): return msg
        case .rateLimited(let msg): return msg
        case .network(let msg): return msg
        case .server(let code, let msg): return L10n.format("Server error (%lld): %@", code, msg)
        case .decoding(let msg): return L10n.format("Unexpected response format: %@", msg)
        }
    }
}

// MARK: - Transport Abstraction (allows unit testing SyncEngine without network)

public protocol ThreeMustsTransport: Sendable {
    func login(email: String, password: String, deviceName: String) async throws -> StoredSession
    func createDeviceToken(deviceName: String) async throws -> StoredSession
    func sync(cursor: Int, changes: [Components.Schemas.SyncChange]) async throws -> Components.Schemas.SyncResponse
    func fetchPlans(from: String, to: String, today: String) async throws -> [Components.Schemas.DailyPlan]
    func fetchPlanAlternatives(date: String, block: Block, standingOnly: Bool, today: String) async throws -> [String]
    func swapPlanExercise(date: String, block: Block, exerciseId: String?, standingOnly: Bool, today: String) async throws -> Components.Schemas.SwapResponse
    func fetchCatalogue(ifNoneMatch: String?) async throws -> (payload: CataloguePayload, data: Data, etag: String?)?
    func fetchSettings() async throws -> Components.Schemas.UserSettings
    func updateSettings(_ patch: Components.Schemas.UserSettingsPatch) async throws -> Components.Schemas.UserSettings
    func fetchStatsSummary(today: String) async throws -> Components.Schemas.StatsSummaryResponse
    func fetchStatsDays(from: String, to: String) async throws -> [Components.Schemas.DayStatus]
    func listSessions() async throws -> [Components.Schemas.SessionInfo]
    func revokeSession(id: String) async throws
    func logout() async throws
    func downloadMedia(relativePath: String) async throws -> Data
    func lookupInvite(code: String) async throws -> InvitePreviewValue
    func acceptInvite(code: String, name: String, password: String, timezone: String, deviceName: String) async throws -> StoredSession
    func listInvites() async throws -> InviteListValue
    func createInvite(email: String, role: String) async throws -> CreatedInviteValue
    func revokeInvite(code: String) async throws
}

// MARK: - Bearer Auth Middleware

private struct BearerAuthMiddleware: ClientMiddleware {
    let tokenProvider: @Sendable () async -> String?

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var req = request
        if let token = await tokenProvider() {
            req.headerFields[.authorization] = "Bearer \(token)"
        }
        return try await next(req, body, baseURL)
    }
}

// MARK: - Live API Service

public actor APIService: ThreeMustsTransport {
    public private(set) var baseURL: URL
    private let sessionStore: any SessionStoring
    private let urlSession: URLSession
    private var onSignOut: @Sendable () async -> Void
    private var refreshTask: Task<String, Error>?

    public init(
        baseURL: URL,
        sessionStore: any SessionStoring,
        urlSession: URLSession = .shared,
        onSignOut: @escaping @Sendable () async -> Void = {}
    ) {
        self.baseURL = baseURL
        self.sessionStore = sessionStore
        self.urlSession = urlSession
        self.onSignOut = onSignOut
    }

    public func setOnSignOut(_ handler: @escaping @Sendable () async -> Void) {
        self.onSignOut = handler
    }

    public func updateBaseURL(_ newURL: URL) {
        self.baseURL = newURL
    }

    private func makeClient(authenticated: Bool) -> Client {
        let transport = URLSessionTransport(configuration: .init(session: urlSession))
        let config = Configuration(dateTranscoder: FlexibleISO8601DateTranscoder())
        let middlewares: [any ClientMiddleware] = authenticated
            ? [BearerAuthMiddleware { [sessionStore] in sessionStore.load()?.accessToken }]
            : []
        return Client(serverURL: baseURL, configuration: config, transport: transport, middlewares: middlewares)
    }

    public func login(email: String, password: String, deviceName: String) async throws -> StoredSession {
        let client = makeClient(authenticated: false)
        let output: Operations.Login.Output
        do {
            output = try await client.login(body: .json(.init(
                email: email,
                password: password,
                deviceName: deviceName
            )))
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        switch output {
        case .ok(let ok):
            let auth = try ok.body.json
            let stored = StoredSession(
                accessToken: auth.accessToken,
                refreshToken: auth.refreshToken,
                userId: auth.user.id,
                name: auth.user.name,
                email: auth.user.email,
                timezone: auth.user.timezone,
                role: auth.user.role.rawValue
            )
            try sessionStore.save(stored)
            return stored
        case .unauthorized(let unauth):
            let err = try? unauth.body.json
            throw APIError.invalidCredentials(err?.message ?? "Invalid email or password")
        case .notImplemented:
            throw APIError.server(501, "Not implemented")
        case .undocumented(let status, _):
            if status == 429 {
                throw APIError.rateLimited(L10n.string("Too many attempts. Please wait a minute and try again."))
            }
            throw APIError.server(status, "Login failed")
        }
    }

    public func createDeviceToken(deviceName: String) async throws -> StoredSession {
        try await withAuthRetry { client in
            let output = try await client.createDeviceToken(body: .json(.init(deviceName: deviceName)))
            switch output {
            case .created(let created):
                let auth = try created.body.json
                let stored = StoredSession(
                    accessToken: auth.accessToken,
                    refreshToken: auth.refreshToken,
                    userId: auth.user.id,
                    name: auth.user.name,
                    email: auth.user.email,
                    timezone: auth.user.timezone,
                    role: auth.user.role.rawValue
                )
                return (.success(stored), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let status, _):
                return (.failure(APIError.server(status, "Device token failed")), status == 401)
            }
        }
    }

    public func sync(cursor: Int, changes: [Components.Schemas.SyncChange]) async throws -> Components.Schemas.SyncResponse {
        try await withAuthRetry { client in
            let output = try await client.syncEvents(body: .json(.init(cursor: cursor, changes: changes)))
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Sync failed")), code == 401)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            }
        }
    }

    public func fetchPlans(from: String, to: String, today: String) async throws -> [Components.Schemas.DailyPlan] {
        try await withAuthRetry { client in
            let output = try await client.getPlans(query: .init(from: from, to: to, today: today))
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json.plans), false)
            case .badRequest(let bad):
                let msg = (try? bad.body.json.message) ?? "Bad request"
                return (.failure(APIError.server(400, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Plans failed")), code == 401)
            }
        }
    }

    public func fetchCatalogue(ifNoneMatch: String?) async throws -> (payload: CataloguePayload, data: Data, etag: String?)? {
        try await withAuthRetry { client in
            let output = try await client.getCatalogue(headers: .init(ifNoneMatch: ifNoneMatch))
            switch output {
            case .ok(let ok):
                let body = try ok.body.json
                let encoder = JSONEncoder()
                let data = try encoder.encode(body)
                let decoded = try JSONDecoder().decode(CataloguePayload.self, from: data)
                return (.success((decoded, data, ok.headers.eTag)), false)
            case .notModified:
                return (.success(nil), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Catalogue failed")), code == 401)
            }
        }
    }

    public func fetchSettings() async throws -> Components.Schemas.UserSettings {
        try await withAuthRetry { client in
            let output = try await client.getMySettings()
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Settings failed")), code == 401)
            }
        }
    }

    public func fetchStatsSummary(today: String) async throws -> Components.Schemas.StatsSummaryResponse {
        try await withAuthRetry { client in
            let output = try await client.getStatsSummary(query: .init(today: today))
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json), false)
            case .badRequest(let bad):
                let msg = (try? bad.body.json.message) ?? "Bad request"
                return (.failure(APIError.server(400, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Stats failed")), code == 401)
            }
        }
    }

    public func fetchPlanAlternatives(
        date: String,
        block: Block,
        standingOnly: Bool,
        today: String
    ) async throws -> [String] {
        let schemaBlock = Components.Schemas.Block(rawValue: block.rawValue) ?? .legs
        return try await withAuthRetry { client in
            let output = try await client.getPlanAlternatives(
                path: .init(date: date),
                query: .init(block: schemaBlock, standingOnly: standingOnly, today: today)
            )
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json.alternatives), false)
            case .badRequest(let bad):
                let msg = (try? bad.body.json.message) ?? "Bad request"
                return (.failure(APIError.server(400, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Alternatives failed")), code == 401)
            }
        }
    }

    public func swapPlanExercise(
        date: String,
        block: Block,
        exerciseId: String?,
        standingOnly: Bool,
        today: String
    ) async throws -> Components.Schemas.SwapResponse {
        let schemaBlock = Components.Schemas.Block(rawValue: block.rawValue) ?? .legs
        return try await withAuthRetry { client in
            let output = try await client.swapPlanExercise(
                path: .init(date: date),
                query: .init(today: today),
                body: .json(.init(
                    block: schemaBlock,
                    exerciseId: exerciseId,
                    standingOnly: standingOnly
                ))
            )
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json), false)
            case .badRequest(let bad):
                let msg = (try? bad.body.json.message) ?? "Swap failed"
                return (.failure(APIError.server(400, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Swap failed")), code == 401)
            }
        }
    }

    public func updateSettings(_ patch: Components.Schemas.UserSettingsPatch) async throws -> Components.Schemas.UserSettings {
        try await withAuthRetry { client in
            let output = try await client.updateMySettings(body: .json(patch))
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Settings update failed")), code == 401)
            }
        }
    }

    public func fetchStatsDays(from: String, to: String) async throws -> [Components.Schemas.DayStatus] {
        try await withAuthRetry { client in
            let output = try await client.getStatsDays(query: .init(from: from, to: to))
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json.days), false)
            case .badRequest(let bad):
                let msg = (try? bad.body.json.message) ?? "Bad request"
                return (.failure(APIError.server(400, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Stats days failed")), code == 401)
            }
        }
    }

    public func listSessions() async throws -> [Components.Schemas.SessionInfo] {
        try await withAuthRetry { client in
            let output = try await client.listSessions()
            switch output {
            case .ok(let ok):
                return (.success(try ok.body.json.sessions), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Sessions failed")), code == 401)
            }
        }
    }

    public func revokeSession(id: String) async throws {
        try await withAuthRetry { client in
            let output = try await client.revokeSession(path: .init(id: id))
            switch output {
            case .noContent:
                return (.success(()), false)
            case .notFound(let nf):
                let msg = (try? nf.body.json.message) ?? "Session not found"
                return (.failure(APIError.server(404, msg)), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Revoke session failed")), code == 401)
            }
        }
    }

    public func logout() async throws {
        try await withAuthRetry { client in
            let output = try await client.logout(body: .json(.init()))
            switch output {
            case .noContent:
                return (.success(()), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Logout failed")), code == 401)
            }
        }
    }

    public func logout(bearerToken: String) async throws {
        let transport = URLSessionTransport(configuration: .init(session: urlSession))
        let config = Configuration(dateTranscoder: FlexibleISO8601DateTranscoder())
        let client = Client(
            serverURL: baseURL,
            configuration: config,
            transport: transport,
            middlewares: [BearerAuthMiddleware { bearerToken }]
        )
        _ = try? await client.logout(body: .json(.init()))
    }

    // MARK: - Invites

    public func lookupInvite(code: String) async throws -> InvitePreviewValue {
        let client = makeClient(authenticated: false)
        let output: Operations.GetInvite.Output
        do {
            output = try await client.getInvite(path: .init(code: code))
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        switch output {
        case .ok(let ok):
            let body = try ok.body.json
            return InvitePreviewValue(email: body.email, expiresAt: body.expiresAt)
        case .notFound(let nf):
            let msg = (try? nf.body.json.message) ?? "Invite not found"
            throw APIError.notFound(msg)
        case .undocumented(let status, _):
            if status == 429 {
                throw APIError.rateLimited(L10n.string("Too many attempts. Please wait a minute and try again."))
            }
            throw APIError.server(status, "Invite lookup failed")
        }
    }

    public func acceptInvite(
        code: String,
        name: String,
        password: String,
        timezone: String,
        deviceName: String
    ) async throws -> StoredSession {
        let client = makeClient(authenticated: false)
        let output: Operations.AcceptInvite.Output
        do {
            output = try await client.acceptInvite(
                path: .init(code: code),
                body: .json(.init(
                    name: name,
                    password: password,
                    timezone: timezone,
                    deviceName: deviceName
                ))
            )
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        switch output {
        case .created(let created):
            let auth = try created.body.json
            let stored = StoredSession(
                accessToken: auth.accessToken,
                refreshToken: auth.refreshToken,
                userId: auth.user.id,
                name: auth.user.name,
                email: auth.user.email,
                timezone: auth.user.timezone,
                role: auth.user.role.rawValue
            )
            try sessionStore.save(stored)
            return stored
        case .notFound(let nf):
            let msg = (try? nf.body.json.message) ?? "Invite not found"
            throw APIError.notFound(msg)
        case .notImplemented:
            throw APIError.server(501, "Not implemented")
        case .undocumented(let status, _):
            if status == 429 {
                throw APIError.rateLimited(L10n.string("Too many attempts. Please wait a minute and try again."))
            }
            throw APIError.server(status, "Accept invite failed")
        }
    }

    public func listInvites() async throws -> InviteListValue {
        try await withAuthRetry { client in
            let output = try await client.listInvites()
            switch output {
            case .ok(let ok):
                let body = try ok.body.json
                let items = body.invites.map { item in
                    InviteItemValue(
                        code: item.code,
                        email: item.email,
                        role: item.role.rawValue,
                        createdAt: item.createdAt,
                        expiresAt: item.expiresAt,
                        acceptedAt: item.acceptedAt,
                        url: item.url
                    )
                }
                return (.success(InviteListValue(invites: items, testflightURL: body.testflightUrl)), false)
            case .forbidden(let err):
                let msg = (try? err.body.json.message) ?? "Admin role required"
                return (.failure(APIError.server(403, msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "List invites failed")), code == 401)
            }
        }
    }

    public func createInvite(email: String, role: String = "member") async throws -> CreatedInviteValue {
        let schemaRole = Components.Schemas.CreateInviteRequest.RolePayload(rawValue: role) ?? .member
        return try await withAuthRetry { client in
            let output = try await client.createInvite(body: .json(.init(email: email, role: schemaRole)))
            switch output {
            case .created(let created):
                let inv = try created.body.json
                return (.success(CreatedInviteValue(
                    code: inv.code,
                    email: inv.email,
                    role: inv.role.rawValue,
                    expiresAt: inv.expiresAt,
                    url: inv.url,
                    testflightURL: inv.testflightUrl
                )), false)
            case .forbidden(let err):
                let msg = (try? err.body.json.message) ?? "Admin role required"
                return (.failure(APIError.server(403, msg)), false)
            case .conflict(let err):
                let msg = (try? err.body.json.message) ?? "User with this email already exists"
                return (.failure(APIError.conflict(msg)), false)
            case .notImplemented:
                return (.failure(APIError.server(501, "Not implemented")), false)
            case .undocumented(let code, _):
                if code == 429 {
                    return (.failure(APIError.rateLimited(L10n.string("Too many invites created. Wait a minute and try again."))), false)
                }
                return (.failure(APIError.server(code, "Create invite failed")), code == 401)
            }
        }
    }

    public func revokeInvite(code: String) async throws {
        try await withAuthRetry { client in
            let output = try await client.revokeInvite(path: .init(code: code))
            switch output {
            case .noContent:
                return (.success(()), false)
            case .forbidden(let err):
                let msg = (try? err.body.json.message) ?? "Admin role required"
                return (.failure(APIError.server(403, msg)), false)
            case .notFound(let nf):
                let msg = (try? nf.body.json.message) ?? "Invite not found"
                return (.failure(APIError.notFound(msg)), false)
            case .undocumented(let code, _):
                return (.failure(APIError.server(code, "Revoke invite failed")), code == 401)
            }
        }
    }

    public func downloadMedia(relativePath: String) async throws -> Data {
        try await performMediaDownload(relativePath: relativePath, allowRefresh: true)
    }

    private func performMediaDownload(relativePath: String, allowRefresh: Bool) async throws -> Data {
        guard let token = sessionStore.load()?.accessToken else {
            throw APIError.unauthorized
        }
        let clean = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var url = baseURL.appendingPathComponent("v1").appendingPathComponent("media")
        for segment in clean.split(separator: "/") {
            url.appendPathComponent(String(segment))
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("Invalid HTTP response")
        }
        if http.statusCode == 401 && allowRefresh {
            _ = try await refreshAccessTokenOnce()
            return try await performMediaDownload(relativePath: relativePath, allowRefresh: false)
        }
        if http.statusCode == 401 {
            sessionStore.clear()
            await onSignOut()
            throw APIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw APIError.server(http.statusCode, "Media fetch failed")
        }
        return data
    }

    // MARK: - Auth retry on 401 once

    private func withAuthRetry<T: Sendable>(
        _ operation: (Client) async throws -> (Result<T, Error>, Bool)
    ) async throws -> T {
        let client = makeClient(authenticated: true)
        let (firstResult, needsRefresh): (Result<T, Error>, Bool)
        do {
            (firstResult, needsRefresh) = try await operation(client)
        } catch {
            throw APIError.network(error.localizedDescription)
        }

        if !needsRefresh {
            return try firstResult.get()
        }

        _ = try await refreshAccessTokenOnce()
        let retryClient = makeClient(authenticated: true)
        let (secondResult, secondUnauthorized) = try await operation(retryClient)
        if secondUnauthorized {
            sessionStore.clear()
            await onSignOut()
            throw APIError.unauthorized
        }
        return try secondResult.get()
    }

    private func refreshAccessTokenOnce() async throws -> String {
        if let existing = refreshTask {
            return try await existing.value
        }

        let task = Task<String, Error> {
            defer { refreshTask = nil }
            guard let current = sessionStore.load() else {
                await onSignOut()
                throw APIError.unauthorized
            }
            let client = makeClient(authenticated: false)
            let output = try await client.refreshToken(body: .json(.init(refreshToken: current.refreshToken)))
            switch output {
            case .ok(let ok):
                let auth = try ok.body.json
                let updated = StoredSession(
                    accessToken: auth.accessToken,
                    refreshToken: auth.refreshToken,
                    userId: auth.user.id,
                    name: auth.user.name,
                    email: auth.user.email,
                    timezone: auth.user.timezone,
                    role: auth.user.role.rawValue
                )
                try sessionStore.save(updated)
                return updated.accessToken
            case .unauthorized, .undocumented, .notImplemented:
                sessionStore.clear()
                await onSignOut()
                throw APIError.unauthorized
            }
        }
        refreshTask = task
        return try await task.value
    }
}

// MARK: - Disk Image Cache in App Group

public actor MediaCache {
    private let directory: URL

    public init(directory: URL = AppGroupConfig.mediaCacheDirectory()) {
        self.directory = directory
    }

    public func fileURL(for relativePath: String) -> URL {
        let sanitized = relativePath
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .replacingOccurrences(of: "/", with: "__")
        return directory.appendingPathComponent(sanitized)
    }

    public func cachedImageData(for relativePath: String) -> Data? {
        let url = fileURL(for: relativePath)
        return try? Data(contentsOf: url)
    }

    public func hasCachedImage(for relativePath: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: relativePath).path)
    }

    public func store(_ data: Data, for relativePath: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: fileURL(for: relativePath), options: .atomic)
    }

    public func clearAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}
