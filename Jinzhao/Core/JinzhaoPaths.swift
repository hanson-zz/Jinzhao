import Foundation

/// 数据存放位置：本机（应用支持目录）或 iCloud 云盘文件夹。
/// 没有开发者签名，不能用 CloudKit / iCloud 权限，只能把文件放进 iCloud 云盘目录由系统同步。
enum StorageLocation: String {
    case local
    case icloud
}

/// 今朝所有落盘路径集中在这里。数据文件和笔记图片跟随存储位置；
/// 备份、节假日缓存永远留在本机。
enum JinzhaoPaths {
    static let storageLocationKey = "jinzhao.storageLocation"

    // MARK: 本机

    /// ~/Library/Application Support/Jinzhao
    static var localDir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Jinzhao", isDirectory: true)
        ensureDir(d)
        return d
    }

    static var localDataFile: URL { localDir.appendingPathComponent("data.json") }
    static var localNoteImagesDir: URL { localDir.appendingPathComponent("NoteImages", isDirectory: true) }

    /// 自动备份 / 冲突备份 / 恢复前备份，永远在本机
    static var backupsDir: URL {
        let d = localDir.appendingPathComponent("Backups", isDirectory: true)
        ensureDir(d)
        return d
    }

    /// 节假日缓存，永远在本机
    static var holidaysDir: URL { localDir.appendingPathComponent("Holidays", isDirectory: true) }

    // MARK: iCloud 云盘

    /// ~/Library/Mobile Documents/com~apple~CloudDocs（不存在 = 这台 Mac 没开 iCloud 云盘）
    static var iCloudDriveRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }

    static var isICloudDriveAvailable: Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: iCloudDriveRoot.path, isDirectory: &isDir) && isDir.boolValue
    }

    /// iCloud 云盘/今朝
    static var iCloudDir: URL { iCloudDriveRoot.appendingPathComponent("今朝", isDirectory: true) }
    static var iCloudDataFile: URL { iCloudDir.appendingPathComponent("data.json") }
    static var iCloudNoteImagesDir: URL { iCloudDir.appendingPathComponent("NoteImages", isDirectory: true) }

    // MARK: 当前位置

    static var storageLocation: StorageLocation {
        get { StorageLocation(rawValue: UserDefaults.standard.string(forKey: storageLocationKey) ?? "") ?? .local }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: storageLocationKey) }
    }

    /// 选了 iCloud 且云盘目录存在时才真正读写云盘；云盘被关掉时退回本机，避免造出假的云盘目录。
    static var isUsingICloud: Bool { storageLocation == .icloud && isICloudDriveAvailable }

    /// 当前数据目录（data.json 与 NoteImages 所在）
    static var dataDir: URL {
        if isUsingICloud {
            ensureDir(iCloudDir)
            return iCloudDir
        }
        return localDir
    }

    static var dataFile: URL { dataDir.appendingPathComponent("data.json") }

    /// 笔记图片目录，跟随存储位置
    static var noteImagesDir: URL {
        let d = dataDir.appendingPathComponent("NoteImages", isDirectory: true)
        ensureDir(d)
        return d
    }

    // MARK: 工具

    static func isInICloud(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(iCloudDriveRoot.standardizedFileURL.path)
    }

    /// iCloud 未下载占位文件：「.data.json.icloud」
    static func placeholderURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".icloud")
    }

    static var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "dev"
    }

    static func ensureDir(_ url: URL) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }
}
