import AppKit
import Foundation
import Network
import WorkspaceManagerCore

enum GrokOAuthClientError: LocalizedError {
    case cancelled
    case message(String)

    var errorDescription: String? {
        switch self {
        case .cancelled:
            return "已取消登录。"
        case .message(let text):
            return text
        }
    }
}

enum GrokOAuthClient {
    static func signIn(
        proxyURL: String,
        timeoutSeconds: Int,
        onHint: @escaping @MainActor (String) -> Void,
        onSignedIn: @escaping @MainActor (GrokOAuthSession) -> Void
    ) async throws -> GrokOAuthSession {
        let session: GrokOAuthSession
        if let browser = try await browserSignIn(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds, onHint: onHint) {
            session = browser
        } else {
            session = try await deviceSignIn(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds, onHint: onHint)
        }
        await onSignedIn(session)
        return await labeled(session, proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
    }

    static func refresh(
        _ session: GrokOAuthSession,
        proxyURL: String,
        timeoutSeconds: Int
    ) async throws -> GrokOAuthSession {
        let data = try await postForm(
            url: GrokOAuth.tokenURL,
            fields: [
                "grant_type": "refresh_token",
                "client_id": GrokOAuth.clientID,
                "refresh_token": session.refreshToken
            ],
            proxyURL: proxyURL,
            timeoutSeconds: timeoutSeconds
        )
        let poll = GrokOAuth.parseTokenPoll(data.body, statusCode: data.status, now: Date(), previous: session)
        guard case .approved(let refreshed) = poll else {
            throw GrokOAuthClientError.message("订阅登录已失效，请重新登录。")
        }
        return refreshed
    }

    private static func browserSignIn(
        proxyURL: String,
        timeoutSeconds: Int,
        onHint: @escaping @MainActor (String) -> Void
    ) async throws -> GrokOAuthSession? {
        let verifier = GrokOAuth.codeVerifier()
        let challenge = GrokOAuth.codeChallenge(verifier: verifier)
        let state = GrokOAuth.codeVerifier()
        guard let authorize = GrokOAuth.browserAuthorizeURL(challenge: challenge, state: state) else { return nil }
        let waiter = LoopbackCodeWaiter()
        guard await waiter.start() else { return nil }
        defer { waiter.stop() }
        await onHint("已在浏览器打开登录页。完成后会自动回到这里。")
        async let pendingCode = waiter.code(expectedState: state, timeout: 180)
        NSWorkspace.shared.open(authorize)
        let code: String
        do {
            code = try await pendingCode
        } catch GrokOAuthClientError.cancelled {
            throw GrokOAuthClientError.cancelled
        } catch GrokOAuthClientError.message(let text) {
            if text == "登录超时，请重试。" { return nil }
            throw GrokOAuthClientError.message(text)
        } catch {
            return nil
        }
        await onHint("正在完成登录…")
        return try await exchange(
            fields: [
                "grant_type": "authorization_code",
                "client_id": GrokOAuth.clientID,
                "code": code,
                "redirect_uri": GrokOAuth.redirectURI,
                "code_verifier": verifier
            ],
            proxyURL: proxyURL,
            timeoutSeconds: timeoutSeconds
        )
    }

    private static func deviceSignIn(
        proxyURL: String,
        timeoutSeconds: Int,
        onHint: @escaping @MainActor (String) -> Void
    ) async throws -> GrokOAuthSession {
        let started = try await postForm(
            url: GrokOAuth.deviceCodeURL,
            fields: [
                "client_id": GrokOAuth.clientID,
                "scope": GrokOAuth.scope
            ],
            proxyURL: proxyURL,
            timeoutSeconds: timeoutSeconds
        )
        guard let challenge = GrokOAuth.parseDeviceChallenge(started.body) else {
            throw GrokOAuthClientError.message("无法开始登录。")
        }
        await onHint("在浏览器打开 \(challenge.verificationURL.absoluteString)，输入代码 \(challenge.userCode)。")
        NSWorkspace.shared.open(challenge.verificationURL)
        let deadline = Date().addingTimeInterval(challenge.expiresIn)
        var interval = challenge.interval
        while Date() < deadline {
            try Task.checkCancellation()
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            let polled = try await postForm(
                url: GrokOAuth.tokenURL,
                fields: [
                    "grant_type": "urn:ietf:params:oauth:grant-type:device_code",
                    "client_id": GrokOAuth.clientID,
                    "device_code": challenge.deviceCode
                ],
                proxyURL: proxyURL,
                timeoutSeconds: timeoutSeconds
            )
            switch GrokOAuth.parseTokenPoll(polled.body, statusCode: polled.status, now: Date()) {
            case .pending:
                continue
            case .slowDown:
                interval += 5
            case .approved(let session):
                return session
            case .failed(let message):
                throw GrokOAuthClientError.message(message)
            }
        }
        throw GrokOAuthClientError.message("登录码已过期，请重试。")
    }

    private static func exchange(
        fields: [String: String],
        proxyURL: String,
        timeoutSeconds: Int
    ) async throws -> GrokOAuthSession {
        let data = try await postForm(url: GrokOAuth.tokenURL, fields: fields, proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let poll = GrokOAuth.parseTokenPoll(data.body, statusCode: data.status, now: Date())
        guard case .approved(let session) = poll else {
            if case .failed(let message) = poll {
                throw GrokOAuthClientError.message(message)
            }
            throw GrokOAuthClientError.message("登录失败。")
        }
        return session
    }

    private static func labeled(
        _ session: GrokOAuthSession,
        proxyURL: String,
        timeoutSeconds: Int
    ) async -> GrokOAuthSession {
        var labeled = session
        var request = URLRequest(url: GrokOAuth.userInfoURL)
        request.setValue(GrokTransport.authorizationValue(session.accessToken), forHTTPHeaderField: "Authorization")
        request.timeoutInterval = TimeInterval(max(15, min(60, timeoutSeconds)))
        let sessionHTTP = GeminiClient.makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        if let (data, response) = try? await sessionHTTP.data(for: request),
           let http = response as? HTTPURLResponse,
           (200..<300).contains(http.statusCode) {
            labeled.accountLabel = GrokOAuth.accountLabel(fromUserInfo: data)
        }
        return labeled
    }

    private struct FormResult {
        var status: Int
        var body: Data
    }

    private static func postForm(
        url: URL,
        fields: [String: String],
        proxyURL: String,
        timeoutSeconds: Int
    ) async throws -> FormResult {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = TimeInterval(max(15, min(120, timeoutSeconds)))
        request.httpBody = GrokOAuth.formBody(fields)
        let session = GeminiClient.makeSession(proxyURL: proxyURL, timeoutSeconds: timeoutSeconds)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GrokOAuthClientError.message("登录请求失败。")
        }
        return FormResult(status: http.statusCode, body: data)
    }
}

private final class LoopbackCodeWaiter {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "grok.oauth.loopback")
    private var waiting: CheckedContinuation<String, Error>?
    private var expectedState = ""
    private var resumed = false

    func start() async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: 56121) else { return false }
        guard let listener = try? NWListener(using: .tcp, on: port) else { return false }
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in
            self?.receive(connection)
        }
        let ready = await withCheckedContinuation { continuation in
            let lock = NSLock()
            var finished = false
            listener.stateUpdateHandler = { state in
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                switch state {
                case .ready:
                    finished = true
                    continuation.resume(returning: true)
                case .failed, .cancelled:
                    finished = true
                    continuation.resume(returning: false)
                default:
                    break
                }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 1.5) {
                lock.lock()
                defer { lock.unlock() }
                guard !finished else { return }
                finished = true
                continuation.resume(returning: false)
            }
        }
        if !ready {
            listener.cancel()
            self.listener = nil
        }
        return ready
    }

    func stop() {
        listener?.cancel()
        listener = nil
        finish(Result.failure(GrokOAuthClientError.cancelled))
    }

    func code(expectedState: String, timeout: TimeInterval) async throws -> String {
        self.expectedState = expectedState
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                try await withCheckedThrowingContinuation { continuation in
                    self.queue.sync {
                        self.waiting = continuation
                    }
                }
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                throw GrokOAuthClientError.message("登录超时，请重试。")
            }
            let value = try await group.next()!
            group.cancelAll()
            return value
        }
    }

    private func finish(_ result: Result<String, Error>) {
        queue.async {
            guard !self.resumed, let continuation = self.waiting else { return }
            self.resumed = true
            self.waiting = nil
            switch result {
            case .success(let code):
                continuation.resume(returning: code)
            case .failure(let error):
                continuation.resume(throwing: error)
            }
        }
    }

    private func receive(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let first = text.split(separator: "\r\n", maxSplits: 1).first.map(String.init) ?? ""
            let parts = first.split(separator: " ")
            let path = parts.count >= 2 ? String(parts[1]) : ""
            let page = """
            HTTP/1.1 200 OK\r
            Content-Type: text/html; charset=utf-8\r
            Connection: close\r
            \r
            <html><body><p>登录完成，可以关闭此页。</p></body></html>
            """
            connection.send(content: Data(page.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
            guard let self, let url = URL(string: "http://127.0.0.1:56121\(path)"),
                  let code = GrokOAuth.callbackCode(url: url, expectedState: self.expectedState) else {
                return
            }
            self.finish(Result.success(code))
        }
    }
}
