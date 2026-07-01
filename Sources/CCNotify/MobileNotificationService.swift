import CCNotifyCore
import Combine
import Foundation

@MainActor
final class MobileNotificationService: ObservableObject {
    @Published private(set) var isPaired: Bool
    @Published private(set) var statusMessage: String?
    @Published private(set) var isWorking = false
    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: Keys.enabled) }
    }

    let idleThreshold: TimeInterval = 15

    private let defaults: UserDefaults
    private let session: URLSession
    private var pendingTasks: [UUID: Task<Void, Never>] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        session = URLSession(configuration: configuration)

        let channel = defaults.string(forKey: Keys.channelID)
        isPaired = channel?.isEmpty == false && KeychainStore.token() != nil
        enabled = defaults.object(forKey: Keys.enabled) as? Bool ?? true
    }

    var relayURL: URL {
        let configured = Bundle.main.object(forInfoDictionaryKey: "CCNotifyRelayURL") as? String
        return URL(string: configured ?? "http://localhost:3000")!
    }

    func pair(code: String) async {
        let normalized = code
            .uppercased()
            .filter { $0.isLetter || $0.isNumber }
        guard normalized.count == 8 else {
            statusMessage = "Enter the eight-character code shown on your iPhone."
            return
        }

        isWorking = true
        statusMessage = "Pairing…"
        defer { isWorking = false }

        do {
            let payload = try JSONEncoder().encode(PairRequest(code: normalized))
            let response: PairResponse = try await post(
                path: "/api/pairing/complete",
                payload: payload,
                token: nil
            )
            try KeychainStore.saveToken(response.token)
            defaults.set(response.channelID, forKey: Keys.channelID)
            isPaired = true
            enabled = true
            statusMessage = "iPhone paired successfully."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func unpair() {
        pendingTasks.values.forEach { $0.cancel() }
        pendingTasks.removeAll()
        KeychainStore.removeToken()
        defaults.removeObject(forKey: Keys.channelID)
        isPaired = false
        statusMessage = "iPhone disconnected."
    }

    func sendTest() async {
        guard let credentials else {
            statusMessage = "Pair an iPhone first."
            return
        }
        isWorking = true
        statusMessage = "Sending test notification…"
        defer { isWorking = false }

        do {
            try await send(
                id: UUID(),
                projectName: "CCNotify",
                eventType: "unknown",
                message: "Mobile notifications are working.",
                credentials: credentials
            )
            statusMessage = "Test notification sent."
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    func handle(_ event: HookEvent) {
        guard enabled, credentials != nil else { return }

        pendingTasks[event.id]?.cancel()
        pendingTasks[event.id] = Task { [weak self] in
            guard let self else { return }
            defer { self.pendingTasks[event.id] = nil }
            let remaining = max(0, idleThreshold - MacIdleDetector.idleSeconds())
            if remaining > 0 {
                try? await Task.sleep(for: .seconds(remaining))
            }
            guard !Task.isCancelled, MacIdleDetector.idleSeconds() >= idleThreshold else { return }
            await send(event)
        }
    }

    func resolve(_ event: HookEvent) {
        pendingTasks[event.id]?.cancel()
        pendingTasks[event.id] = nil
        guard let credentials else { return }
        Task { [weak self] in
            await self?.resolveRemote(eventID: event.id, credentials: credentials)
        }
    }

    private func send(_ event: HookEvent) async {
        guard let credentials else { return }
        let message: String
        switch event.notificationType {
        case "permission_prompt":
            message = "Claude Code needs your permission to continue."
        case "idle_prompt":
            message = "Claude Code has finished and is waiting for your next prompt."
        default:
            message = "Claude Code needs your attention."
        }

        do {
            try await send(
                id: event.id,
                projectName: event.projectName,
                eventType: event.notificationType,
                message: message,
                credentials: credentials
            )
            statusMessage = "Last mobile alert sent at \(Date().formatted(date: .omitted, time: .shortened))."
        } catch {
            statusMessage = "Mobile alert failed: \(error.localizedDescription)"
        }
    }

    private func send(
        id: UUID,
        projectName: String,
        eventType: String,
        message: String,
        credentials: Credentials
    ) async throws {
        let payload = NotificationRequest(
            id: id,
            projectName: String(projectName.prefix(100)),
            eventType: ["permission_prompt", "idle_prompt"].contains(eventType) ? eventType : "unknown",
            message: message,
            timestamp: Date()
        )
        let data = try JSONEncoder.ccNotify.encode(payload)
        let _: SendResponse = try await post(
            path: "/api/channels/\(credentials.channelID)/notify",
            payload: data,
            token: credentials.token
        )
    }

    private func resolveRemote(eventID: UUID, credentials: Credentials) async {
        var request = URLRequest(
            url: relayURL.appending(path: "/api/channels/\(credentials.channelID)/alerts/\(eventID.uuidString.lowercased())")
        )
        request.httpMethod = "DELETE"
        request.setValue("Bearer \(credentials.token)", forHTTPHeaderField: "authorization")
        request.setValue("no-store", forHTTPHeaderField: "cache-control")
        _ = try? await session.data(for: request)
    }

    private func post<Response: Decodable>(
        path: String,
        payload: Data,
        token: String?
    ) async throws -> Response {
        var request = URLRequest(url: relayURL.appending(path: path))
        request.httpMethod = "POST"
        request.httpBody = payload
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("no-store", forHTTPHeaderField: "cache-control")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization") }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw RelayError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let error = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw RelayError.server(error?.error ?? "Relay request failed (\(http.statusCode)).")
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private var credentials: Credentials? {
        guard
            let channelID = defaults.string(forKey: Keys.channelID),
            let token = KeychainStore.token()
        else { return nil }
        return Credentials(channelID: channelID, token: token)
    }

    private enum Keys {
        static let channelID = "mobile.channel-id"
        static let enabled = "mobile.enabled"
    }
}

private struct Credentials {
    let channelID: String
    let token: String
}

private struct PairRequest: Encodable { let code: String }

private struct PairResponse: Decodable {
    let channelID: String
    let token: String

    enum CodingKeys: String, CodingKey {
        case channelID = "channelId"
        case token
    }
}

private struct SendResponse: Decodable { let sent: Bool }
private struct ErrorResponse: Decodable { let error: String }

private struct NotificationRequest: Encodable {
    let id: UUID
    let projectName: String
    let eventType: String
    let message: String
    let timestamp: Date
}

private enum RelayError: LocalizedError {
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "The relay returned an invalid response."
        case let .server(message): message
        }
    }
}

private extension JSONEncoder {
    static let ccNotify: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()
}
