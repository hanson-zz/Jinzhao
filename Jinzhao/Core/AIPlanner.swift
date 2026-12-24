import Foundation
import Security

// MARK: - 自带 Key 的 AI 每日规划
//
// 今朝不经过任何服务器：请求由本机直接发给用户自己选择的 AI 服务商（OpenAI 兼容的 Chat Completions 接口）。
// API Key 只存在系统钥匙串（service "app.jinzhao.ai"，account = 提供商 id），不进 data.json，也不进 UserDefaults。

// MARK: 提供商

struct AIProvider: Identifiable, Hashable {
    let id: String
    let name: String
    let baseURL: String
    let model: String
    /// 去哪里申请 Key（设置页里给个链接）
    let keyPageURL: String?
    /// 关掉「思考模式」的额外参数（规划要快、要稳定输出 JSON），nil 表示不额外传
    let extraBody: [String: Any]?

    static func == (a: AIProvider, b: AIProvider) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var isCustom: Bool { id == "custom" }

    // 2026-12-24 核对官方文档：
    // DeepSeek：base_url https://api.deepseek.com，模型 deepseek-flash（deepseek-chat 已于 2026-07-24 停用），思考模式默认开启 → 关掉
    // 通义千问：百炼北京 DashScope 兼容域名仍可用，qwen-plus
    // Kimi：moonshot-v1 全系列已下线，当前 kimi-k3 / kimi-k3.1-pro
    // 智谱：glm-4.7-flash（免费），思考模式可用 thinking.type=disabled 关闭
    // 豆包（火山方舟）：https://ark.cn-beijing.volces.com/api/v3，doubao-seed-2-2-turbo-261215（2026-12-21 文档示例），thinking.type=disabled；需先在方舟「开通管理」开通模型
    // OpenAI：gpt-4o-mini 将于 2027-01-14 关停，官方替代 gpt-6-luna
    static let all: [AIProvider] = [
        AIProvider(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com", model: "deepseek-flash",
                   keyPageURL: "https://platform.deepseek.com/api_keys",
                   extraBody: ["thinking": ["type": "disabled"]]),
        AIProvider(id: "qwen", name: "通义千问", baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-plus",
                   keyPageURL: "https://bailian.console.aliyun.com/", extraBody: nil),
        AIProvider(id: "kimi", name: "Kimi", baseURL: "https://api.moonshot.cn/v1", model: "kimi-k3",
                   keyPageURL: "https://platform.moonshot.cn/console/api-keys", extraBody: nil),
        AIProvider(id: "zhipu", name: "智谱", baseURL: "https://open.bigmodel.cn/api/paas/v4", model: "glm-4.7-flash",
                   keyPageURL: "https://bigmodel.cn/usercenter/proj-mgmt/apikeys",
                   extraBody: ["thinking": ["type": "disabled"]]),
        AIProvider(id: "doubao", name: "豆包", baseURL: "https://ark.cn-beijing.volces.com/api/v3", model: "doubao-seed-2-2-turbo-261215",
                   keyPageURL: "https://ark.volcengine.com/region:cn-beijing/apiKey",
                   extraBody: ["thinking": ["type": "disabled"]]),
        AIProvider(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", model: "gpt-6-luna",
                   keyPageURL: "https://platform.openai.com/api-keys",
                   extraBody: ["reasoning_effort": "none"]),
        AIProvider(id: "custom", name: "自定义", baseURL: "", model: "",
                   keyPageURL: nil, extraBody: nil),
    ]

    /// 界面显示用的名称（name 本身不变）
    var localizedName: String { L10n.tr(name) }

    static func byID(_ id: String) -> AIProvider {
        all.first { $0.id == id } ?? all[0]
    }
}

// MARK: 设置（非敏感项放 UserDefaults）

enum AISettings {
    static let providerKey = "jinzhao.ai.provider"
    static let customBaseURLKey = "jinzhao.ai.customBaseURL"
    static let workStartKey = "jinzhao.ai.workStartMinutes"
    static let workEndKey = "jinzhao.ai.workEndMinutes"
    static func modelKey(_ providerID: String) -> String { "jinzhao.ai.model.\(providerID)" }

    static let defaultWorkStart = 9 * 60
    static let defaultWorkEnd = 18 * 60

    static var provider: AIProvider {
        AIProvider.byID(UserDefaults.standard.string(forKey: providerKey) ?? "deepseek")
    }

    static func baseURL(for p: AIProvider) -> String {
        if p.isCustom { return (UserDefaults.standard.string(forKey: customBaseURLKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return p.baseURL
    }

    static func model(for p: AIProvider) -> String {
        let saved = (UserDefaults.standard.string(forKey: modelKey(p.id)) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return saved.isEmpty ? p.model : saved
    }

    static var workStart: Int {
        let v = UserDefaults.standard.object(forKey: workStartKey) as? Int
        return v ?? defaultWorkStart
    }

    static var workEnd: Int {
        let v = UserDefaults.standard.object(forKey: workEndKey) as? Int
        return v ?? defaultWorkEnd
    }

    /// 当前提供商是否已配置好（有 Key、有地址、有模型）
    static var isConfigured: Bool {
        let p = provider
        return AIKeychain.read(account: p.id) != nil && !baseURL(for: p).isEmpty && !model(for: p).isEmpty
    }
}

// MARK: 钥匙串

enum AIKeychain {
    static let service = "app.jinzhao.ai"

    private static func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read(account: String) -> String? {
        var q = baseQuery(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        guard status == errSecSuccess, let data = out as? Data,
              let s = String(data: data, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    @discardableResult
    static func save(_ key: String, account: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return false }
        let q = baseQuery(account)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(q as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return true }
        if status == errSecItemNotFound {
            var add = q
            add[kSecValueData as String] = data
            add[kSecAttrLabel as String] = "今朝 AI 规划 API Key"
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return false
    }

    @discardableResult
    static func delete(account: String) -> Bool {
        let status = SecItemDelete(baseQuery(account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

// MARK: 规划数据

struct AIPlanBlock: Identifiable, Equatable {
    var id = UUID()
    /// 对应已有任务；nil = 模型建议的新事项
    var taskID: UUID?
    var title: String
    var start: Date
    var minutes: Int
    var reason: String
    /// "task" / "habit" / "break" / "new"
    var kind: String
    /// 本地校验时挪动过时间（原时间与日程冲突或不在空档里）
    var adjusted: Bool = false

    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }
}

struct AIPlan: Equatable {
    var summary: String
    var blocks: [AIPlanBlock]
    var tips: [String]
    /// 模型给了但放不进空档、被丢掉的条数
    var droppedCount: Int = 0
}

struct AIPlanError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
    init(_ m: String) { message = m }
}

// MARK: 规划器

enum AIPlanner {
    static let timeout: TimeInterval = 30

    struct Input {
        var day: Date
        var tasks: [TaskItem]
        var events: [CalendarEventItem]
        var habits: [HabitItem]
        var note: String
        var workStart: Int   // 分钟
        var workEnd: Int     // 分钟
        var now: Date = Date()
    }

    private static var cal: Calendar { Calendar(identifier: .gregorian) }

    // MARK: 选哪些任务

    /// 当天要排的未完成任务：无截止 / 截止在当天或之前，且没有被排到别的日子。按优先级、截止排序，最多 40 条。
    static func candidateTasks(from tasks: [TaskItem], day: Date) -> [TaskItem] {
        let dayStart = cal.startOfDay(for: day)
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        return tasks.filter { t in
            guard !t.isDone else { return false }
            if let due = t.dueDate, due >= dayEnd { return false }
            if let s = t.scheduledStart, !cal.isDate(s, inSameDayAs: day) { return false }
            return true
        }
        .sorted(by: DataStore.byPriorityThenDue)
        .prefix(40).map { $0 }
    }

    // MARK: 空档

    struct Interval { var start: Date; var end: Date }

    /// 工作时间内、去掉日程和已排任务后的空档（15 分钟对齐）。看今天时从「现在」之后开始。
    static func freeSlots(_ input: Input) -> [Interval] {
        let dayStart = cal.startOfDay(for: input.day)
        var winStart = dayStart.addingTimeInterval(Double(input.workStart) * 60)
        let winEnd = dayStart.addingTimeInterval(Double(max(input.workEnd, input.workStart + 15)) * 60)
        if cal.isDate(input.day, inSameDayAs: input.now) {
            winStart = max(winStart, ceil15(input.now))
        }
        guard winStart < winEnd else { return [] }
        var busy: [Interval] = input.events.filter { !$0.isAllDay }.map { Interval(start: $0.start, end: $0.end) }
        for t in input.tasks {
            if let s = t.scheduledStart, let e = t.scheduledEnd, cal.isDate(s, inSameDayAs: input.day) {
                busy.append(Interval(start: s, end: e))
            }
        }
        busy.sort { $0.start < $1.start }
        var slots: [Interval] = []
        var cursor = winStart
        for b in busy {
            if b.end <= cursor { continue }
            if b.start >= winEnd { break }
            let gapEnd = floor15(min(b.start, winEnd))
            if gapEnd.timeIntervalSince(cursor) >= 15 * 60 { slots.append(Interval(start: cursor, end: gapEnd)) }
            cursor = max(cursor, ceil15(b.end))
        }
        if winEnd.timeIntervalSince(cursor) >= 15 * 60 { slots.append(Interval(start: cursor, end: winEnd)) }
        return slots
    }

    static func ceil15(_ d: Date) -> Date {
        let base = cal.startOfDay(for: d)
        let secs = d.timeIntervalSince(base)
        return base.addingTimeInterval((secs / 900).rounded(.up) * 900)
    }

    static func floor15(_ d: Date) -> Date {
        let base = cal.startOfDay(for: d)
        let secs = d.timeIntervalSince(base)
        return base.addingTimeInterval((secs / 900).rounded(.down) * 900)
    }

    private static func hm(_ d: Date) -> String {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    private static func hm(minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    // MARK: 生成

    static func generate(_ input: Input) async throws -> AIPlan {
        let provider = AISettings.provider
        guard let key = AIKeychain.read(account: provider.id) else {
            throw AIPlanError(String(localized: "还没有填写 \(provider.localizedName) 的 API Key，请先在设置里填写。"))
        }
        let tasks = candidateTasks(from: input.tasks, day: input.day)
        let slots = freeSlots(input)
        // 短编号 t1、t2… 比 UUID 更不容易被模型抄错
        var idMap: [String: UUID] = [:]
        var taskLines: [[String: Any]] = []
        for (i, t) in tasks.enumerated() {
            let sid = "t\(i + 1)"
            idMap[sid] = t.id
            var row: [String: Any] = [
                "id": sid,
                "title": t.title,
                "priority": t.priorityLevel.short,
            ]
            if let est = t.scheduledMinutes { row["estimatedMinutes"] = est }
            if let due = t.dueDate {
                row["due"] = cal.isDate(due, inSameDayAs: input.day) ? "当天 \(hm(due))"
                    : (due < input.day ? "已逾期" : DataStore.key(for: due))
            }
            if let s = t.scheduledStart, cal.isDate(s, inSameDayAs: input.day) {
                row["alreadyScheduled"] = "\(hm(s)) 起 \(t.scheduledMinutes ?? 30) 分钟（固定，不要重排）"
            }
            taskLines.append(row)
        }
        var events: [[String: Any]] = []
        for e in input.events {
            if e.isAllDay {
                events.append(["title": e.title, "allDay": true])
            } else {
                events.append(["title": e.title, "start": hm(e.start), "end": hm(e.end)])
            }
        }
        let habits: [[String: Any]] = input.habits.map { h in
            var r: [String: Any] = ["name": h.name, "target": "\(Int(h.targetPerDay))\(h.unit)"]
            if let t = h.scheduledTime { r["time"] = t }
            return r
        }
        let payload: [String: Any] = [
            "date": DataStore.key(for: input.day),
            "workHours": "\(hm(minutes: input.workStart))-\(hm(minutes: input.workEnd))",
            "freeSlots": slots.map { "\(hm($0.start))-\(hm($0.end))" },
            "tasks": taskLines,
            "calendarEvents": events,
            "habits": habits,
            "userNote": input.note.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        let payloadData = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let payloadText = String(data: payloadData, encoding: .utf8) ?? "{}"

        // 英文界面时让模型用英文写说明文字；已有任务的标题保持原文
        let langRule = L10n.isEnglish
            ? "summary、reason、tips 以及新增事项的 title 全部用英文（English）书写；已有任务的 title 保持原样。"
            : "全部用简体中文。"
        let system = """
        你是「今朝」日程 App 里的每日规划助手。根据用户当天的任务、日程、习惯和补充说明，把任务排进空档。
        规则：
        1. 只能把任务排在 freeSlots 列出的空档里，绝不能与 calendarEvents 或 alreadyScheduled 的任务重叠。
        2. 开始时间必须是 15 分钟的整数倍（如 09:00、09:15），时长 minutes 是 15 的倍数，最少 15。
        3. 有 estimatedMinutes 就按它排；没有就自己估一个合理时长（通常 30–90 分钟）。
        4. 优先级高、已逾期、当天截止的任务优先，放在精力好的时段；尊重 userNote 里的要求。
        5. 排不下的任务不要硬塞，在 tips 里提醒。已 alreadyScheduled 的任务不要输出。
        6. 习惯可以排一个块（taskId 留空，kind 为 "habit"）；你建议新增的事项 taskId 留空，kind 为 "new"；休息 kind 为 "break"。
        7. 只输出一个 JSON 对象，不要任何其他文字，不要 markdown 代码块。格式：
        {"summary":"一句话总结","blocks":[{"taskId":"t1 或空字符串","title":"…","start":"HH:mm","minutes":45,"reason":"不超过 20 字的理由","kind":"task"}],"tips":["…"]}
        blocks 按时间先后排列。\(langRule)
        """
        let user = "这是我当天的数据（JSON）：\n\(payloadText)\n请输出 json 格式的规划。"

        let content = try await chat(provider: provider, key: key,
                                     messages: [["role": "system", "content": system],
                                                ["role": "user", "content": user]],
                                     wantsJSON: true)
        return try parsePlan(content, input: input, slots: slots, idMap: idMap, tasks: tasks)
    }

    /// 测试连接：发一句最短的话，能拿到回复就算通
    static func testConnection(providerID: String) async throws -> String {
        let p = AIProvider.byID(providerID)
        guard let key = AIKeychain.read(account: p.id) else { throw AIPlanError(String(localized: "还没有保存 API Key。")) }
        let reply = try await chat(provider: p, key: key,
                                   messages: [["role": "user", "content": "只回复两个字：你好"]],
                                   wantsJSON: false)
        return reply.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: 网络

    private static func chat(provider: AIProvider, key: String, messages: [[String: String]],
                             wantsJSON: Bool, maxTokens: Int? = nil) async throws -> String {
        let base = AISettings.baseURL(for: provider)
        let model = AISettings.model(for: provider)
        guard !base.isEmpty else { throw AIPlanError(String(localized: "请先填写 Base URL。")) }
        guard !model.isEmpty else { throw AIPlanError(String(localized: "请先填写模型名。")) }
        var trimmedBase = base
        while trimmedBase.hasSuffix("/") { trimmedBase.removeLast() }
        if trimmedBase.hasSuffix("/chat/completions") {
            trimmedBase = String(trimmedBase.dropLast("/chat/completions".count))
        }
        guard let url = URL(string: trimmedBase + "/chat/completions"),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw AIPlanError(String(localized: "Base URL 格式不对，应以 https:// 开头。"))
        }

        func makeBody(extras: Bool) throws -> Data {
            var body: [String: Any] = ["model": model, "messages": messages, "stream": false]
            if let maxTokens { body["max_tokens"] = maxTokens }
            if extras {
                if wantsJSON { body["response_format"] = ["type": "json_object"] }
                if let extra = provider.extraBody { for (k, v) in extra { body[k] = v } }
            }
            return try JSONSerialization.data(withJSONObject: body)
        }

        // 先带上 JSON 模式 / 关思考参数；服务商不认（400）就去掉再试一次
        do {
            return try await send(url: url, key: key, body: try makeBody(extras: true))
        } catch let e as HTTPFailure where e.status == 400 || e.status == 422 {
            do {
                return try await send(url: url, key: key, body: try makeBody(extras: false))
            } catch let e2 as HTTPFailure {
                throw AIPlanError(describe(e2))
            }
        } catch let e as HTTPFailure {
            throw AIPlanError(describe(e))
        }
    }

    private struct HTTPFailure: Error {
        let status: Int
        let message: String?
    }

    private static func send(url: URL, key: String, body: Data) async throws -> String {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = body
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let result: (Data, URLResponse)
        do {
            result = try await session.data(for: req)
        } catch let e as URLError {
            throw AIPlanError(describe(e))
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw AIPlanError(String(localized: "网络请求失败：\(error.localizedDescription)"))
        }
        let data = result.0
        guard let http = result.1 as? HTTPURLResponse else { throw AIPlanError(String(localized: "服务商返回了无法识别的响应。")) }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPFailure(status: http.statusCode, message: serverMessage(data))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIPlanError(String(localized: "服务商返回的内容不是 JSON，请检查 Base URL 是否正确。"))
        }
        if let err = obj["error"] as? [String: Any], let m = err["message"] as? String {
            throw AIPlanError(String(localized: "服务商返回错误：\(m)"))
        }
        guard let choices = obj["choices"] as? [[String: Any]], let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw AIPlanError(String(localized: "服务商的回复里没有内容，请检查模型名。"))
        }
        if let content = message["content"] as? String, !content.isEmpty { return content }
        if let parts = message["content"] as? [[String: Any]] {
            let joined = parts.compactMap { $0["text"] as? String }.joined()
            if !joined.isEmpty { return joined }
        }
        throw AIPlanError(String(localized: "模型这次没有给出回复，请重新生成。"))
    }

    private static func serverMessage(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            let s = String(data: data.prefix(200), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (s?.isEmpty ?? true) ? nil : s
        }
        if let err = obj["error"] as? [String: Any], let m = err["message"] as? String { return m }
        if let m = obj["message"] as? String { return m }
        if let m = obj["error"] as? String { return m }
        return nil
    }

    private static func describe(_ e: HTTPFailure) -> String {
        let detail = e.message.map { "（" + String($0.prefix(120)) + "）" } ?? ""
        switch e.status {
        case 401: return String(localized: "API Key 无效或已过期，请在设置里重新填写。") + detail
        case 403: return String(localized: "这个 API Key 没有调用该模型的权限，或账户未实名 / 未开通。") + detail
        case 402: return String(localized: "账户余额不足，请到服务商后台充值。") + detail
        case 404: return String(localized: "找不到接口或模型，请检查 Base URL 和模型名。") + detail
        case 429: return String(localized: "请求太频繁或额度用完了，稍等一会儿再试。") + detail
        case 400, 422: return String(localized: "请求被服务商拒绝，可能是模型名不对。") + detail
        case 500...599: return String(localized: "服务商暂时出了问题（\(e.status)），请稍后再试。")
        default: return String(localized: "请求失败（\(e.status)）。") + detail
        }
    }

    private static func describe(_ e: URLError) -> String {
        switch e.code {
        case .timedOut: return String(localized: "请求超时（30 秒），服务商响应太慢，请稍后再试。")
        case .notConnectedToInternet, .networkConnectionLost: return String(localized: "网络未连接，请检查网络后再试。")
        case .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost: return String(localized: "连不上服务商，请检查 Base URL 或网络。")
        case .secureConnectionFailed, .serverCertificateUntrusted: return String(localized: "安全连接失败，请检查 Base URL。")
        case .cancelled: return String(localized: "已取消。")
        default: return String(localized: "网络请求失败：\(e.localizedDescription)")
        }
    }

    // MARK: 解析 + 校验

    /// 截取第一个 { 到最后一个 }（兼容模型多说话、包了 ```json 代码块的情况）
    static func extractJSONObject(_ text: String) -> [String: Any]? {
        guard let a = text.firstIndex(of: "{"), let b = text.lastIndex(of: "}"), a < b else { return nil }
        let slice = String(text[a...b])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func intValue(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let d = v as? Double { return Int(d) }
        if let s = v as? String { return Int(s.filter { $0.isNumber }) }
        return nil
    }

    private static func parseTime(_ s: String, on day: Date) -> Date? {
        let parts = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "：", with: ":").split(separator: ":")
        guard parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1].prefix(2)),
              (0...23).contains(h), (0...59).contains(m) else { return nil }
        return cal.startOfDay(for: day).addingTimeInterval(Double(h * 60 + m) * 60)
    }

    static func parsePlan(_ content: String, input: Input, slots: [Interval],
                          idMap: [String: UUID], tasks: [TaskItem]) throws -> AIPlan {
        guard let obj = extractJSONObject(content) else {
            throw AIPlanError(String(localized: "AI 的回复格式不对，请点「重新生成」再试一次。"))
        }
        let summary = (obj["summary"] as? String) ?? ""
        let tips = (obj["tips"] as? [Any])?.compactMap { $0 as? String } ?? []
        let raw = (obj["blocks"] as? [[String: Any]]) ?? []
        let validIDs = Set(tasks.map(\.id))
        let titleByID = Dictionary(uniqueKeysWithValues: tasks.map { ($0.id, $0.title) })

        // 先解析，再按开始时间逐个放进空档
        var parsed: [AIPlanBlock] = []
        var usedTasks = Set<UUID>()
        for b in raw {
            guard let startText = b["start"] as? String, let start = parseTime(startText, on: input.day) else { continue }
            var minutes = intValue(b["minutes"]) ?? 30
            minutes = max(15, min(8 * 60, Int((Double(minutes) / 15).rounded()) * 15))
            var taskID: UUID? = nil
            let rawID = ((b["taskId"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            if !rawID.isEmpty {
                if let mapped = idMap[rawID.lowercased()] { taskID = mapped }
                else if let u = UUID(uuidString: rawID), validIDs.contains(u) { taskID = u }
            }
            if let t = taskID {
                if usedTasks.contains(t) { continue }   // 同一任务只排一次
                usedTasks.insert(t)
            }
            var title = ((b["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if let t = taskID, let real = titleByID[t] { title = real }
            guard !title.isEmpty else { continue }
            var kind = ((b["kind"] as? String) ?? "").lowercased()
            if taskID != nil { kind = "task" } else if !["habit", "break", "new"].contains(kind) { kind = "new" }
            parsed.append(AIPlanBlock(taskID: taskID, title: title, start: floor15(start), minutes: minutes,
                                      reason: (b["reason"] as? String) ?? "", kind: kind))
        }
        parsed.sort { $0.start < $1.start }

        var free = slots
        var accepted: [AIPlanBlock] = []
        var dropped = 0
        for var block in parsed {
            if let placed = place(block, in: &free) {
                block.adjusted = placed != block.start
                block.start = placed
                accepted.append(block)
            } else {
                dropped += 1
            }
        }
        accepted.sort { $0.start < $1.start }
        return AIPlan(summary: summary, blocks: accepted, tips: tips, droppedCount: dropped)
    }

    /// 把块放进空档：原时间放得下就用原时间；否则挪到原时间之后最近的空档，再不行就挪到最早的空档。放下后从空档里扣掉。
    private static func place(_ b: AIPlanBlock, in free: inout [Interval]) -> Date? {
        let len = Double(b.minutes) * 60
        func take(_ i: Int, at start: Date) -> Date {
            let slot = free[i]
            let end = start.addingTimeInterval(len)
            var replacement: [Interval] = []
            if start.timeIntervalSince(slot.start) >= 15 * 60 { replacement.append(Interval(start: slot.start, end: start)) }
            if slot.end.timeIntervalSince(end) >= 15 * 60 { replacement.append(Interval(start: end, end: slot.end)) }
            free.replaceSubrange(i...i, with: replacement)
            return start
        }
        if let i = free.firstIndex(where: { $0.start <= b.start && b.start.addingTimeInterval(len) <= $0.end }) {
            return take(i, at: b.start)
        }
        for i in free.indices where free[i].end > b.start {
            let s = ceil15(max(free[i].start, b.start))
            if s.addingTimeInterval(len) <= free[i].end { return take(i, at: s) }
        }
        if let i = free.firstIndex(where: { $0.end.timeIntervalSince($0.start) >= len }) {
            return take(i, at: free[i].start)
        }
        return nil
    }
}
