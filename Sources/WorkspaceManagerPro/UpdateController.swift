import AppKit
import SwiftUI
import WorkspaceManagerCore

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AppReleaseInfo)
    case downloading(progress: Double, receivedBytes: Int64, totalBytes: Int64, release: AppReleaseInfo)
    case installing(stage: String, release: AppReleaseInfo)
    case error(message: String, release: AppReleaseInfo?)
}

@MainActor
final class UpdateController: NSObject, ObservableObject {
    private enum DefaultsKey {
        static let autoCheckEnabled = "wmp_auto_check_updates_enabled"
        static let skippedVersion = "wmp_skipped_update_version"
        static let lastCheckTimestamp = "wmp_last_update_check_ts"
    }

    @Published var state: UpdateState = .idle
    @Published var showUpdateSheet: Bool = false
    @Published var availableRelease: AppReleaseInfo? = nil
    @Published var autoCheckEnabled: Bool {
        didSet {
            UserDefaults.standard.set(autoCheckEnabled, forKey: DefaultsKey.autoCheckEnabled)
        }
    }
    @Published var skippedVersion: String {
        didSet {
            UserDefaults.standard.set(skippedVersion, forKey: DefaultsKey.skippedVersion)
        }
    }

    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var downloadingRelease: AppReleaseInfo?
    private var downloadWorkDir: URL?
    private var isChecking = false

    override init() {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: DefaultsKey.autoCheckEnabled) == nil {
            defaults.set(true, forKey: DefaultsKey.autoCheckEnabled)
        }
        self.autoCheckEnabled = defaults.bool(forKey: DefaultsKey.autoCheckEnabled)
        self.skippedVersion = defaults.string(forKey: DefaultsKey.skippedVersion) ?? ""
        super.init()
    }

    var currentVersion: String {
        let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        if let v = bundleVersion?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
            return v
        }
        return APP_VERSION
    }

    var targetInstallURL: URL {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL
        let path = bundleURL.path
        if bundleURL.pathExtension.lowercased() == "app",
           !path.hasPrefix("/Volumes/"),
           !path.contains("/.build/") {
            return bundleURL
        }
        return URL(fileURLWithPath: "/Applications/工作区管理器 Pro.app")
    }

    func checkForUpdatesInBackgroundIfNeeded() {
        guard autoCheckEnabled, !isChecking else { return }
        let lastTs = UserDefaults.standard.double(forKey: DefaultsKey.lastCheckTimestamp)
        let now = Date().timeIntervalSince1970
        if lastTs > 0 && (now - lastTs) < 4 * 3600 {
            return
        }
        Task {
            await performCheck(isUserInitiated: false)
        }
    }

    func checkForUpdatesManually(openSheet: Bool = true) {
        if openSheet {
            showUpdateSheet = true
        }
        guard !isChecking else { return }
        if case .downloading = state { return }
        if case .installing = state { return }
        Task {
            await performCheck(isUserInitiated: true)
        }
    }

    func skipVersion(_ version: String) {
        skippedVersion = SemanticVersion.normalize(version)
        availableRelease = nil
        state = .idle
        showUpdateSheet = false
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        downloadSession?.invalidateAndCancel()
        downloadSession = nil
        cleanupTempDir()
        if let rel = downloadingRelease {
            state = .available(rel)
        } else {
            state = .idle
        }
        downloadingRelease = nil
    }

    func startDownloadAndInstall() {
        let release: AppReleaseInfo?
        switch state {
        case .available(let r):
            release = r
        case .error(_, let r):
            release = r ?? availableRelease
        default:
            release = availableRelease
        }
        guard let rel = release else { return }
        guard let dmgURL = rel.dmgDownloadURL else {
            state = .error(message: "该版本未附带 .dmg 安装包，请前往 GitHub Release 页面手动下载。", release: rel)
            return
        }

        cleanupTempDir()
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("WorkspaceManagerProUpdate-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
        } catch {
            state = .error(message: "无法创建临时下载目录：\(error.localizedDescription)", release: rel)
            return
        }

        downloadWorkDir = workDir
        downloadingRelease = rel
        state = .downloading(progress: 0, receivedBytes: 0, totalBytes: rel.dmgSizeBytes ?? 0, release: rel)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        let session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
        downloadSession = session
        let task = session.downloadTask(with: dmgURL)
        downloadTask = task
        task.resume()
    }

    private func performCheck(isUserInitiated: Bool) async {
        isChecking = true
        if isUserInitiated {
            state = .checking
        }
        defer { isChecking = false }

        var req = URLRequest(url: GitHubReleaseParser.latestReleaseAPIURL)
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("WorkspaceManagerPro/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                if isUserInitiated {
                    state = .error(message: "GitHub 接口返回状态码 \(http.statusCode)，请稍后重试。", release: availableRelease)
                }
                return
            }
            let release = try GitHubReleaseParser.parseLatestRelease(data: data)
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: DefaultsKey.lastCheckTimestamp)

            if SemanticVersion.isNewer(release.version, than: currentVersion) {
                availableRelease = release
                if isUserInitiated {
                    state = .available(release)
                    showUpdateSheet = true
                } else if SemanticVersion.normalize(skippedVersion) != SemanticVersion.normalize(release.version) {
                    state = .available(release)
                    showUpdateSheet = true
                }
            } else {
                availableRelease = nil
                if isUserInitiated {
                    state = .upToDate(checkedAt: Date())
                }
            }
        } catch {
            if isUserInitiated {
                state = .error(message: "检查更新失败：\(error.localizedDescription)", release: availableRelease)
            }
        }
    }

    private func handleDownloadedDMG(tempFileURL: URL, release: AppReleaseInfo) {
        guard let workDir = downloadWorkDir else {
            state = .error(message: "下载临时目录丢失，请重试。", release: release)
            return
        }
        let dmgFileURL = workDir.appendingPathComponent(release.dmgAssetName ?? "update.dmg")
        do {
            if FileManager.default.fileExists(atPath: dmgFileURL.path) {
                try FileManager.default.removeItem(at: dmgFileURL)
            }
            try FileManager.default.moveItem(at: tempFileURL, to: dmgFileURL)
        } catch {
            state = .error(message: "保存安装包失败：\(error.localizedDescription)", release: release)
            return
        }

        state = .installing(stage: "正在挂载并校验安装包...", release: release)
        let targetURL = targetInstallURL

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let stagedAppURL = try Self.extractAppFromDMG(dmgFileURL: dmgFileURL, workDir: workDir)
                DispatchQueue.main.async {
                    self?.state = .installing(stage: "正在覆盖安装并重启应用...", release: release)
                }
                try Self.schedulePostExitInstallAndRelaunch(
                    stagedAppURL: stagedAppURL,
                    targetAppURL: targetURL,
                    workDir: workDir
                )
                DispatchQueue.main.async {
                    self?.showUpdateSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        NSApp.terminate(nil)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        exit(0)
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self?.cleanupTempDir()
                    self?.state = .error(message: error.localizedDescription, release: release)
                }
            }
        }
    }

    private func cleanupTempDir() {
        if let dir = downloadWorkDir {
            try? FileManager.default.removeItem(at: dir)
            downloadWorkDir = nil
        }
    }

    private nonisolated static func extractAppFromDMG(dmgFileURL: URL, workDir: URL) throws -> URL {
        let attachProc = Process()
        attachProc.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        attachProc.arguments = ["attach", dmgFileURL.path, "-nobrowse", "-readonly", "-plist"]
        let stdout = Pipe()
        let stderr = Pipe()
        attachProc.standardOutput = stdout
        attachProc.standardError = stderr
        try attachProc.run()
        attachProc.waitUntilExit()

        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        guard attachProc.terminationStatus == 0 else {
            let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "UpdateInstaller", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "挂载 DMG 失败：\(errText.trimmingCharacters(in: .whitespacesAndNewlines))"
            ])
        }

        guard let plist = try PropertyListSerialization.propertyList(from: outData, format: nil) as? [String: Any],
              let entities = plist["system-entities"] as? [[String: Any]],
              let mountPoint = entities.compactMap({ $0["mount-point"] as? String }).first else {
            throw NSError(domain: "UpdateInstaller", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "无法定位 DMG 挂载目录。"
            ])
        }

        defer {
            let detach = Process()
            detach.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
            detach.arguments = ["detach", mountPoint, "-force", "-quiet"]
            try? detach.run()
            detach.waitUntilExit()
        }

        let mountURL = URL(fileURLWithPath: mountPoint, isDirectory: true)
        let contents = try FileManager.default.contentsOfDirectory(at: mountURL, includingPropertiesForKeys: nil)
        guard let sourceApp = contents.first(where: { $0.lastPathComponent == "工作区管理器 Pro.app" })
            ?? contents.first(where: { $0.pathExtension.lowercased() == "app" }) else {
            throw NSError(domain: "UpdateInstaller", code: 3, userInfo: [
                NSLocalizedDescriptionKey: "安装包内未找到 .app 程序。"
            ])
        }

        let stagedAppURL = workDir.appendingPathComponent(sourceApp.lastPathComponent, isDirectory: true)
        if FileManager.default.fileExists(atPath: stagedAppURL.path) {
            try FileManager.default.removeItem(at: stagedAppURL)
        }

        let dittoProc = Process()
        dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        dittoProc.arguments = [sourceApp.path, stagedAppURL.path]
        let dittoErr = Pipe()
        dittoProc.standardError = dittoErr
        try dittoProc.run()
        dittoProc.waitUntilExit()

        guard dittoProc.terminationStatus == 0 else {
            let msg = String(data: dittoErr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw NSError(domain: "UpdateInstaller", code: 4, userInfo: [
                NSLocalizedDescriptionKey: "解压应用失败：\(msg.trimmingCharacters(in: .whitespacesAndNewlines))"
            ])
        }

        let execURL = stagedAppURL.appendingPathComponent("Contents/MacOS/工作区管理器 Pro")
        guard FileManager.default.isExecutableFile(atPath: execURL.path) else {
            throw NSError(domain: "UpdateInstaller", code: 5, userInfo: [
                NSLocalizedDescriptionKey: "新版本应用结构校验失败（缺少可执行文件）。"
            ])
        }

        return stagedAppURL
    }

    private nonisolated static func schedulePostExitInstallAndRelaunch(
        stagedAppURL: URL,
        targetAppURL: URL,
        workDir: URL
    ) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let parentDir = targetAppURL.deletingLastPathComponent()
        let needsAdmin = !FileManager.default.isWritableFile(atPath: parentDir.path)
            || (FileManager.default.fileExists(atPath: targetAppURL.path) && !FileManager.default.isWritableFile(atPath: targetAppURL.path))

        let q: (String) -> String = { s in
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }

        let installCmd = """
        rm -rf \(q(targetAppURL.path)) && ditto \(q(stagedAppURL.path)) \(q(targetAppURL.path))
        """

        let waitAndEnsureExit = """
        waited=0
        while kill -0 \(pid) 2>/dev/null; do
          sleep 0.2
          waited=$((waited + 1))
          if [ "$waited" -ge 25 ]; then
            kill -9 \(pid) 2>/dev/null || true
            break
          fi
        done
        """

        let scriptContent: String
        if needsAdmin {
            let escapedForAppleScript = installCmd
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            scriptContent = """
            #!/bin/sh
            \(waitAndEnsureExit)
            /usr/bin/osascript -e "do shell script \\"\(escapedForAppleScript)\\" with administrator privileges" && /usr/bin/open \(q(targetAppURL.path))
            rm -rf \(q(workDir.path))
            """
        } else {
            scriptContent = """
            #!/bin/sh
            \(waitAndEnsureExit)
            \(installCmd) && /usr/bin/open \(q(targetAppURL.path))
            rm -rf \(q(workDir.path))
            """
        }

        let scriptURL = workDir.appendingPathComponent("install_and_relaunch.sh")
        try scriptContent.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let runner = Process()
        runner.executableURL = URL(fileURLWithPath: "/bin/sh")
        runner.arguments = [scriptURL.path]
        runner.standardInput = FileHandle.nullDevice
        runner.standardOutput = FileHandle.nullDevice
        runner.standardError = FileHandle.nullDevice
        try runner.run()
    }
}

extension UpdateController: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : 0
        let progress = expected > 0 ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(expected))) : 0
        Task { @MainActor [weak self] in
            guard let self, let rel = self.downloadingRelease else { return }
            let total = expected > 0 ? expected : (rel.dmgSizeBytes ?? 0)
            self.state = .downloading(
                progress: progress,
                receivedBytes: totalBytesWritten,
                totalBytes: total,
                release: rel
            )
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let copyTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("wmp-dl-\(UUID().uuidString).dmg")
        do {
            try FileManager.default.copyItem(at: location, to: copyTemp)
        } catch {
            Task { @MainActor [weak self] in
                guard let self else { return }
                let rel = self.downloadingRelease
                self.downloadingRelease = nil
                self.downloadSession?.finishTasksAndInvalidate()
                self.downloadSession = nil
                self.downloadTask = nil
                self.cleanupTempDir()
                self.state = .error(message: "读取下载文件失败：\(error.localizedDescription)", release: rel)
            }
            return
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let rel = self.downloadingRelease
            self.downloadingRelease = nil
            self.downloadSession?.finishTasksAndInvalidate()
            self.downloadSession = nil
            self.downloadTask = nil
            guard let rel else {
                try? FileManager.default.removeItem(at: copyTemp)
                return
            }
            self.handleDownloadedDMG(tempFileURL: copyTemp, release: rel)
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let rel = self.downloadingRelease
            self.downloadingRelease = nil
            self.downloadSession?.finishTasksAndInvalidate()
            self.downloadSession = nil
            self.downloadTask = nil
            self.cleanupTempDir()
            self.state = .error(message: "下载失败：\(error.localizedDescription)", release: rel)
        }
    }
}

struct UpdateDialogView: View {
    @ObservedObject var state: AppState
    @ObservedObject var updater: UpdateController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let pal = state.palette
        VStack(spacing: 0) {
            // Header (matches macOS System Settings style in SettingsDialogView)
            HStack(spacing: 12) {
                let badge = headerBadgeMeta
                Image(systemName: badge.icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: badge.tint))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 2) {
                    Text(headerTitle)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text(headerSubtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 16)

            // Detail Content (grouped cards)
            VStack(alignment: .leading, spacing: 14) {
                contentArea(pal: pal)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            // Footer action bar (identical spacing & button height to SettingsDialogView)
            footerActions(pal: pal)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(Color(hex: pal.bgCard))
        }
        .frame(width: 560)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }

    private var headerBadgeMeta: (icon: String, tint: String) {
        switch updater.state {
        case .checking, .idle:
            return ("arrow.down.app.fill", "#3B82F6")
        case .upToDate:
            return ("checkmark.seal.fill", "#10B981")
        case .available:
            return ("sparkles", "#3B82F6")
        case .downloading:
            return ("arrow.down.circle.fill", "#0EA5E9")
        case .installing:
            return ("shippingbox.fill", "#8B5CF6")
        case .error:
            return ("exclamationmark.triangle.fill", "#EF4444")
        }
    }

    private var headerTitle: String {
        switch updater.state {
        case .checking:
            return "正在检查更新"
        case .upToDate:
            return "已是最新版本"
        case .available(let rel):
            return "发现新版本 \(rel.tagName)"
        case .downloading(_, _, _, let rel):
            return "正在下载 \(rel.tagName)"
        case .installing(_, let rel):
            return "正在安装 \(rel.tagName)"
        case .error:
            return "检查或更新失败"
        case .idle:
            return "软件更新"
        }
    }

    private var headerSubtitle: String {
        switch updater.state {
        case .available(let rel):
            return "工作区管理器 Pro · v\(updater.currentVersion) → \(rel.tagName)"
        default:
            return "工作区管理器 Pro · 当前版本 v\(updater.currentVersion)"
        }
    }

    @ViewBuilder
    private func updateCard<Content: View>(
        title: String? = nil,
        pal: ThemePalette,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color(hex: pal.textSec))
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: pal.bgCard))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.borderLight), lineWidth: 1))
            .cornerRadius(10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func cardDivider(pal: ThemePalette) -> some View {
        Rectangle()
            .fill(Color(hex: pal.divider))
            .frame(height: 1)
            .padding(.leading, 14)
    }

    @ViewBuilder
    private func infoRow<Trailing: View>(
        title: String,
        desc: String? = nil,
        pal: ThemePalette,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color(hex: pal.textStrong))
                if let desc, !desc.isEmpty {
                    Text(desc)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    @ViewBuilder
    private func installLocationRow(pal: ThemePalette) -> some View {
        infoRow(title: "安装位置", pal: pal) {
            Text(updater.targetInstallURL.path)
                .font(.system(size: 12))
                .foregroundStyle(Color(hex: pal.textSec))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(updater.targetInstallURL.path)
        }
    }

    @ViewBuilder
    private func contentArea(pal: ThemePalette) -> some View {
        switch updater.state {
        case .idle, .checking:
            updateCard(pal: pal) {
                infoRow(title: "检查状态", desc: "正在连接 GitHub Releases 获取最新发布信息", pal: pal) {
                    ProgressView().controlSize(.small)
                }
                cardDivider(pal: pal)
                infoRow(title: "当前版本", pal: pal) {
                    Text("v\(updater.currentVersion)")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textSec))
                }
            }

        case .upToDate(let checkedAt):
            updateCard(pal: pal) {
                infoRow(
                    title: "版本状态",
                    desc: "检查时间：\(Self.timeFormatter.string(from: checkedAt))",
                    pal: pal
                ) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 12))
                        Text("已是最新")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(Color(hex: pal.isDark ? "#34D399" : "#059669"))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(Color(hex: pal.isDark ? "#064E3B" : "#ECFDF5"))
                    .cornerRadius(6)
                }
                cardDivider(pal: pal)
                infoRow(title: "当前版本", pal: pal) {
                    Text("v\(updater.currentVersion)")
                        .font(.system(size: 12.5).monospacedDigit())
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                cardDivider(pal: pal)
                installLocationRow(pal: pal)
            }

        case .available(let rel):
            releaseDetailsView(rel: rel, pal: pal)

        case .downloading(let progress, let received, let total, let rel):
            updateCard(pal: pal) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(rel.dmgAssetName ?? rel.tagName)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color(hex: pal.textStrong))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        if total > 0 {
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Color(hex: pal.accentText))
                        }
                    }

                    if total > 0 {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                        HStack {
                            Text("正在下载安装包")
                            Spacer()
                            Text("\(formatFileSize(received)) / \(formatFileSize(total))")
                                .monospacedDigit()
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: pal.textSec))
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                        Text("已下载 \(formatFileSize(received))")
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Color(hex: pal.textSec))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                cardDivider(pal: pal)
                installLocationRow(pal: pal)
            }

        case .installing(let stage, _):
            updateCard(pal: pal) {
                infoRow(title: stage, desc: "安装完成后将自动重启应用", pal: pal) {
                    ProgressView().controlSize(.small)
                }
                cardDivider(pal: pal)
                installLocationRow(pal: pal)
            }

        case .error(let msg, let rel):
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: pal.danger))
                        .padding(.top, 1)
                    Text(msg)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color(hex: pal.danger))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: pal.dangerBg))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: pal.dangerBorder), lineWidth: 1))
                .cornerRadius(10)

                if let rel {
                    releaseDetailsView(rel: rel, pal: pal)
                }
            }
        }
    }

    @ViewBuilder
    private func releaseDetailsView(rel: AppReleaseInfo, pal: ThemePalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            updateCard(pal: pal) {
                infoRow(title: rel.title, desc: "发布自 GitHub Releases", pal: pal) {
                    HStack(spacing: 6) {
                        if let size = rel.dmgSizeBytes, size > 0 {
                            Text(formatFileSize(size))
                                .font(.system(size: 11.5).monospacedDigit())
                                .foregroundStyle(Color(hex: pal.textSec))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Color(hex: pal.bgWin))
                                .cornerRadius(5)
                        }
                        Text(rel.tagName)
                            .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(Color(hex: pal.accentText))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Color(hex: pal.accentTint))
                            .cornerRadius(5)
                    }
                }
                cardDivider(pal: pal)
                installLocationRow(pal: pal)
            }

            updateCard(title: "更新内容", pal: pal) {
                ScrollView(.vertical, showsIndicators: true) {
                    let notes = rel.releaseNotes.isEmpty ? "暂无更新说明，点击「在 GitHub 查看」了解详情。" : rel.releaseNotes
                    MarkdownTextView(
                        text: notes,
                        palette: pal,
                        fontSize: max(12.5, state.fontSize - 2)
                    )
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 220)
            }
        }
    }

    @ViewBuilder
    private func footerActions(pal: ThemePalette) -> some View {
        HStack(spacing: 10) {
            switch updater.state {
            case .available(let rel):
                Button("跳过此版本") {
                    updater.skipVersion(rel.version)
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

                Button("在 GitHub 查看") {
                    NSWorkspace.shared.open(rel.htmlURL)
                    dismiss()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

                Spacer()

                Button("稍后提醒") {
                    dismiss()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

                Button("下载并安装") {
                    updater.startDownloadAndInstall()
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))

            case .downloading:
                Text("工作区管理器 Pro · v\(updater.currentVersion)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: pal.textMuted))
                Spacer()
                Button("取消下载") {
                    updater.cancelDownload()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

            case .installing:
                Text("工作区管理器 Pro · v\(updater.currentVersion)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: pal.textMuted))
                Spacer()
                Text("安装完成后将自动重启")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: pal.textSec))

            case .upToDate:
                Button("前往 Releases") {
                    NSWorkspace.shared.open(GitHubReleaseParser.releasesPageURL)
                    dismiss()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Spacer()
                Button("重新检查") {
                    updater.checkForUpdatesManually(openSheet: true)
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Button("关闭") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))

            case .error(_, let rel):
                Button("前往 GitHub 下载") {
                    NSWorkspace.shared.open(rel?.htmlURL ?? GitHubReleaseParser.releasesPageURL)
                    dismiss()
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
                Button("重试") {
                    if rel != nil {
                        updater.startDownloadAndInstall()
                    } else {
                        updater.checkForUpdatesManually(openSheet: true)
                    }
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))

            case .idle, .checking:
                Text("工作区管理器 Pro · v\(updater.currentVersion)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(hex: pal.textMuted))
                Spacer()
                Button("关闭") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))
            }
        }
    }

    private static let timeFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()
}
