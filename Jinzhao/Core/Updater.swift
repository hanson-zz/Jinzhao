import SwiftUI
import Sparkle

/// Sparkle 2 自动更新的单例包装。appcast 地址与 EdDSA 公钥写在 Info.plist（SUFeedURL / SUPublicEDKey）。
@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    let controller: SPUStandardUpdaterController
    @Published private(set) var canCheckForUpdates = false
    @Published var automaticallyChecksForUpdates: Bool {
        didSet {
            if controller.updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates {
                controller.updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
            }
        }
    }
    private var observation: NSKeyValueObservation?

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: true,
                                                  updaterDelegate: nil,
                                                  userDriverDelegate: nil)
        automaticallyChecksForUpdates = controller.updater.automaticallyChecksForUpdates
        canCheckForUpdates = controller.updater.canCheckForUpdates
        observation = controller.updater.observe(\.canCheckForUpdates, options: [.new]) { [weak self] updater, _ in
            let value = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheckForUpdates = value }
        }
    }

    func checkForUpdates() {
        controller.checkForUpdates(nil)
    }

    static var currentVersion: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }
}

/// 应用菜单里的「检查更新…」
struct CheckForUpdatesMenuButton: View {
    @ObservedObject private var updater = AppUpdater.shared

    var body: some View {
        Button("检查更新…") { updater.checkForUpdates() }
            .disabled(!updater.canCheckForUpdates)
    }
}

/// 设置页「软件更新」分区：自动检查开关 + 立即检查 + 当前版本（由主代理接入 SettingsView）
struct UpdateSettingsSection: View {
    @ObservedObject private var updater = AppUpdater.shared

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceS) {
            Text("软件更新").font(.jzSection)
            Toggle("自动检查更新", isOn: $updater.automaticallyChecksForUpdates)
            HStack(spacing: JZ.spaceS) {
                Button("立即检查更新") { updater.checkForUpdates() }
                    .disabled(!updater.canCheckForUpdates)
                Spacer()
                Text("当前版本 \(AppUpdater.currentVersion)")
                    .font(.jzCaption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
