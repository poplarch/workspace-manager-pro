import CryptoKit
import Foundation
import Security

public struct AppSecrets: Equatable, Codable {
    public var geminiAPIKey: String
    public var grokAPIKey: String
    public var grokOAuth: GrokOAuthSession?

    public init(geminiAPIKey: String = "", grokAPIKey: String = "", grokOAuth: GrokOAuthSession? = nil) {
        self.geminiAPIKey = geminiAPIKey
        self.grokAPIKey = grokAPIKey
        self.grokOAuth = grokOAuth
    }

    public var isEmpty: Bool {
        geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && grokAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && grokOAuth == nil
    }

    public func encoded() -> String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ raw: String) -> AppSecrets? {
        guard let data = raw.data(using: .utf8),
              let secrets = try? JSONDecoder().decode(AppSecrets.self, from: data) else {
            return nil
        }
        return secrets
    }
}

public struct GrokOAuthSession: Equatable, Codable {
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: TimeInterval
    public var accountLabel: String

    public init(accessToken: String, refreshToken: String, expiresAt: TimeInterval, accountLabel: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.accountLabel = accountLabel
    }

    public func needsRefresh(at now: Date, skew: TimeInterval = 300) -> Bool {
        now.timeIntervalSince1970 + skew >= expiresAt
    }

    public func encoded() -> String {
        let data = (try? JSONEncoder().encode(self)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ raw: String) -> GrokOAuthSession? {
        guard let data = raw.data(using: .utf8),
              let session = try? JSONDecoder().decode(GrokOAuthSession.self, from: data),
              !session.accessToken.isEmpty else {
            return nil
        }
        return session
    }
}

public enum GrokAuthChoice: Equatable {
    case subscription(accessToken: String)
    case refresh(GrokOAuthSession)
    case apiKey(String)
    case missing
}

public struct GrokDeviceChallenge: Equatable {
    public var deviceCode: String
    public var userCode: String
    public var verificationURL: URL
    public var interval: TimeInterval
    public var expiresIn: TimeInterval
}

public enum GrokDevicePoll: Equatable {
    case pending
    case slowDown
    case approved(GrokOAuthSession)
    case failed(String)
}

public enum GrokOAuth {
    public static let clientID = "b1a00492-073a-47ea-816f-4c329264a828"
    public static let scope = "openid profile email offline_access grok-cli:access api:access"
    public static let redirectURI = "http://127.0.0.1:56121/callback"
    public static let deviceCodeURL = URL(string: "https://auth.x.ai/oauth2/device/code")!
    public static let tokenURL = URL(string: "https://auth.x.ai/oauth2/token")!
    public static let authorizeURL = URL(string: "https://auth.x.ai/oauth2/authorize")!
    public static let userInfoURL = URL(string: "https://auth.x.ai/oauth2/userinfo")!

    public static func choose(session: GrokOAuthSession?, apiKey: String, now: Date = Date()) -> GrokAuthChoice {
        if let session, !session.accessToken.isEmpty {
            if session.needsRefresh(at: now) {
                if !session.refreshToken.isEmpty {
                    return .refresh(session)
                }
            } else {
                return .subscription(accessToken: session.accessToken)
            }
        }
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.isEmpty { return .missing }
        return .apiKey(key)
    }

    public static func parseDeviceChallenge(_ data: Data) -> GrokDeviceChallenge? {
        guard let obj = jsonObject(data) else { return nil }
        guard let deviceCode = string(obj, "device_code"),
              let userCode = string(obj, "user_code"),
              let expires = positive(obj, "expires_in") else {
            return nil
        }
        let rawURI = string(obj, "verification_uri_complete") ?? string(obj, "verification_uri") ?? ""
        guard let url = URL(string: rawURI), url.scheme == "https" else { return nil }
        let interval = positive(obj, "interval") ?? 5
        return GrokDeviceChallenge(
            deviceCode: deviceCode,
            userCode: userCode,
            verificationURL: url,
            interval: interval,
            expiresIn: expires
        )
    }

    public static func parseTokenPoll(_ data: Data, statusCode: Int, now: Date, previous: GrokOAuthSession? = nil) -> GrokDevicePoll {
        guard let obj = jsonObject(data) else {
            return .failed("登录返回无法解析。")
        }
        if let error = obj["error"] as? String {
            switch error {
            case "authorization_pending":
                return .pending
            case "slow_down":
                return .slowDown
            case "access_denied", "authorization_denied":
                return .failed("登录被拒绝。")
            case "expired_token":
                return .failed("登录码已过期，请重试。")
            default:
                let detail = (obj["error_description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return .failed(detail.isEmpty ? "登录失败。" : detail)
            }
        }
        guard (200..<300).contains(statusCode), let session = session(from: obj, now: now, previous: previous) else {
            return .failed("登录失败。")
        }
        return .approved(session)
    }

    public static func accountLabel(fromUserInfo data: Data) -> String {
        guard let obj = jsonObject(data) else { return "已登录" }
        for key in ["email", "preferred_username", "name"] {
            if let value = string(obj, key) { return value }
        }
        return "已登录"
    }

    public static func codeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return base64URL(Data(bytes))
    }

    public static func codeChallenge(verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return base64URL(Data(digest))
    }

    public static func browserAuthorizeURL(challenge: String, state: String) -> URL? {
        var parts = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)
        parts?.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        return parts?.url
    }

    public static func formBody(_ fields: [String: String]) -> Data {
        let encoded = fields.map { key, value in
            "\(percent(key))=\(percent(value))"
        }.joined(separator: "&")
        return Data(encoded.utf8)
    }

    public static func callbackCode(url: URL, expectedState: String) -> String? {
        guard url.host == "127.0.0.1" || url.host == "localhost" else { return nil }
        guard url.path == "/callback" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let state = items.first { $0.name == "state" }?.value ?? ""
        guard state == expectedState else { return nil }
        let code = items.first { $0.name == "code" }?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return code.isEmpty ? nil : code
    }

    private static func session(from obj: [String: Any], now: Date, previous: GrokOAuthSession?) -> GrokOAuthSession? {
        guard let access = string(obj, "access_token") else { return nil }
        let refresh = string(obj, "refresh_token") ?? previous?.refreshToken ?? ""
        guard !refresh.isEmpty else { return nil }
        let expiresIn = positive(obj, "expires_in") ?? 3600
        return GrokOAuthSession(
            accessToken: access,
            refreshToken: refresh,
            expiresAt: now.timeIntervalSince1970 + expiresIn,
            accountLabel: previous?.accountLabel ?? "已登录"
        )
    }

    private static func jsonObject(_ data: Data) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func string(_ obj: [String: Any], _ key: String) -> String? {
        let value = (obj[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    private static func positive(_ obj: [String: Any], _ key: String) -> TimeInterval? {
        if let number = obj[key] as? NSNumber {
            let value = number.doubleValue
            return value > 0 ? value : nil
        }
        return nil
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func percent(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
