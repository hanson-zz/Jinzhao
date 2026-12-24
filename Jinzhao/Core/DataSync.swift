import Foundation
import AppKit
import CryptoKit

/// data.json 的读写入口：云盘里的文件用 NSFileCoordinator 协调读写；
/// 记住上次读/写时的「指纹」（修改时间 + 大小 + 内容哈希），用来发现别的 Mac 改过文件。
@MainActor
enum DataFileIO {
    struct Fingerprint: Equatable {
        var modDate: Date?
        var size: Int?
        var hash: String
    }

    /// 按文件路径记住上次读/写的指纹
    private static var known: [String: Fingerprint] = [:]
    /// 云盘里的 data.json 还是未下载占位，正在等下载
    private(set) static var awaitingDownload = false
    /// 等下载期间产生的修改（不覆盖云盘，下载完后存成备份）
    private static var pendingData: Data?

    // MARK: 底层读写

    static func coordinatedRead(_ url: URL) -> Data? {
        guard JinzhaoPaths.isInICloud(url) else { return try? Data(contentsOf: url) }
        var result: Data?
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &err) { u in
            result = try? Data(contentsOf: u)
        }
        return result
    }

    @discardableResult
    static func coordinatedWrite(_ data: Data, to url: URL) -> Bool {
        JinzhaoPaths.ensureDir(url.deletingLastPathComponent())
        guard JinzhaoPaths.isInICloud(url) else {
            return (try? data.write(to: url, options: .atomic)) != nil
        }
        var ok = false
        var err: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing, error: &err) { u in
            ok = (try? data.write(to: u, options: .atomic)) != nil
        }
        return ok && err == nil
    }

    // MARK: DataStore 用

    /// 读当前数据文件；云盘占位文件会触发下载并返回 nil
    static func read(_ url: URL) -> Data? {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            if JinzhaoPaths.isInICloud(url), fm.fileExists(atPath: JinzhaoPaths.placeholderURL(for: url).path) {
                awaitingDownload = true
                try? fm.startDownloadingUbiquitousItem(at: url)
            }
            return nil
        }
        guard let data = coordinatedRead(url) else { return nil }
        awaitingDownload = false
        remember(url, data: data)
        return data
    }

    /// 保存：磁盘上的文件若在我上次读/写之后被改过（别的 Mac），先把磁盘版本存一份冲突备份，再以本次写入为准。
    static func write(_ data: Data, to url: URL) {
        let fm = FileManager.default
        if JinzhaoPaths.isInICloud(url), !fm.fileExists(atPath: url.path),
           fm.fileExists(atPath: JinzhaoPaths.placeholderURL(for: url).path) {
            // 云盘那份还没下载下来：绝不拿内存里的（可能是空的）数据覆盖它
            awaitingDownload = true
            pendingData = data
            try? fm.startDownloadingUbiquitousItem(at: url)
            return
        }
        if fm.fileExists(atPath: url.path) {
            if let prev = known[url.path] {
                if diskDiffers(url, from: prev) { BackupService.saveCopy(of: url, kind: "conflict") }
            } else if let disk = coordinatedRead(url), disk != data {
                BackupService.saveData(disk, kind: "conflict")
            }
        }
        if coordinatedWrite(data, to: url) {
            remember(url, data: data)
        }
    }

    /// 监听器用：磁盘上的文件是否被别人改过（需要重新载入）
    static func hasExternalChange(_ url: URL) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            if JinzhaoPaths.isInICloud(url), fm.fileExists(atPath: JinzhaoPaths.placeholderURL(for: url).path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
            }
            return false
        }
        if awaitingDownload { return true }
        guard let prev = known[url.path] else { return true }
        return diskDiffers(url, from: prev)
    }

    /// 取走等下载期间没写进去的修改
    static func takePendingData() -> Data? {
        defer { pendingData = nil }
        return pendingData
    }

    // MARK: 指纹

    private static func attributes(_ url: URL) -> (Date?, Int?) {
        guard let a = try? FileManager.default.attributesOfItem(atPath: url.path) else { return (nil, nil) }
        return (a[.modificationDate] as? Date, (a[.size] as? NSNumber)?.intValue)
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func remember(_ url: URL, data: Data) {
        let a = attributes(url)
        known[url.path] = Fingerprint(modDate: a.0, size: a.1, hash: hash(data))
    }

    /// 先比修改时间和大小（便宜），变了再比内容哈希；内容没变只更新时间，不算改动
    private static func diskDiffers(_ url: URL, from prev: Fingerprint) -> Bool {
        let a = attributes(url)
        if a.0 == prev.modDate && a.1 == prev.size { return false }
        guard let disk = coordinatedRead(url) else { return false }
        let h = hash(disk)
        if h == prev.hash {
            known[url.path] = Fingerprint(modDate: a.0, size: a.1, hash: h)
            return false
        }
        return true
    }
}

/// 数据在 iCloud 云盘时，监听别的 Mac 改了 data.json：目录事件（DispatchSource）+ 每 30 秒兜底 + 回到前台时检查。
@MainActor
final class DataSyncMonitor {
    static let shared = DataSyncMonitor()

    private weak var store: DataStore?
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var activeObserver: NSObjectProtocol?
    private var checkScheduled = false

    func attach(_ store: DataStore) {
        self.store = store
        restart()
    }

    /// 存储位置切换后调用
    func restart() {
        stop()
        guard JinzhaoPaths.isUsingICloud else { return }
        let dir = JinzhaoPaths.dataDir
        let fd = open(dir.path, O_EVTONLY)
        if fd >= 0 {
            let src = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete, .extend, .attrib, .link],
                queue: .main
            )
            src.setEventHandler { [weak self] in
                Task { @MainActor in self?.scheduleCheck() }
            }
            src.setCancelHandler { close(fd) }
            src.resume()
            source = src
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
        // 刚切过来时可能正好在等下载
        if DataFileIO.awaitingDownload { scheduleCheck() }
    }

    func stop() {
        source?.cancel()
        source = nil
        timer?.invalidate()
        timer = nil
        if let o = activeObserver { NotificationCenter.default.removeObserver(o) }
        activeObserver = nil
    }

    /// 目录事件常常一连串来，合并成一次检查
    private func scheduleCheck() {
        guard !checkScheduled else { return }
        checkScheduled = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            self.checkScheduled = false
            self.check()
        }
    }

    func check() {
        guard JinzhaoPaths.isUsingICloud, let store else { return }
        let url = JinzhaoPaths.dataFile
        guard DataFileIO.hasExternalChange(url) else { return }
        if let pending = DataFileIO.takePendingData() {
            // 等下载期间在这台 Mac 上做的修改：存一份，不丢
            BackupService.saveData(pending, kind: "unsynced")
        }
        store.reloadFromDisk()
    }
}
