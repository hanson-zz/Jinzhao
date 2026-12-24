import Foundation

/// 正式版 Bundle ID 从 app.jinzhao.dev 改成 app.jinzhao 后，系统会把偏好设置存到新的域里。
/// 首次启动时把旧域（app.jinzhao.dev）里今朝自己的设置复制过来，用户的外观、语言、各种视图选择不丢。
/// 只读旧域，不删除；新域里已有的键绝不覆盖。数据文件 data.json 的路径与 Bundle ID 无关，不受影响。
enum LegacyMigration {
    static let legacyDomain = "app.jinzhao.dev"
    static let doneKey = "jinzhao.migratedFromDev"

    /// 允许迁移的键：今朝自己的前缀，以及语言设置写入的 AppleLanguages（只取旧域自身存的值）
    private static let allowedPrefixes = ["jinzhao.", "jz."]
    private static let allowedExactKeys: Set<String> = ["AppleLanguages"]

    static func runIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        guard let currentID = Bundle.main.bundleIdentifier, currentID != legacyDomain else {
            // 仍以旧 ID 运行（开发构建）时没有可迁移的东西，也不打标记，等正式 ID 时再迁移
            return
        }

        // persistentDomain 只含该域自己存的值，不会混入全局域（如系统的 AppleLanguages）
        let legacy = defaults.persistentDomain(forName: legacyDomain) ?? [:]
        let current = defaults.persistentDomain(forName: currentID) ?? [:]
        var copied = 0
        for (key, value) in legacy {
            let allowed = allowedExactKeys.contains(key) || allowedPrefixes.contains { key.hasPrefix($0) }
            guard allowed, key != doneKey, current[key] == nil else { continue }
            defaults.set(value, forKey: key)
            copied += 1
        }
        defaults.set(true, forKey: doneKey)
        if copied > 0 {
            NSLog("[Jinzhao] 已从 %@ 迁移 %d 项设置", legacyDomain, copied)
        }
    }
}
