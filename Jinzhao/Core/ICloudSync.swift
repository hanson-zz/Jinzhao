import Foundation
import AppKit

/// 打开 / 关闭「把数据存到 iCloud 云盘」。只搬文件，数据不经过今朝的服务器。
@MainActor
enum ICloudSync {
    /// 打开：先备份 → 云盘已有数据时让用户选用哪份 → 复制到云盘 → 切换路径 → 重新载入
    static func enable(store: DataStore) async -> String? {
        guard JinzhaoPaths.storageLocation != .icloud else { return nil }
        guard JinzhaoPaths.isICloudDriveAvailable else {
            BackupService.showAlert(String(localized: "没有检测到 iCloud 云盘"),
                                    String(localized: "请先在「系统设置 > Apple 账户 > iCloud」里打开 iCloud 云盘。"))
            return nil
        }
        let fm = FileManager.default
        let localFile = JinzhaoPaths.localDataFile
        let cloudFile = JinzhaoPaths.iCloudDataFile
        JinzhaoPaths.ensureDir(JinzhaoPaths.iCloudDir)

        BackupService.saveCopy(of: localFile, kind: "before-icloud")

        guard await ensureDownloaded(cloudFile) else {
            BackupService.showAlert(String(localized: "云盘里的数据还没下载完"),
                                    String(localized: "iCloud 云盘正在下载今朝的数据，请稍等片刻再打开。"))
            return nil
        }

        var useCloud = false
        if fm.fileExists(atPath: cloudFile.path) {
            guard let cloudData = DataFileIO.coordinatedRead(cloudFile) else {
                BackupService.showAlert(String(localized: "读取云盘数据失败"),
                                        String(localized: "请稍后再试，当前数据没有改动。"))
                return nil
            }
            let localData = DataFileIO.coordinatedRead(localFile)
            if localData == nil || localData == cloudData {
                useCloud = true
            } else {
                let alert = NSAlert()
                alert.messageText = String(localized: "iCloud 云盘里已经有今朝的数据")
                alert.informativeText = String(localized: "云盘里的数据最后修改于 \(describeDate(cloudFile))，这台 Mac 的数据最后修改于 \(describeDate(localFile))。要用哪一份？没被选中的那份会存进备份文件夹。")
                alert.addButton(withTitle: String(localized: "用云盘里的"))
                alert.addButton(withTitle: String(localized: "用这台 Mac 的"))
                alert.addButton(withTitle: String(localized: "取消"))
                switch alert.runModal() {
                case .alertFirstButtonReturn: useCloud = true
                case .alertSecondButtonReturn: useCloud = false
                default: return nil
                }
            }
            if useCloud, !DataStore.isValidBackupData(cloudData) {
                BackupService.showAlert(String(localized: "云盘里的数据无法读取"),
                                        String(localized: "可以选择「用这台 Mac 的」覆盖它（原文件会先存进备份文件夹）。"))
                return nil
            }
        }

        if !useCloud {
            BackupService.saveCopy(of: cloudFile, kind: "icloud-replaced")
            if let localData = DataFileIO.coordinatedRead(localFile) {
                guard DataFileIO.coordinatedWrite(localData, to: cloudFile) else {
                    BackupService.showAlert(String(localized: "复制到 iCloud 云盘失败"),
                                            String(localized: "请稍后再试，当前数据没有改动。"))
                    return nil
                }
            }
        }
        // 图片双向补齐（只补缺、不删除）
        BackupService.mergeImages(from: JinzhaoPaths.localNoteImagesDir, to: JinzhaoPaths.iCloudNoteImagesDir)
        BackupService.mergeImages(from: JinzhaoPaths.iCloudNoteImagesDir, to: JinzhaoPaths.localNoteImagesDir)

        JinzhaoPaths.storageLocation = .icloud
        store.reloadFromDisk()
        DataSyncMonitor.shared.restart()
        return String(localized: "数据已存到 iCloud 云盘的「今朝」文件夹。")
    }

    /// 关闭：把云盘数据复制回本机（本机旧数据先备份）→ 切回本机。云盘里那份保留不动。
    static func disable(store: DataStore) async -> String? {
        guard JinzhaoPaths.storageLocation == .icloud else { return nil }
        let fm = FileManager.default
        let cloudFile = JinzhaoPaths.iCloudDataFile
        let localFile = JinzhaoPaths.localDataFile

        if JinzhaoPaths.isICloudDriveAvailable {
            guard await ensureDownloaded(cloudFile) else {
                BackupService.showAlert(String(localized: "云盘里的数据还没下载完"),
                                        String(localized: "为了不丢数据，请等 iCloud 云盘下载完成后再关闭。"))
                return nil
            }
            if fm.fileExists(atPath: cloudFile.path) {
                guard let cloudData = DataFileIO.coordinatedRead(cloudFile) else {
                    BackupService.showAlert(String(localized: "读取云盘数据失败"),
                                            String(localized: "请稍后再试，当前数据没有改动。"))
                    return nil
                }
                BackupService.saveCopy(of: localFile, kind: "before-local")
                guard DataFileIO.coordinatedWrite(cloudData, to: localFile) else {
                    BackupService.showAlert(String(localized: "复制回本机失败"),
                                            String(localized: "请稍后再试，当前数据没有改动。"))
                    return nil
                }
            }
            BackupService.mergeImages(from: JinzhaoPaths.iCloudNoteImagesDir, to: JinzhaoPaths.localNoteImagesDir)
        }

        JinzhaoPaths.storageLocation = .local
        DataSyncMonitor.shared.restart()
        store.reloadFromDisk()
        return String(localized: "已切回本机存储，iCloud 云盘里的那份保留不动。")
    }

    /// 云盘文件是未下载占位（.icloud）时触发下载，最多等 30 秒。文件不存在也算 OK。
    private static func ensureDownloaded(_ url: URL) async -> Bool {
        let fm = FileManager.default
        let placeholder = JinzhaoPaths.placeholderURL(for: url)
        if fm.fileExists(atPath: url.path) || !fm.fileExists(atPath: placeholder.path) { return true }
        try? fm.startDownloadingUbiquitousItem(at: url)
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if fm.fileExists(atPath: url.path) { return true }
        }
        return false
    }

    private static func describeDate(_ url: URL) -> String {
        guard let d = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            return "—"
        }
        return d.formatted(date: .abbreviated, time: .shortened)
    }
}
