// SPDX-License-Identifier: MIT
// HTTP client tests with a stubbed URLProtocol, after the GNOME extension's tests/api.test.js.

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import HeadroomCore

final class StubProtocol: URLProtocol {
    struct Reply {
        var status: Int
        var body: String
        var headers: [String: String] = [:]
    }

    nonisolated(unsafe) static var routes: [String: Reply] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        StubProtocol.requests.append(request)
        let reply = StubProtocol.routes[request.url!.path] ?? Reply(status: 404, body: "{}")
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class FakeSettings: UsageClientSettings, @unchecked Sendable {
    var authSource: AuthSource = .auto
    var claudeConfigDir = ""
    var organizationId = ""
}

struct FakeCredentials: CredentialStore {
    var claudeCode: String?
    var key: String?

    func claudeCodeCredentials(configDir: String) throws -> (json: String, location: String)? {
        claudeCode.map { ($0, "test") }
    }

    func hasClaudeCodeLogin(configDir: String) -> Bool { claudeCode != nil }
    func sessionKey() throws -> String? { key }
}

private let usageBody = #"{"five_hour": {"utilization": 41, "resets_at": "2026-12-20T14:00:00Z"}, "seven_day": {"utilization": 12}}"#
private let validLogin = #"{"claudeAiOauth": {"accessToken": "tok", "expiresAt": 99999999999999, "subscriptionType": "max"}}"#

final class UsageClientTests: XCTestCase {
    var settings = FakeSettings()

    override func setUp() {
        StubProtocol.routes = [:]
        StubProtocol.requests = []
        settings = FakeSettings()
    }

    func client(_ creds: FakeCredentials) -> UsageClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubProtocol.self]
        return UsageClient(settings: settings, credentials: creds, session: URLSession(configuration: config),
                           oauthUsageURL: URL(string: "https://stub.test/api/oauth/usage")!,
                           claudeAiAPI: URL(string: "https://stub.test/api")!,
                           statusURL: URL(string: "https://stub.test/status")!)
    }

    func testStatusNeedsNoLogin() async throws {
        StubProtocol.routes["/status"] = .init(status: 200, body: #"{"components": [{"name": "Claude Code", "status": "major_outage"}]}"#)
        let problem = try await client(FakeCredentials(claudeCode: validLogin, key: "sk-ant-x")).fetchStatus()
        XCTAssertEqual(problem?.title, "Claude Code is down")
        let request = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
    }

    func testClaudeCodeLogin() async throws {
        StubProtocol.routes["/api/oauth/usage"] = .init(status: 200, body: usageBody)
        let result = try await client(FakeCredentials(claudeCode: validLogin)).fetch()
        XCTAssertEqual(result.source, "Claude Code")
        XCTAssertEqual(result.plan, "max")
        XCTAssertEqual(result.usage.session?.percent, 41)
        let req = try XCTUnwrap(StubProtocol.requests.first)
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
        XCTAssertEqual(req.value(forHTTPHeaderField: "anthropic-beta"), "oauth-2025-04-20")
    }

    func testExpiredLoginNeedsSignIn() async {
        let expired = #"{"claudeAiOauth": {"accessToken": "tok", "expiresAt": 1}}"#
        do {
            _ = try await client(FakeCredentials(claudeCode: expired)).fetch()
            XCTFail("expected an error")
        } catch let e as UsageError {
            XCTAssertTrue(e.auth)
            XCTAssertTrue(StubProtocol.requests.isEmpty)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testNoLoginAtAll() async {
        do {
            _ = try await client(FakeCredentials()).fetch()
            XCTFail("expected an error")
        } catch let e as UsageError {
            XCTAssertTrue(e.auth)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testRejectedAndRateLimited() async {
        StubProtocol.routes["/api/oauth/usage"] = .init(status: 401, body: "{}")
        do {
            _ = try await client(FakeCredentials(claudeCode: validLogin)).fetch()
            XCTFail("expected an error")
        } catch let e as UsageError {
            XCTAssertTrue(e.auth)
            XCTAssertEqual(e.status, 401)
        } catch {
            XCTFail("unexpected \(error)")
        }

        StubProtocol.routes["/api/oauth/usage"] = .init(status: 429, body: "{}", headers: ["Retry-After": "120"])
        do {
            _ = try await client(FakeCredentials(claudeCode: validLogin)).fetch()
            XCTFail("expected an error")
        } catch let e as UsageError {
            XCTAssertTrue(e.rateLimited)
            XCTAssertEqual(e.retryAfter, 120)
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testSessionKeyPicksOrganizationAndRemembersIt() async throws {
        StubProtocol.routes["/api/organizations"] = .init(status: 200, body: #"[{"uuid": "a", "capabilities": ["api"]}, {"uuid": "b", "capabilities": ["chat"]}]"#)
        StubProtocol.routes["/api/organizations/b/usage"] = .init(status: 200, body: usageBody)
        StubProtocol.routes["/api/organizations/b/overage_spend_limit"] = .init(status: 200, body: #"{"is_enabled": true, "used_credits": 250, "monthly_credit_limit": 1000}"#)
        let result = try await client(FakeCredentials(key: "sk-ant-test")).fetch()
        XCTAssertEqual(result.source, "claude.ai")
        XCTAssertEqual(settings.organizationId, "b")
        XCTAssertEqual(result.usage.extra, ExtraUsage(used: 2.5, limit: 10, currency: "USD"))
        XCTAssertEqual(StubProtocol.requests.first?.value(forHTTPHeaderField: "Cookie"), "sessionKey=sk-ant-test")
    }

    func testStaleOrganizationIsForgotten() async {
        settings.organizationId = "gone"
        settings.authSource = .sessionKey
        StubProtocol.routes["/api/organizations/gone/usage"] = .init(status: 404, body: "{}")
        do {
            _ = try await client(FakeCredentials(key: "k")).fetch()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(settings.organizationId, "")
        }
    }
}
