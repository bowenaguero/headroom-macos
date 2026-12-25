// SPDX-License-Identifier: MIT
//
// Fetches usage from Anthropic. Two sign-in methods:
//
//  * Claude Code: reads the OAuth access token the `claude` CLI keeps (in the
//    macOS Keychain, or ~/.claude/.credentials.json) and calls the OAuth
//    usage endpoint. The token is only read, never refreshed.
//  * claude.ai session key: a `sessionKey` cookie the user pastes in the
//    settings, kept in the Keychain.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AuthSource: String, CaseIterable, Sendable {
    case auto
    case claudeCode = "claude-code"
    case sessionKey = "session-key"
}

/// Where credentials come from. The app backs this with the Keychain; tests use fakes.
public protocol CredentialStore: Sendable {
    /// The Claude Code credentials JSON and where it was found, or nil if there is no login.
    func claudeCodeCredentials(configDir: String) throws -> (json: String, location: String)?
    /// Whether a Claude Code login exists, without reading it (no Keychain prompt).
    func hasClaudeCodeLogin(configDir: String) -> Bool
    /// The saved claude.ai session key, or nil.
    func sessionKey() throws -> String?
}

public struct UsageError: Error, Equatable, LocalizedError, Sendable {
    public var message: String
    /// Signing in again would fix it.
    public var auth: Bool
    public var status: Int?
    public var retryAfter: Double?

    public init(_ message: String, auth: Bool = false, status: Int? = nil, retryAfter: Double? = nil) {
        self.message = message
        self.auth = auth
        self.status = status
        self.retryAfter = retryAfter
    }

    public var errorDescription: String? { message }
    public var rateLimited: Bool { status == 429 }
}

public struct UsageResult: Equatable, Sendable {
    public var usage: Usage
    /// "Claude Code" or "claude.ai".
    public var source: String
    public var plan: String?

    public init(usage: Usage, source: String, plan: String? = nil) {
        self.usage = usage
        self.source = source
        self.plan = plan
    }
}

/// Settings the client reads, and the organization id it remembers.
public protocol UsageClientSettings: AnyObject, Sendable {
    var authSource: AuthSource { get }
    var claudeConfigDir: String { get }
    var organizationId: String { get set }
}

public final class UsageClient: @unchecked Sendable {
    public static let oauthUsageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    public static let claudeAiAPI = URL(string: "https://claude.ai/api")!
    public static let statusURL = URL(string: "https://status.claude.com/api/v2/summary.json")!

    let settings: UsageClientSettings
    let credentials: CredentialStore
    let session: URLSession
    let oauthUsageURL: URL
    let claudeAiAPI: URL
    let statusURL: URL

    public init(settings: UsageClientSettings, credentials: CredentialStore, session: URLSession? = nil,
                oauthUsageURL: URL = UsageClient.oauthUsageURL, claudeAiAPI: URL = UsageClient.claudeAiAPI,
                statusURL: URL = UsageClient.statusURL) {
        self.settings = settings
        self.credentials = credentials
        self.oauthUsageURL = oauthUsageURL
        self.claudeAiAPI = claudeAiAPI
        self.statusURL = statusURL
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.httpCookieStorage = nil
            config.httpShouldSetCookies = false
            config.urlCache = nil
            config.httpAdditionalHeaders = ["User-Agent": "Headroom/0.1 (macOS)"]
            self.session = URLSession(configuration: config)
        }
    }

    public func fetch() async throws -> UsageResult {
        switch settings.authSource {
        case .claudeCode:
            return try await fetchWithClaudeCode()
        case .sessionKey:
            return try await fetchWithSessionKey(try requireSessionKey())
        case .auto:
            // Prefer the Claude Code login, fall back to a saved session key.
            if credentials.hasClaudeCodeLogin(configDir: settings.claudeConfigDir) {
                return try await fetchWithClaudeCode()
            }
            if let key = try? credentials.sessionKey(), !key.isEmpty {
                return try await fetchWithSessionKey(key)
            }
            throw UsageError("Log in to Claude Code on this Mac, or add a claude.ai session key in Settings.", auth: true)
        }
    }

    /// What is wrong with Claude Code according to Claude's public status page,
    /// or nil. Needs no login, and sends none.
    public func fetchStatus() async throws -> ServiceProblem? {
        ServiceProblem.parse(try await getJSON(statusURL, headers: [:]))
    }

    func fetchWithClaudeCode() async throws -> UsageResult {
        let found: (json: String, location: String)?
        do {
            found = try credentials.claudeCodeCredentials(configDir: settings.claudeConfigDir)
        } catch {
            throw UsageError("Couldn’t read your Claude Code login (\(error.localizedDescription)).", auth: true)
        }
        guard let found else {
            throw UsageError("No Claude Code login found. Run `claude` and log in.", auth: true)
        }
        let creds: ClaudeCodeCredentials
        do {
            creds = try parseCredentials(found.json)
        } catch UsageParseError.invalidCredentials(let message) {
            throw UsageError("\(message) (\(found.location)).", auth: true)
        }
        if creds.expired {
            throw UsageError("Your Claude Code login has expired. Run `claude` once to refresh it.", auth: true)
        }
        let json = try await getJSON(oauthUsageURL, headers: [
            "Authorization": "Bearer \(creds.accessToken)",
            "anthropic-beta": "oauth-2025-04-20",
        ])
        return UsageResult(usage: try parse(json), source: "Claude Code", plan: creds.plan)
    }

    func requireSessionKey() throws -> String {
        let key: String?
        do {
            key = try credentials.sessionKey()
        } catch {
            throw UsageError("Couldn’t read the session key from your Keychain (\(error.localizedDescription)).", auth: true)
        }
        guard let key, !key.isEmpty else {
            throw UsageError("No claude.ai session key saved. Add one in Headroom’s settings.", auth: true)
        }
        return key
    }

    func fetchWithSessionKey(_ sessionKey: String) async throws -> UsageResult {
        let headers = [
            "Cookie": "sessionKey=\(sessionKey)",
            "Referer": "https://claude.ai",
            "Origin": "https://claude.ai",
        ]
        var orgId = settings.organizationId
        if orgId.isEmpty {
            let orgs = try await getJSON(claudeAiAPI.appendingPathComponent("organizations"), headers: headers)
            guard let org = pickOrganization(orgs), let uuid = org["uuid"] as? String else {
                throw UsageError("This claude.ai account has no organizations.", auth: true)
            }
            orgId = uuid
            settings.organizationId = uuid
        }
        let base = claudeAiAPI.appendingPathComponent("organizations").appendingPathComponent(orgId)
        let json: Any
        do {
            json = try await getJSON(base.appendingPathComponent("usage"), headers: headers)
        } catch let e as UsageError where e.status == 403 || e.status == 404 {
            // A stale organization id (after switching accounts): pick again next time.
            settings.organizationId = ""
            throw e
        }
        var usage = try parse(json)
        if usage.extra == nil {
            // Extra usage is optional: many plans do not have it.
            if let spend = try? await getJSON(base.appendingPathComponent("overage_spend_limit"), headers: headers) {
                usage.extra = parseExtraUsage(spend)
            }
        }
        return UsageResult(usage: usage, source: "claude.ai", plan: nil)
    }

    private func parse(_ json: Any) throws -> Usage {
        do {
            return try parseUsage(json)
        } catch {
            throw UsageError("Claude returned usage in a form Headroom doesn’t understand.")
        }
    }

    func getJSON(_ url: URL, headers: [String: String]) async throws -> Any {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw UsageError(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 {
            throw UsageError("Claude rejected the credentials. Sign in again and retry.", auth: true, status: status)
        }
        if status == 429 {
            let header = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
            throw UsageError("Rate limited by Claude. Headroom will retry later.", status: status, retryAfter: parseRetryAfter(header))
        }
        guard (200..<300).contains(status) else {
            throw UsageError("Claude returned HTTP \(status).", status: status)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw UsageError("Claude returned a response that is not JSON.")
        }
        return json
    }
}

/// Reads Claude Code's credentials file: <dir>/.credentials.json, where dir
/// is the configured folder, $CLAUDE_CONFIG_DIR, or ~/.claude.
public func claudeCredentialsFile(configDir: String, environment: [String: String] = ProcessInfo.processInfo.environment,
                                  home: String = NSHomeDirectory()) -> String {
    var dir = configDir.trimmingCharacters(in: .whitespaces)
    if dir.isEmpty {
        let env = environment["CLAUDE_CONFIG_DIR"]?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        dir = (env?.isEmpty == false ? env! : home + "/.claude")
    } else {
        dir = expandHome(dir, home: home)
    }
    return (dir as NSString).appendingPathComponent(".credentials.json")
}
