import AppKit
import SwiftUI
import WorkspaceManagerCore

private final class FeedbackFormState: ObservableObject {
    @Published var kind: FeedbackKind = .bug
    @Published var title: String = ""
    @Published var description: String = ""
    @Published var includeDiagnostics: Bool = true
    @Published var copiedDiagnostics: Bool = false
}

struct FeedbackDialogView: View {
    @ObservedObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = FeedbackFormState()

    private var env: FeedbackEnvironment {
        let aiChannel: String
        switch state.ai.config.provider {
        case .gemini:
            aiChannel = state.ai.config.geminiConnectionMode == .acp ? "Gemini ACP" : "Gemini API"
        case .grok:
            aiChannel = "Grok"
        }
        return FeedbackEnvironment(
            appVersion: APP_VERSION,
            osVersion: FeedbackHelper.currentOSVersionString(),
            architecture: FeedbackHelper.currentArchitecture(),
            aiChannel: aiChannel,
            themeMode: state.repo.config.themeMode,
            logLevel: state.repo.config.logLevel
        )
    }

    var body: some View {
        let pal = state.palette
        let currentEnv = env

        VStack(spacing: 0) {
            // Header (unified with SettingsDialogView / HelpDialogView)
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.bubble.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .frame(width: 36, height: 36)
                    .background(Color(hex: "#0EA5E9"))
                    .cornerRadius(9)

                VStack(alignment: .leading, spacing: 2) {
                    Text("反馈问题与建议")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Text("预填内容后在 GitHub 提交，或通过邮件反馈")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: pal.textSec))
                }
                Spacer()
                Text("v\(APP_VERSION)")
                    .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(hex: pal.accentText))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color(hex: pal.accentTint))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            VStack(alignment: .leading, spacing: 14) {
                // Type picker
                HStack(spacing: 12) {
                    Text("反馈类型")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Color(hex: pal.textStrong))
                    Spacer()
                    Picker("反馈类型", selection: $form.kind) {
                        ForEach(FeedbackKind.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }

                // Title
                VStack(alignment: .leading, spacing: 5) {
                    Text("标题")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .padding(.leading, 2)

                    TextField("简述遇到的问题或建议", text: $form.title)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(hex: pal.textStrong))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(Color(hex: pal.bgCard))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(Color(hex: pal.borderLight), lineWidth: 1)
                        )
                        .cornerRadius(8)
                }

                // Description
                VStack(alignment: .leading, spacing: 5) {
                    Text("详细描述")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: pal.textSec))
                        .padding(.leading, 2)

                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $form.description)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(hex: pal.textStrong))
                            .scrollContentBackground(.hidden)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 6)

                        if form.description.isEmpty {
                            Text(form.kind.descriptionPlaceholder)
                                .font(.system(size: 13))
                                .foregroundStyle(Color(hex: pal.textMuted))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 128)
                    .background(Color(hex: pal.bgCard))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color(hex: pal.borderLight), lineWidth: 1)
                    )
                    .cornerRadius(8)
                }

                // Diagnostics card
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("附带脱敏环境信息")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Color(hex: pal.textStrong))
                            Text("不含 API Key、代理地址、本地路径或会话内容")
                                .font(.system(size: 11.5))
                                .foregroundStyle(Color(hex: pal.textMuted))
                        }
                        Spacer()
                        Toggle("", isOn: $form.includeDiagnostics)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    if form.includeDiagnostics {
                        Text(FeedbackHelper.compactSummary(env: currentEnv))
                            .font(.system(size: 11.5).monospacedDigit())
                            .foregroundStyle(Color(hex: pal.textSec))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(hex: pal.isDark ? pal.bgSeg : "#F3F4F6"))
                            .cornerRadius(6)
                    }
                }
                .padding(12)
                .background(Color(hex: pal.bgCard))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(hex: pal.borderLight), lineWidth: 1)
                )
                .cornerRadius(10)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 18)

            Rectangle()
                .fill(Color(hex: pal.divider))
                .frame(height: 1)

            // Footer
            HStack(spacing: 8) {
                Button(form.copiedDiagnostics ? "已复制诊断信息" : "复制诊断信息") {
                    let diag = FeedbackHelper.buildDiagnostics(env: currentEnv)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(diag, forType: .string)
                    form.copiedDiagnostics = true
                    state.statusMessage = "已复制脱敏环境信息"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                        form.copiedDiagnostics = false
                    }
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 28))

                Button("发送邮件") {
                    let url = FeedbackHelper.buildMailtoURL(
                        kind: form.kind,
                        title: form.title,
                        description: form.description,
                        includeDiagnostics: form.includeDiagnostics,
                        env: currentEnv
                    )
                    NSWorkspace.shared.open(url)
                    state.statusMessage = "已呼出邮件客户端（\(FeedbackHelper.fallbackEmail)）"
                }
                .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12, height: 28))
                .help("无需 GitHub 账号，发送至 \(FeedbackHelper.fallbackEmail)")

                Spacer()

                Button("取消") { dismiss() }
                    .buttonStyle(CardButtonStyle(palette: pal, fontSize: 12.5, height: 28))

                Button("打开 GitHub 提交") {
                    let url = FeedbackHelper.buildGitHubIssueURL(
                        kind: form.kind,
                        title: form.title,
                        description: form.description,
                        includeDiagnostics: form.includeDiagnostics,
                        env: currentEnv
                    )
                    NSWorkspace.shared.open(url)
                    state.statusMessage = "已在浏览器打开 GitHub Issue 页面"
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(palette: pal, fontSize: 12.5, height: 28))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .background(Color(hex: pal.bgCard))
        }
        .frame(width: 560)
        .background(Color(hex: pal.isDark ? pal.bgCard : "#FAFAFB"))
        .preferredColorScheme(pal.isDark ? .dark : .light)
    }
}
