import SwiftUI

/// 设置页「AI 规划」分区：服务商、Base URL、模型、API Key（钥匙串）、测试连接、工作时间。
/// 由外壳的 SettingsView 统一接入；也会嵌在 AI 规划面板里做首次引导。
struct AISettingsSection: View {
    @AppStorage(AISettings.providerKey) private var providerID = "deepseek"
    @AppStorage(AISettings.customBaseURLKey) private var customBaseURL = ""
    @AppStorage(AISettings.workStartKey) private var workStart = AISettings.defaultWorkStart
    @AppStorage(AISettings.workEndKey) private var workEnd = AISettings.defaultWorkEnd

    @State private var modelText = ""
    @State private var keyInput = ""
    @State private var hasKey = false
    @State private var keyNotice: String?
    @State private var testing = false
    @State private var testOK = false
    @State private var testText: String?

    private var provider: AIProvider { AIProvider.byID(providerID) }

    /// 工作时间可选项：5:00–23:30，每 30 分钟一档
    private let timeOptions: [Int] = Array(stride(from: 5 * 60, through: 23 * 60 + 30, by: 30))

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceS) {
            Text("AI 规划").font(.jzSection)
            Text("使用你自己的 API Key。数据只会从这台 Mac 直接发给你选择的 AI 服务商，今朝不经过任何服务器。")
                .font(.jzCaption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            row("服务商") {
                Picker("", selection: $providerID) {
                    ForEach(AIProvider.all) { p in
                        Text(LocalizedStringKey(p.name)).tag(p.id)
                    }
                }
                .labelsHidden()
                .frame(width: 220)
            }

            row("Base URL") {
                if provider.isCustom {
                    TextField("https://…/v1", text: $customBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 300)
                } else {
                    Text(verbatim: provider.baseURL)
                        .font(.jzCaption).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: 300, alignment: .trailing)
                }
            }

            row("模型") {
                TextField(provider.model.isEmpty ? String(localized: "模型名") : provider.model, text: $modelText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }

            row("API Key") {
                if hasKey {
                    HStack(spacing: 8) {
                        Label("已保存在钥匙串", systemImage: "checkmark.seal.fill")
                            .font(.callout).foregroundStyle(JZ.success)
                        Button("删除") { deleteKey() }
                            .glassButton().controlSize(.small)
                    }
                } else {
                    HStack(spacing: 8) {
                        SecureField("粘贴 API Key", text: $keyInput)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 220)
                            .onSubmit { saveKey() }
                        Button("保存") { saveKey() }
                            .glassButton(prominent: true).controlSize(.small)
                            .disabled(keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            if let keyNotice {
                Text(keyNotice).font(.jzCaption).foregroundStyle(JZ.danger)
            }
            if let page = provider.keyPageURL, let url = URL(string: page) {
                HStack {
                    Spacer()
                    Link(destination: url) {
                        Label("去 \(provider.localizedName) 申请 API Key", systemImage: "arrow.up.right.square")
                            .font(.jzCaption)
                    }
                }
            }

            HStack(spacing: 8) {
                Button {
                    runTest()
                } label: {
                    if testing {
                        HStack(spacing: 6) { ProgressView().controlSize(.small); Text("测试中…") }
                    } else {
                        Label("测试连接", systemImage: "bolt.horizontal")
                    }
                }
                .glassButton().controlSize(.small)
                .disabled(testing || !hasKey)
                if let testText {
                    Text(testText)
                        .font(.jzCaption)
                        .foregroundStyle(testOK ? JZ.success : JZ.danger)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            row("工作时间") {
                HStack(spacing: 6) {
                    Picker("", selection: $workStart) {
                        ForEach(timeOptions, id: \.self) { m in Text(verbatim: Self.hm(m)).tag(m) }
                    }
                    .labelsHidden().frame(width: 90)
                    Text("至").foregroundStyle(.secondary)
                    Picker("", selection: $workEnd) {
                        ForEach(timeOptions, id: \.self) { m in Text(verbatim: Self.hm(m)).tag(m) }
                    }
                    .labelsHidden().frame(width: 90)
                }
            }
            Text("AI 只会把任务排在工作时间内、日程之间的空档里。")
                .font(.jzCaption).foregroundStyle(.secondary)
        }
        .onAppear { reload() }
        .onChange(of: providerID) { reload() }
        .onChange(of: modelText) { saveModel() }
        .onChange(of: workStart) {
            if workEnd <= workStart { workEnd = min(workStart + 60, 23 * 60 + 30) }
        }
        .onChange(of: workEnd) {
            if workEnd <= workStart { workStart = max(workEnd - 60, 5 * 60) }
        }
    }

    @ViewBuilder
    private func row<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack {
            Text(title).font(.jzBody)
            Spacer()
            content()
        }
    }

    static func hm(_ m: Int) -> String { String(format: "%02d:%02d", m / 60, m % 60) }

    private func reload() {
        let saved = UserDefaults.standard.string(forKey: AISettings.modelKey(providerID)) ?? ""
        modelText = saved
        hasKey = AIKeychain.read(account: providerID) != nil
        keyInput = ""
        keyNotice = nil
        testText = nil
    }

    private func saveModel() {
        let t = modelText.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = AISettings.modelKey(providerID)
        if t.isEmpty || t == provider.model {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(t, forKey: key)
        }
    }

    private func saveKey() {
        let t = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if AIKeychain.save(t, account: providerID) {
            keyInput = ""
            keyNotice = nil
            hasKey = true
        } else {
            keyNotice = String(localized: "保存到钥匙串失败，请再试一次。")
        }
    }

    private func deleteKey() {
        AIKeychain.delete(account: providerID)
        hasKey = false
        testText = nil
    }

    private func runTest() {
        testing = true
        testText = nil
        let id = providerID
        Task {
            do {
                let reply = try await AIPlanner.testConnection(providerID: id)
                testOK = true
                testText = String(localized: "连接成功") + (reply.isEmpty ? "" : (L10n.isEnglish ? ": " : "：") + String(reply.prefix(30)))
            } catch {
                testOK = false
                testText = error.localizedDescription
            }
            testing = false
        }
    }
}
