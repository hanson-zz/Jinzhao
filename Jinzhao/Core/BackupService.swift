import Foundation
import AppKit
import UniformTypeIdentifiers

enum BackupError: LocalizedError {
    case noData
    case archiveFailed(Int32)
    case invalidBackup
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .noData: return String(localized: "还没有可以备份的数据。")
        case .archiveFailed: return String(localized: "打包或解包备份文件失败。")
        case .invalidBackup: return String(localized: "这个文件不是有效的今朝备份。")
        case .writeFailed: return String(localized: "写入数据文件失败，当前数据没有改动。")
        }
    }
}

/// 备份：导出 / 恢复 / 每日自动备份 / 版本升级备份 / 冲突备份。
/// 备份文件夹：~/Library/Application Support/Jinzhao/Backups（永远在本机）。
/// 文件名「类型-日期时间-v版本.json」，类型：auto（自动，留 14 份）、conflict、unsynced、before-restore、before-icloud、before-local、icloud-replaced、unreadable（各留 30 份）。
@MainActor
enum BackupService {
    static let lastVersionKey = "jinzhao.lastLaunchedVersion"
    static let lastAutoBackupKey = "jinzhao.lastAutoBackupAt"
    static let autoKeep = 14
    static let otherKeep = 30
    static let fileExtension = "jinzhao"

    // MARK: - 自动备份

    /// 启动时调用：今天还没有自动备份就备一份；App 版本号变了也备一份
    static func runLaunchBackupIfNeeded() {
        let version = JinzhaoPaths.appVersion
        let defaults = UserDefaults.standard
        let lastVersion = defaults.string(forKey: lastVersionKey)
        let today = stamp(format: "yyyyMMdd")
        let hasToday = backupFiles(kind: "auto").contains { $0.lastPathComponent.hasPrefix("auto-\(today)") }
        if let lastVersion, lastVersion != version {
            saveCopy(of: JinzhaoPaths.dataFile, kind: "auto", note: "from-v\(lastVersion)")
        } else if !hasToday {
            saveCopy(of: JinzhaoPaths.dataFile, kind: "auto")
        }
        defaults.set(version, forKey: lastVersionKey)
    }

    /// 最近一次自动备份时间
    static var lastAutoBackupDate: Date? {
        if let d = UserDefaults.standard.object(forKey: lastAutoBackupKey) as? Date { return d }
        return backupFiles(kind: "auto").first.flatMap { modDate($0) }
    }

    // MARK: - 存一份 data.json 到 Backups

    @discardableResult
    static func saveCopy(of url: URL, kind: String, note: String? = nil) -> URL? {
        guard FileManager.default.fileExists(atPath: url.path),
              let data = DataFileIO.coordinatedRead(url) else { return nil }
        return saveData(data, kind: kind, note: note)
    }

    @discardableResult
    static func saveData(_ data: Data, kind: String, note: String? = nil) -> URL? {
        let dir = JinzhaoPaths.backupsDir
        var base = "\(kind)-\(stamp())-v\(safe(JinzhaoPaths.appVersion))"
        if let note { base += "-\(safe(note))" }
        var dest = dir.appendingPathComponent(base + ".json")
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = dir.appendingPathComponent("\(base)-\(n).json")
            n += 1
        }
        guard (try? data.write(to: dest, options: .atomic)) != nil else { return nil }
        if kind == "auto" {
            UserDefaults.standard.set(Date(), forKey: lastAutoBackupKey)
            prune(kind: kind, keep: autoKeep)
        } else {
            prune(kind: kind, keep: otherKeep)
        }
        return dest
    }

    /// 某类备份，新的在前
    static func backupFiles(kind: String) -> [URL] {
        let fm = FileManager.default
        let all = (try? fm.contentsOfDirectory(at: JinzhaoPaths.backupsDir,
                                               includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return all
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix(kind + "-") }
            .sorted { (modDate($0) ?? .distantPast) > (modDate($1) ?? .distantPast) }
    }

    private static func prune(kind: String, keep: Int) {
        let files = backupFiles(kind: kind)
        guard files.count > keep else { return }
        for f in files.dropFirst(keep) { try? FileManager.default.removeItem(at: f) }
    }

    // MARK: - 导出

    /// 导出备份（zip，扩展名 .jinzhao）：data.json + NoteImages + manifest.json。返回给界面显示的结果文字。
    static func exportBackup() -> String? {
        let panel = NSSavePanel()
        panel.title = String(localized: "导出备份")
        panel.nameFieldStringValue = String(localized: "今朝备份") + "-\(stamp(format: "yyyyMMdd-HHmm")).\(fileExtension)"
        if let t = UTType(filenameExtension: fileExtension) { panel.allowedContentTypes = [t] }
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return nil }
        do {
            try writeArchive(to: dest)
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            return String(localized: "已导出：\(dest.lastPathComponent)")
        } catch {
            showAlert(String(localized: "导出失败"), error.localizedDescription)
            return nil
        }
    }

    static func writeArchive(to dest: URL) throws {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("jinzhao-export-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        guard let data = DataFileIO.coordinatedRead(JinzhaoPaths.dataFile) else { throw BackupError.noData }
        try data.write(to: staging.appendingPathComponent("data.json"))

        let imagesOut = staging.appendingPathComponent("NoteImages", isDirectory: true)
        try fm.createDirectory(at: imagesOut, withIntermediateDirectories: true)
        mergeImages(from: JinzhaoPaths.noteImagesDir, to: imagesOut)

        let manifest: [String: Any] = [
            "format": 1,
            "app": "Jinzhao",
            "version": JinzhaoPaths.appVersion,
            "createdAt": ISO8601DateFormatter().string(from: Date())
        ]
        if let m = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted]) {
            try? m.write(to: staging.appendingPathComponent("manifest.json"))
        }

        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }   // 保存面板已确认覆盖
        try runDitto(["-c", "-k", "--norsrc", staging.path, dest.path])
    }

    // MARK: - 恢复

    /// 选备份文件 → 确认 → 先备份当前数据 → 替换 → 重新载入。
    /// 支持 .jinzhao / .zip（导出的备份）和 .json（Backups 里的自动备份）。
    static func restoreBackup(store: DataStore) -> String? {
        let panel = NSOpenPanel()
        panel.title = String(localized: "恢复备份")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        var types: [UTType] = [.zip, .json]
        if let t = UTType(filenameExtension: fileExtension) { types.insert(t, at: 0) }
        panel.allowedContentTypes = types
        guard panel.runModal() == .OK, let src = panel.url else { return nil }

        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("jinzhao-restore-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }

        var dataURL: URL?
        var imagesURL: URL?
        if src.pathExtension.lowercased() == "json" {
            dataURL = src
        } else {
            do {
                try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                try runDitto(["-x", "-k", src.path, tmp.path])
            } catch {
                showAlert(String(localized: "恢复失败"), error.localizedDescription)
                return nil
            }
            // data.json 在根目录，或包在一层文件夹里
            var candidates = [tmp]
            if let subs = try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil) {
                candidates += subs.filter { $0.hasDirectoryPath && !$0.lastPathComponent.hasPrefix("__MACOSX") }
            }
            if let root = candidates.first(where: { fm.fileExists(atPath: $0.appendingPathComponent("data.json").path) }) {
                dataURL = root.appendingPathComponent("data.json")
                let img = root.appendingPathComponent("NoteImages", isDirectory: true)
                if fm.fileExists(atPath: img.path) { imagesURL = img }
            }
        }

        guard let dataURL, let data = try? Data(contentsOf: dataURL), DataStore.isValidBackupData(data) else {
            showAlert(String(localized: "恢复失败"), BackupError.invalidBackup.localizedDescription)
            return nil
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "恢复这份备份？")
        alert.informativeText = String(localized: "备份里的内容会覆盖当前所有任务、习惯、收件箱和笔记。恢复前会自动把当前数据另存一份到备份文件夹；笔记图片只会补充，不会删除。")
        alert.addButton(withTitle: String(localized: "恢复"))
        alert.addButton(withTitle: String(localized: "取消"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }

        let current = JinzhaoPaths.dataFile
        if fm.fileExists(atPath: current.path), saveCopy(of: current, kind: "before-restore") == nil {
            showAlert(String(localized: "恢复失败"), String(localized: "没能先备份当前数据，为了安全已停止恢复。"))
            return nil
        }
        if let imagesURL { mergeImages(from: imagesURL, to: JinzhaoPaths.noteImagesDir) }
        guard DataFileIO.coordinatedWrite(data, to: current) else {
            showAlert(String(localized: "恢复失败"), BackupError.writeFailed.localizedDescription)
            return nil
        }
        store.reloadFromDisk()
        return String(localized: "已恢复备份。原来的数据已另存到备份文件夹。")
    }

    // MARK: - 访达

    static func revealDataFolder() {
        let file = JinzhaoPaths.dataFile
        if FileManager.default.fileExists(atPath: file.path) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } else {
            NSWorkspace.shared.open(JinzhaoPaths.dataDir)
        }
    }

    static func revealBackupsFolder() {
        NSWorkspace.shared.open(JinzhaoPaths.backupsDir)
    }

    // MARK: - 工具

    /// 图片按文件名合并：只补缺，不覆盖、不删除（文件名是 UUID，同名即同图）
    static func mergeImages(from src: URL, to dest: URL) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: src, includingPropertiesForKeys: nil) else { return }
        JinzhaoPaths.ensureDir(dest)
        for f in files {
            let name = f.lastPathComponent
            if name.hasPrefix(".") || f.hasDirectoryPath { continue }   // 跳过 .DS_Store / .xxx.icloud 占位
            let target = dest.appendingPathComponent(name)
            if fm.fileExists(atPath: target.path) { continue }
            try? fm.copyItem(at: f, to: target)
        }
    }

    static func runDitto(_ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw BackupError.archiveFailed(p.terminationStatus) }
    }

    static func showAlert(_ title: String, _ info: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = info
        alert.addButton(withTitle: String(localized: "好"))
        alert.runModal()
    }

    static func stamp(_ date: Date = Date(), format: String = "yyyyMMdd-HHmmss") -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f.string(from: date)
    }

    private static func safe(_ s: String) -> String {
        s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: " ", with: "_")
    }

    private static func modDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}
