import SwiftUI
import AppKit

/// 设置页「数据与备份」：数据位置（本机 / iCloud 云盘）、导出备份、恢复备份、打开数据文件夹、最近自动备份时间。
/// 需要环境里有 DataStore（.environmentObject(store)）。
struct DataSettingsSection: View {
    @EnvironmentObject private var store: DataStore
    @AppStorage(JinzhaoPaths.storageLocationKey) private var locationRaw: String = StorageLocation.local.rawValue
    @State private var busy = false
    @State private var message: String?
    @State private var lastBackup: Date?
    @State private var iCloudAvailable = JinzhaoPaths.isICloudDriveAvailable

    private var wantsICloud: Bool { locationRaw == StorageLocation.icloud.rawValue }

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceS) {
            Text("数据与备份").font(.jzSection)

            HStack {
                Text("数据位置").font(.jzBody)
                Spacer()
                if wantsICloud && iCloudAvailable {
                    Label("iCloud 云盘", systemImage: "icloud")
                        .font(.callout).foregroundStyle(.secondary)
                } else {
                    Label("本机", systemImage: "laptopcomputer")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }

            HStack {
                Text("把数据存到 iCloud 云盘").font(.jzBody)
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                Toggle("把数据存到 iCloud 云盘", isOn: Binding(
                    get: { wantsICloud },
                    set: { on in switchLocation(toICloud: on) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(busy || (!iCloudAvailable && !wantsICloud))
            }

            if !iCloudAvailable {
                HStack(alignment: .firstTextBaseline) {
                    (wantsICloud
                     ? Text("iCloud 云盘当前不可用，暂时读写本机数据。请到系统设置打开 iCloud 云盘。")
                     : Text("这台 Mac 没有开启 iCloud 云盘。请到「系统设置 > Apple 账户 > iCloud」打开 iCloud 云盘后再回来。"))
                        .font(.jzCaption).foregroundStyle(JZ.warm)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("打开系统设置") { openICloudSettings() }
                        .glassButton().controlSize(.small)
                }
            }

            Text("通过 iCloud 云盘同步数据文件（放在 iCloud 云盘的「今朝」文件夹），数据不经过今朝的服务器。多台 Mac 尽量不要同时编辑同一条内容；万一冲突，以最后保存的为准，另一份会自动存进备份文件夹。")
                .font(.jzCaption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: JZ.spaceS) {
                Button("导出备份…") {
                    if let m = BackupService.exportBackup() { message = m }
                }
                .glassButton()
                Button("恢复备份…") {
                    if let m = BackupService.restoreBackup(store: store) { message = m }
                    refresh()
                }
                .glassButton()
                Spacer()
            }
            .disabled(busy)

            HStack(spacing: JZ.spaceS) {
                Button("在访达中显示数据文件夹") { BackupService.revealDataFolder() }
                    .glassButton()
                Button("打开备份文件夹") { BackupService.revealBackupsFolder() }
                    .glassButton()
                Spacer()
            }

            if let lastBackup {
                Text("最近自动备份：\(lastBackup.formatted(date: .abbreviated, time: .shortened))")
                    .font(.jzCaption).foregroundStyle(.secondary)
            } else {
                Text("还没有自动备份。每天第一次打开今朝时会自动备份一次，保留最近 14 份。")
                    .font(.jzCaption).foregroundStyle(.secondary)
            }

            if let message {
                Text(message)
                    .font(.jzCaption).foregroundStyle(JZ.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { refresh() }
    }

    private func refresh() {
        iCloudAvailable = JinzhaoPaths.isICloudDriveAvailable
        lastBackup = BackupService.lastAutoBackupDate
    }

    private func switchLocation(toICloud on: Bool) {
        guard on != wantsICloud, !busy else { return }
        busy = true
        message = nil
        Task { @MainActor in
            let result: String?
            if on {
                result = await ICloudSync.enable(store: store)
            } else {
                result = await ICloudSync.disable(store: store)
            }
            if let result { message = result }
            busy = false
            refresh()
        }
    }

    private func openICloudSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preferences.AppleIDPrefPane") {
            NSWorkspace.shared.open(url)
        }
    }
}
