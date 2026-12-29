import Foundation

public struct AppReleaseInfo: Equatable, Sendable {
    public let version: String
    public let tagName: String
    public let title: String
    public let releaseNotes: String
    public let publishedAt: String
    public let htmlURL: URL
    public let dmgDownloadURL: URL?
    public let dmgAssetName: String?
    public let dmgSizeBytes: Int64?

    public init(
        version: String,
        tagName: String,
        title: String,
        releaseNotes: String,
        publishedAt: String,
        htmlURL: URL,
        dmgDownloadURL: URL?,
        dmgAssetName: String?,
        dmgSizeBytes: Int64?
    ) {
        self.version = version
        self.tagName = tagName
        self.title = title
        self.releaseNotes = releaseNotes
        self.publishedAt = publishedAt
        self.htmlURL = htmlURL
        self.dmgDownloadURL = dmgDownloadURL
        self.dmgAssetName = dmgAssetName
        self.dmgSizeBytes = dmgSizeBytes
    }
}

public enum SemanticVersion {
    /// Parses version strings like "v1.2.4", "1.2.4", or "1.2.4-beta.1" into numeric components.
    public static func parse(_ raw: String) -> [Int]? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        if let dashIdx = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dashIdx])
        }
        if let plusIdx = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plusIdx])
        }
        guard !cleaned.isEmpty else { return nil }
        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty else { return nil }
        var nums: [Int] = []
        nums.reserveCapacity(parts.count)
        for p in parts {
            guard let n = Int(p), n >= 0 else { return nil }
            nums.append(n)
        }
        return nums
    }

    public static func normalize(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            return String(trimmed.dropFirst())
        }
        return trimmed
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let cand = parse(candidate), let curr = parse(current) else {
            return false
        }
        let maxCount = max(cand.count, curr.count)
        for idx in 0..<maxCount {
            let c = idx < cand.count ? cand[idx] : 0
            let r = idx < curr.count ? curr[idx] : 0
            if c != r {
                return c > r
            }
        }
        return false
    }
}

public enum GitHubReleaseParserError: LocalizedError, Equatable {
    case invalidPayload
    case missingTagOrURL
    case prereleaseOrDraft

    public var errorDescription: String? {
        switch self {
        case .invalidPayload:
            return "GitHub Release 返回数据格式无效"
        case .missingTagOrURL:
            return "GitHub Release 缺少版本号或下载链接"
        case .prereleaseOrDraft:
            return "当前最新条目为预发布或草稿版本"
        }
    }
}

public enum GitHubReleaseParser {
    public static let latestReleaseAPIURL = URL(
        string: "https://api.github.com/repos/poplarch/workspace-manager-pro/releases/latest"
    )!
    public static let releasesPageURL = URL(
        string: "https://github.com/poplarch/workspace-manager-pro/releases/latest"
    )!

    public static func parseLatestRelease(data: Data) throws -> AppReleaseInfo {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GitHubReleaseParserError.invalidPayload
        }
        if let draft = json["draft"] as? Bool, draft {
            throw GitHubReleaseParserError.prereleaseOrDraft
        }
        if let prerelease = json["prerelease"] as? Bool, prerelease {
            throw GitHubReleaseParserError.prereleaseOrDraft
        }
        guard let tagName = (json["tag_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !tagName.isEmpty,
              let htmlStr = json["html_url"] as? String,
              let htmlURL = URL(string: htmlStr) else {
            throw GitHubReleaseParserError.missingTagOrURL
        }

        let version = SemanticVersion.normalize(tagName)
        let titleRaw = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = titleRaw.isEmpty ? tagName : titleRaw
        let notes = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let publishedAt = (json["published_at"] as? String) ?? ""

        var dmgURL: URL?
        var dmgName: String?
        var dmgSize: Int64?

        if let assets = json["assets"] as? [[String: Any]] {
            let dmgAssets = assets.filter {
                let name = ($0["name"] as? String ?? "").lowercased()
                return name.hasSuffix(".dmg")
            }
            let preferred = dmgAssets.first {
                ($0["name"] as? String ?? "").lowercased().contains("universal")
            } ?? dmgAssets.first

            if let asset = preferred,
               let urlStr = asset["browser_download_url"] as? String,
               let url = URL(string: urlStr) {
                dmgURL = url
                dmgName = asset["name"] as? String
                if let sizeNum = asset["size"] as? NSNumber {
                    dmgSize = sizeNum.int64Value
                }
            }
        }

        return AppReleaseInfo(
            version: version,
            tagName: tagName,
            title: title,
            releaseNotes: notes,
            publishedAt: publishedAt,
            htmlURL: htmlURL,
            dmgDownloadURL: dmgURL,
            dmgAssetName: dmgName,
            dmgSizeBytes: dmgSize
        )
    }
}
