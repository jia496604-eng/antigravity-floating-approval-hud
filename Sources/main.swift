import AppKit
import CoreGraphics
import Foundation
import SwiftUI

// MARK: - Configuration

struct HUDConfig: Codable {
    var enabled: Bool = true
    var triggerMode: String = "smart" // "smart" | "all_commands" | "all_write_and_cmd"
    var playSound: Bool = true
    var soundName: String = "Glass"
    var timeoutSeconds: Int = 240
    var notifyOnStop: Bool = true
    var stopToastSeconds: Double = 6.0
    var enableDebugLog: Bool = true
    var antigravityBundleIds: [String] = [
        "com.google.antigravity",
        "com.google.antigravity.helper"
    ]
    var safeCommandPrefixes: [String] = [
        "ls", "pwd", "cat", "head", "tail", "echo", "which", "where",
        "wc", "stat", "file", "date", "uname", "whoami", "id",
        "git status", "git diff", "git log", "git branch", "git show", "git rev-parse",
        "rg ", "grep ", "find ", "fd ", "tree "
    ]
    var riskyCommandKeywords: [String] = [
        "rm ", "rm\t", "sudo ", "chmod ", "chown ", "mv ", "kill ", "pkill ",
        "git push", "git reset", "git checkout", "git clean", "git rebase",
        "npm install", "npm publish", "npm run", "pnpm ", "yarn ", "npx ",
        "pip install", "pip3 install", "brew ", "curl ", "wget ", "ssh ", "scp ",
        "docker ", "kubectl ", "terraform ", "osascript ", "open ", "defaults write",
        "launchctl ", "security ", "python", "node ", "bash ", "sh ", "zsh "
    ]
    var readOnlyTools: [String] = [
        "read_file", "view_file", "list_dir", "find_by_name", "grep_search",
        "search_web", "update_focus", "update_steps", "list_resources", "read_resource",
        "list_plugin_accounts", "search_marketplace",
        "mcp_agy-fast_fast_batch_search",
        "mcp_agy-fast_fast_quick_outline",
        "mcp_agy-fast_fast_read_slices"
    ]

    static func load(from url: URL) -> HUDConfig {
        guard let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(HUDConfig.self, from: data) else {
            return HUDConfig()
        }
        return decoded
    }
}

// MARK: - Logging

func appendLog(_ message: String, config: HUDConfig, baseDir: URL) {
    guard config.enableDebugLog else { return }
    let logURL = baseDir.appendingPathComponent("hud.log")
    let ts = ISO8601DateFormatter().string(from: Date())
    let line = "[\(ts)] \(message)\n"
    if let data = line.data(using: .utf8) {
        if FileManager.default.fileExists(atPath: logURL.path) {
            if let fh = try? FileHandle(forWritingTo: logURL) {
                _ = try? fh.seekToEnd()
                try? fh.write(contentsOf: data)
                try? fh.close()
            }
            if let attrs = try? FileManager.default.attributesOfItem(atPath: logURL.path),
               let size = attrs[.size] as? UInt64, size > 65536,
               let content = try? String(contentsOf: logURL, encoding: .utf8) {
                let tail = content.split(separator: "\n").suffix(120).joined(separator: "\n") + "\n"
                try? tail.write(to: logURL, atomically: true, encoding: .utf8)
            }
        } else {
            try? data.write(to: logURL)
        }
    }
}

// MARK: - Helpers

func isAntigravityFrontmost(config: HUDConfig) -> Bool {
    guard let front = NSWorkspace.shared.frontmostApplication else { return false }
    let isAG: Bool
    if let bid = front.bundleIdentifier, config.antigravityBundleIds.contains(bid) {
        isAG = true
    } else if let name = front.localizedName?.lowercased(), name.contains("antigravity") {
        isAG = true
    } else {
        isAG = false
    }
    guard isAG else { return false }
    if front.isHidden { return false }

    // Also verify Antigravity actually has a visible window on the CURRENT Desktop Space
    // (handles 4-finger swipe to empty Desktop, Cmd+M minimize, or Show Desktop)
    let pid = front.processIdentifier
    if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] {
        let hasVisibleWindow = list.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0 else { return false }
            if let bounds = info[kCGWindowBounds as String] as? [String: Any],
               let w = bounds["Width"] as? Double,
               let h = bounds["Height"] as? Double {
                return w >= 120 && h >= 120
            }
            return true
        }
        return hasVisibleWindow
    }
    return true
}

func activateAntigravity(config: HUDConfig) {
    for app in NSWorkspace.shared.runningApplications {
        if let bid = app.bundleIdentifier, config.antigravityBundleIds.contains(bid) {
            app.activate()
            return
        }
    }
    let appURL = URL(fileURLWithPath: "/Applications/Antigravity.app")
    if FileManager.default.fileExists(atPath: appURL.path) {
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
    }
}

func loadAntigravityIcon() -> NSImage {
    let appPath = "/Applications/Antigravity.app"
    if FileManager.default.fileExists(atPath: appPath) {
        return NSWorkspace.shared.icon(forFile: appPath)
    }
    return NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Antigravity") ?? NSImage()
}

func playNotificationSound(config: HUDConfig) {
    guard config.playSound else { return }
    if let sound = NSSound(named: NSSound.Name(config.soundName)) {
        sound.play()
    } else if let fallback = NSSound(named: NSSound.Name("Pop")) {
        fallback.play()
    }
}

func emitJSON(_ dict: [String: Any]) {
    if let data = try? JSONSerialization.data(withJSONObject: dict, options: []),
       let text = String(data: data, encoding: .utf8) {
        FileHandle.standardOutput.write(Data((text + "\n").utf8))
    } else {
        FileHandle.standardOutput.write(Data("{\"decision\":\"allow\"}\n".utf8))
    }
}

// MARK: - Trigger Classification

enum PopupKind: Equatable {
    case approval(highRisk: Bool)
    case question
    case infoToast
}

struct PopupRequest {
    let kind: PopupKind
    let badgeText: String
    let title: String
    let subtitle: String
    let detail: String
    let timeoutSeconds: Int
}

func isPathOutsideWorkspaces(_ rawPath: String, workspaces: [String], cwd: String?) -> Bool {
    let expanded = (rawPath as NSString).expandingTildeInPath
    let standardized = URL(fileURLWithPath: expanded).standardized.path
    if standardized.contains("/.gemini/antigravity/brain/") ||
       standardized.contains("/.gemini/antigravity/scratch/") ||
       standardized.hasPrefix("/tmp/") || standardized.hasPrefix("/private/tmp/") {
        return false
    }
    var roots = workspaces.map { URL(fileURLWithPath: $0).standardized.path }
    if let c = cwd, !c.isEmpty {
        roots.append(URL(fileURLWithPath: c).standardized.path)
    }
    if roots.isEmpty {
        return true
    }
    for root in roots {
        if standardized == root || standardized.hasPrefix(root + "/") {
            return false
        }
    }
    return true
}

func extractWorkspaceLabel(workspaces: [String], cwd: String?) -> String {
    if let first = workspaces.first, !first.isEmpty {
        return URL(fileURLWithPath: first).lastPathComponent
    }
    if let c = cwd, !c.isEmpty {
        let name = URL(fileURLWithPath: c).lastPathComponent
        return name == "scratch" ? "Antigravity" : name
    }
    return "Antigravity"
}

func stringArg(_ args: [String: Any], keys: [String]) -> String? {
    for k in keys {
        if let v = args[k] as? String, !v.isEmpty {
            return v
        }
    }
    return nil
}

func boolArg(_ args: [String: Any], keys: [String]) -> Bool {
    for k in keys {
        if let v = args[k] as? Bool {
            return v
        }
    }
    return false
}

func classifyToolCall(payload: [String: Any], config: HUDConfig) -> PopupRequest? {
    guard let toolCall = payload["toolCall"] as? [String: Any],
          let toolName = toolCall["name"] as? String else {
        return nil
    }
    let lowerName = toolName.lowercased()
    let args = toolCall["args"] as? [String: Any] ?? [:]
    let workspaces = payload["workspacePaths"] as? [String] ?? []
    let cwd = payload["cwd"] as? String
    let wsLabel = extractWorkspaceLabel(workspaces: workspaces, cwd: cwd)

    if config.readOnlyTools.contains(toolName) || config.readOnlyTools.contains(lowerName) {
        return nil
    }

    if lowerName == "ask_question" {
        var qSummary = "Antigravity 有一个问题需要你选择或确认。"
        if let questions = args["questions"] as? [[String: Any]],
           let firstQ = questions.first?["question"] as? String {
            qSummary = firstQ
        }
        return PopupRequest(
            kind: .question,
            badgeText: "等待回复",
            title: "Antigravity 需要你做决定",
            subtitle: wsLabel,
            detail: qSummary,
            timeoutSeconds: config.timeoutSeconds
        )
    }

    if lowerName == "ask_custom_permission" {
        let grant = stringArg(args, keys: ["Grant", "grant"]) ?? "自定义权限申请"
        return PopupRequest(
            kind: .approval(highRisk: true),
            badgeText: "特殊权限",
            title: "请求额外权限",
            subtitle: wsLabel,
            detail: grant,
            timeoutSeconds: config.timeoutSeconds
        )
    }

    if lowerName == "run_command" || lowerName == "run_terminal_command" || lowerName == "shell" || lowerName == "bash" {
        let cmd = stringArg(args, keys: ["CommandLine", "commandLine", "command_line", "command", "cmd"]) ?? "(未知命令)"
        let summary = stringArg(args, keys: ["toolSummary", "tool_summary", "description"])
        let bypass = boolArg(args, keys: ["BypassSandbox", "bypassSandbox", "bypass_sandbox"])
        let trimmed = cmd.trimmingCharacters(in: .whitespacesAndNewlines)

        if bypass {
            return PopupRequest(
                kind: .approval(highRisk: true),
                badgeText: "沙盒外执行",
                title: summary ?? "执行需要额外权限的命令",
                subtitle: wsLabel,
                detail: trimmed,
                timeoutSeconds: config.timeoutSeconds
            )
        }

        if config.triggerMode == "all_commands" || config.triggerMode == "all_write_and_cmd" {
            return PopupRequest(
                kind: .approval(highRisk: false),
                badgeText: "终端命令",
                title: summary ?? "执行终端命令",
                subtitle: wsLabel,
                detail: trimmed,
                timeoutSeconds: config.timeoutSeconds
            )
        }

        let lowerCmd = trimmed.lowercased()
        let hasShellOperators = lowerCmd.contains("&&") || lowerCmd.contains(";") || lowerCmd.contains("|") || lowerCmd.contains(">")
        if !hasShellOperators {
            for prefix in config.safeCommandPrefixes {
                if lowerCmd == prefix.trimmingCharacters(in: .whitespaces) || lowerCmd.hasPrefix(prefix) {
                    return nil
                }
            }
        }
        for kw in config.riskyCommandKeywords {
            if lowerCmd.contains(kw) {
                return PopupRequest(
                    kind: .approval(highRisk: lowerCmd.contains("rm ") || lowerCmd.contains("sudo ") || lowerCmd.contains("git push")),
                    badgeText: "终端命令",
                    title: summary ?? "执行终端命令",
                    subtitle: wsLabel,
                    detail: trimmed,
                    timeoutSeconds: config.timeoutSeconds
                )
            }
        }
        return nil
    }

    if lowerName == "write_file" || lowerName == "edit_file" || lowerName == "delete_file" || lowerName == "replace_file_content" {
        let path = stringArg(args, keys: ["Path", "path", "TargetFile", "targetFile"]) ?? ""
        let outside = !path.isEmpty && isPathOutsideWorkspaces(path, workspaces: workspaces, cwd: cwd)
        if outside || config.triggerMode == "all_write_and_cmd" {
            let actionName = lowerName.contains("delete") ? "删除文件" : (lowerName.contains("write") ? "写入文件" : "编辑文件")
            return PopupRequest(
                kind: .approval(highRisk: outside),
                badgeText: outside ? "工作区外修改" : actionName,
                title: outside ? "修改工作区外的文件" : actionName,
                subtitle: wsLabel,
                detail: path.isEmpty ? toolName : path,
                timeoutSeconds: config.timeoutSeconds
            )
        }
        return nil
    }

    if lowerName == "call_mcp_tool" || lowerName.hasPrefix("mcp_") {
        var detail = toolName
        if lowerName == "call_mcp_tool" {
            let server = stringArg(args, keys: ["ServerName", "serverName"]) ?? ""
            let tName = stringArg(args, keys: ["ToolName", "toolName"]) ?? ""
            detail = "\(server) / \(tName)"
            if let mcpArgs = args["Arguments"],
               let data = try? JSONSerialization.data(withJSONObject: mcpArgs, options: []),
               let str = String(data: data, encoding: .utf8) {
                detail += "\n" + String(str.prefix(240))
            }
        } else if let data = try? JSONSerialization.data(withJSONObject: args, options: []),
                  let str = String(data: data, encoding: .utf8) {
            detail = "\(toolName)\n" + String(str.prefix(240))
        }
        let summary = stringArg(args, keys: ["toolSummary", "tool_summary"]) ?? "调用外部工具"
        return PopupRequest(
            kind: .approval(highRisk: false),
            badgeText: "工具调用",
            title: summary,
            subtitle: wsLabel,
            detail: detail,
            timeoutSeconds: config.timeoutSeconds
        )
    }

    return nil
}

// MARK: - SwiftUI Liquid Glass View

enum UserDecision {
    case approve
    case deny
    case openApp
    case dismiss
}

@MainActor
final class HUDViewModel: ObservableObject {
    let request: PopupRequest
    let appIcon: NSImage
    @Published var remainingSeconds: Int
    @Published var isVisible: Bool = false

    let onAction: (UserDecision) -> Void

    init(request: PopupRequest, appIcon: NSImage, onAction: @escaping (UserDecision) -> Void) {
        self.request = request
        self.appIcon = appIcon
        self.remainingSeconds = request.timeoutSeconds
        self.onAction = onAction
    }

    var accentColor: Color {
        switch request.kind {
        case .approval(let highRisk):
            return highRisk ? Color(nsColor: .systemRed) : Color(nsColor: .systemOrange)
        case .question:
            return Color(nsColor: .systemBlue)
        case .infoToast:
            return Color(nsColor: .systemGreen)
        }
    }

    var statusSymbol: String {
        switch request.kind {
        case .approval(let highRisk):
            return highRisk ? "exclamationmark" : "lock.shield.fill"
        case .question:
            return "questionmark"
        case .infoToast:
            return "checkmark"
        }
    }

    var formattedCountdown: String {
        let m = max(0, remainingSeconds) / 60
        let s = max(0, remainingSeconds) % 60
        return String(format: "%02d:%02d", m, s)
    }
}

struct LiquidGlassCardModifier: ViewModifier {
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(0.08), radius: 6, x: 0, y: 2)
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.36), .white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
                )
                .shadow(color: .black.opacity(0.14), radius: 10, x: 0, y: 4)
        }
    }
}

struct GlassActionButton: View {
    let title: String?
    let systemImage: String?
    let prominent: Bool
    let tint: Color?
    let foreground: Color?
    let action: () -> Void

    init(
        _ title: String? = nil,
        systemImage: String? = nil,
        prominent: Bool = false,
        tint: Color? = nil,
        foreground: Color? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.prominent = prominent
        self.tint = tint
        self.foreground = foreground
        self.action = action
    }

    var body: some View {
        let label = HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: .semibold))
            }
            if let title {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
            }
        }
        .padding(.horizontal, title == nil ? 8 : 13)
        .padding(.vertical, 6.5)
        .contentShape(Capsule())

        Group {
            if #available(macOS 26.0, *) {
                if prominent {
                    Button(action: action) { label }
                        .buttonStyle(.glassProminent)
                        .tint(tint ?? .accentColor)
                } else {
                    Button(action: action) {
                        label.foregroundStyle(foreground ?? .primary)
                    }
                    .buttonStyle(.glass)
                    .tint(tint)
                }
            } else {
                Button(action: action) {
                    label
                        .foregroundStyle(prominent ? .white : (foreground ?? .primary))
                        .background(
                            Capsule().fill(
                                prominent
                                    ? (tint ?? .accentColor)
                                    : Color.primary.opacity(0.10)
                            )
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .onHover { isHover in
            if isHover {
                NSCursor.pointingHand.push()
            } else {
                NSCursor.pop()
            }
        }
    }
}

struct AppIconBadge: View {
    let icon: NSImage
    let size: CGFloat
    let dotColor: Color
    let symbol: String

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.14), radius: 3, x: 0, y: 1)

            ZStack {
                Circle()
                    .fill(dotColor)
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.black.opacity(0.22), lineWidth: 0.75)
                    )
                Image(systemName: symbol)
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white)
            }
            .offset(x: 2, y: 2)
        }
        .frame(width: size + 2, height: size + 2)
    }
}

struct HUDRootView: View {
    @ObservedObject var vm: HUDViewModel

    var body: some View {
        Group {
            switch vm.request.kind {
            case .infoToast:
                toastCard
            case .approval:
                approvalCard
            case .question:
                questionCard
            }
        }
        // Generous symmetric transparent margin (32pt on all sides) so contact shadow never clips
        .padding(32)
        .opacity(vm.isVisible ? 1 : 0)
        .scaleEffect(vm.isVisible ? 1 : 0.96, anchor: .top)
        .offset(y: vm.isVisible ? 0 : -14)
        .animation(.spring(response: 0.32, dampingFraction: 0.84), value: vm.isVisible)
    }

    private var toastCard: some View {
        HStack(spacing: 12) {
            AppIconBadge(
                icon: vm.appIcon,
                size: 32,
                dotColor: vm.accentColor,
                symbol: vm.statusSymbol
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(vm.request.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Text(vm.request.subtitle)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 7) {
                GlassActionButton(
                    systemImage: "xmark",
                    prominent: false,
                    foreground: .secondary
                ) {
                    vm.onAction(.dismiss)
                }

                GlassActionButton(
                    "打开",
                    systemImage: "arrow.up.forward",
                    prominent: true,
                    tint: .accentColor
                ) {
                    vm.onAction(.openApp)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: 372)
        .modifier(LiquidGlassCardModifier(cornerRadius: 24))
    }

    private var approvalCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            HStack(alignment: .center, spacing: 11) {
                AppIconBadge(
                    icon: vm.appIcon,
                    size: 34,
                    dotColor: vm.accentColor,
                    symbol: vm.statusSymbol
                )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(vm.request.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        Text(vm.request.badgeText)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(vm.accentColor)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 1.5)
                            .background(vm.accentColor.opacity(0.15), in: Capsule())

                        Text(vm.request.subtitle)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(vm.formattedCountdown)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            // Monospace detail well
            ScrollView(.vertical, showsIndicators: true) {
                Text(vm.request.detail)
                    .font(.system(size: 12, weight: .regular, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 9)
            }
            .frame(minHeight: 42, maxHeight: 86)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(0.065))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.6)
            )

            // Action row
            HStack(spacing: 8) {
                GlassActionButton(
                    "查看应用",
                    systemImage: "arrow.up.forward.app",
                    prominent: false,
                    foreground: .secondary
                ) {
                    vm.onAction(.openApp)
                }

                Spacer()

                GlassActionButton(
                    "拒绝",
                    systemImage: "xmark",
                    prominent: false,
                    tint: .red.opacity(0.18),
                    foreground: Color(nsColor: .systemRed)
                ) {
                    vm.onAction(.deny)
                }

                GlassActionButton(
                    "通过",
                    systemImage: "checkmark",
                    prominent: true,
                    tint: Color(nsColor: .systemGreen)
                ) {
                    vm.onAction(.approve)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(width: 446)
        .modifier(LiquidGlassCardModifier(cornerRadius: 24))
    }

    private var questionCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 11) {
                AppIconBadge(
                    icon: vm.appIcon,
                    size: 34,
                    dotColor: vm.accentColor,
                    symbol: vm.statusSymbol
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.request.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(vm.request.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(vm.formattedCountdown)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }

            Text(vm.request.detail)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.primary.opacity(0.065))
                )

            HStack(spacing: 8) {
                GlassActionButton("稍后", prominent: false, foreground: .secondary) {
                    vm.onAction(.dismiss)
                }
                Spacer()
                GlassActionButton(
                    "去 Antigravity 回答",
                    systemImage: "arrow.up.forward",
                    prominent: true,
                    tint: Color(nsColor: .systemBlue)
                ) {
                    vm.onAction(.openApp)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 15)
        .frame(width: 424)
        .modifier(LiquidGlassCardModifier(cornerRadius: 24))
    }
}

// MARK: - Borderless Non-Activating NSPanel Host

final class ClickableHUDPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class FloatingHUDController: NSObject, NSApplicationDelegate {
    private let request: PopupRequest
    private let config: HUDConfig
    private let watchFrontmost: Bool
    private var panel: ClickableHUDPanel!
    private var viewModel: HUDViewModel!
    private var timer: Timer?
    private var frontmostTimer: Timer?
    private var isClosing = false
    private(set) var decision: UserDecision = .dismiss

    init(request: PopupRequest, config: HUDConfig, watchFrontmost: Bool) {
        self.request = request
        self.config = config
        self.watchFrontmost = watchFrontmost
        super.init()
    }

    func runModal() -> UserDecision {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.delegate = self
        app.run()
        return decision
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildPanel()
        playNotificationSound(config: config)
        panel.orderFrontRegardless()
        DispatchQueue.main.async {
            self.viewModel.isVisible = true
        }
        startTimers()
    }

    private func activeScreen() -> NSScreen {
        let mouseLoc = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            if NSMouseInRect(mouseLoc, screen.frame, false) {
                return screen
            }
        }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    private func buildPanel() {
        viewModel = HUDViewModel(
            request: request,
            appIcon: loadAntigravityIcon(),
            onAction: { [weak self] action in
                self?.handleUserAction(action)
            }
        )

        let rootView = HUDRootView(vm: viewModel)
        let hostingView = FirstClickHostingView(rootView: rootView)
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        let fittingSize = hostingView.fittingSize
        let screen = activeScreen()
        let visible = screen.visibleFrame
        let x = visible.midX - fittingSize.width / 2.0
        // Root view has 32pt top padding; shift panel up by 22pt so visual glass card sits 10pt below menu bar
        let y = visible.maxY - fittingSize.height + 22.0

        let frame = NSRect(x: x, y: y, width: fittingSize.width, height: fittingSize.height)
        panel = ClickableHUDPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.backgroundColor = .clear
        panel.isOpaque = false
        // Critical: disable WindowServer rectangular shadow to eliminate grey square corners
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = hostingView
    }

    private func handleUserAction(_ action: UserDecision) {
        if action == .openApp {
            activateAntigravity(config: config)
        }
        closeAndFinish(with: action)
    }

    private func closeAndFinish(with result: UserDecision) {
        guard !isClosing else { return }
        isClosing = true
        timer?.invalidate()
        frontmostTimer?.invalidate()
        decision = result
        viewModel.isVisible = false

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            self.panel.orderOut(nil)
            NSApplication.shared.stop(nil)
            let ev = NSEvent.otherEvent(
                with: .applicationDefined,
                location: .zero,
                modifierFlags: [],
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 0,
                data1: 0,
                data2: 0
            )
            if let ev { NSApplication.shared.postEvent(ev, atStart: true) }
        }
    }

    private func startTimers() {
        if case .infoToast = request.kind {
            timer = Timer.scheduledTimer(withTimeInterval: config.stopToastSeconds, repeats: false) { [weak self] _ in
                Task { @MainActor in self?.closeAndFinish(with: .dismiss) }
            }
        } else {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.viewModel.remainingSeconds -= 1
                    if self.viewModel.remainingSeconds <= 0 {
                        self.closeAndFinish(with: .dismiss)
                    }
                }
            }
        }

        if watchFrontmost {
            frontmostTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if isAntigravityFrontmost(config: self.config) {
                        self.closeAndFinish(with: .dismiss)
                    }
                }
            }
        }
    }
}

// MARK: - CLI Entry Point

struct ApprovalHUDMain {
    @MainActor
    static func run() {
        let args = CommandLine.arguments
        let exeURL = URL(fileURLWithPath: args[0]).resolvingSymlinksInPath()
        let baseDir = exeURL.deletingLastPathComponent().deletingLastPathComponent()
        let configURL = baseDir.appendingPathComponent("hud-config.json")
        let config = HUDConfig.load(from: configURL)

        if args.contains("--demo") {
            let demoReq = PopupRequest(
                kind: .approval(highRisk: false),
                badgeText: "沙盒外执行",
                title: "执行终端命令",
                subtitle: "预览模式 · 不会修改任何文件",
                detail: "npm install && npm run build\n# 点击「通过」「拒绝」或「查看应用」测试液态玻璃弹窗",
                timeoutSeconds: 30
            )
            let controller = FloatingHUDController(request: demoReq, config: config, watchFrontmost: false)
            let result = controller.runModal()
            print("Demo result: \(result)")
            return
        }

        if args.contains("--demo-toast") {
            let demoToast = PopupRequest(
                kind: .infoToast,
                badgeText: "任务提醒",
                title: "Antigravity 任务已完成",
                subtitle: "Antigravity · 演示预览",
                detail: "",
                timeoutSeconds: 8
            )
            let controller = FloatingHUDController(request: demoToast, config: config, watchFrontmost: false)
            _ = controller.runModal()
            return
        }

        if let idx = args.firstIndex(of: "--toast") {
            let title = idx + 1 < args.count ? args[idx + 1] : "Antigravity 任务已完成"
            let subtitle = idx + 2 < args.count ? args[idx + 2] : "Antigravity"
            let req = PopupRequest(
                kind: .infoToast,
                badgeText: "任务提醒",
                title: title,
                subtitle: subtitle,
                detail: "",
                timeoutSeconds: Int(config.stopToastSeconds)
            )
            let controller = FloatingHUDController(request: req, config: config, watchFrontmost: true)
            _ = controller.runModal()
            return
        }

        guard let hookIdx = args.firstIndex(of: "--hook"), hookIdx + 1 < args.count else {
            fputs("Usage: approval-hud [--hook pre-tool-use | stop] [--demo | --demo-toast]\n", stderr)
            exit(1)
        }
        let hookType = args[hookIdx + 1]

        let stdinData = FileHandle.standardInput.readDataToEndOfFile()
        let payload = (try? JSONSerialization.jsonObject(with: stdinData) as? [String: Any]) ?? [:]

        if hookType == "stop" {
            if config.enabled && config.notifyOnStop && !isAntigravityFrontmost(config: config) {
                let reason = payload["terminationReason"] as? String ?? "NO_TOOL_CALL"
                if reason != "USER_CANCELED" {
                    let workspaces = payload["workspacePaths"] as? [String] ?? []
                    let cwd = payload["cwd"] as? String
                    let wsLabel = extractWorkspaceLabel(workspaces: workspaces, cwd: cwd)
                    let title = reason == "ERROR" ? "Antigravity 执行遇到错误" : "Antigravity 任务已完成"
                    let subtitle = reason == "ERROR" ? "\(wsLabel) · 请切回查看错误" : "\(wsLabel) · 点击查看结果"

                    let proc = Process()
                    proc.executableURL = exeURL
                    proc.arguments = ["--toast", title, subtitle]
                    proc.standardInput = FileHandle.nullDevice
                    proc.standardOutput = FileHandle.nullDevice
                    proc.standardError = FileHandle.nullDevice
                    try? proc.run()
                    appendLog("Stop toast spawned (reason=\(reason))", config: config, baseDir: baseDir)
                }
            }
            emitJSON(["decision": "stop"])
            return
        }

        if hookType == "pre-tool-use" {
            guard config.enabled else {
                emitJSON(["decision": "allow"])
                return
            }

            if isAntigravityFrontmost(config: config) {
                emitJSON(["decision": "allow"])
                return
            }

            guard let req = classifyToolCall(payload: payload, config: config) else {
                emitJSON(["decision": "allow"])
                return
            }

            let toolName = (payload["toolCall"] as? [String: Any])?["name"] as? String ?? "unknown"
            appendLog("Showing HUD for tool=\(toolName) badge=\(req.badgeText)", config: config, baseDir: baseDir)

            let controller = FloatingHUDController(request: req, config: config, watchFrontmost: true)
            let result = controller.runModal()
            appendLog("HUD result for tool=\(toolName): \(result)", config: config, baseDir: baseDir)

            switch req.kind {
            case .approval:
                switch result {
                case .approve:
                    emitJSON([
                        "decision": "auto_approve",
                        "reason": "用户通过桌面顶部悬浮窗批准了此操作"
                    ])
                case .deny:
                    emitJSON([
                        "decision": "deny",
                        "reason": "用户在桌面顶部悬浮窗中拒绝了此操作"
                    ])
                case .openApp, .dismiss:
                    emitJSON(["decision": "allow"])
                }
            case .question, .infoToast:
                emitJSON(["decision": "allow"])
            }
            return
        }

        emitJSON(["decision": "allow"])
    }
}

MainActor.assumeIsolated {
    ApprovalHUDMain.run()
}
