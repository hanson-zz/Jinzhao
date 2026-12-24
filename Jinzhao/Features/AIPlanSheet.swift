import SwiftUI

extension Notification.Name {
    /// ⌘K「AI 规划今天」→ 今天页打开 AI 规划面板（object 为 "today" 时先切回今天）
    static let jinzhaoOpenAIPlan = Notification.Name("jinzhao.openAIPlan")
}

/// 「AI 规划今天」面板：一句话补充 → 生成规划 → 预览勾选 → 应用到日历视图（写入任务的时间块）
struct AIPlanSheet: View {
    /// 要规划的那一天
    let day: Date

    @EnvironmentObject private var store: DataStore
    @EnvironmentObject private var calendar: CalendarService
    @Environment(\.dismiss) private var dismiss

    @State private var note = ""
    @State private var loading = false
    @State private var plan: AIPlan?
    @State private var errorText: String?
    @State private var selected: Set<UUID> = []
    @State private var working: Task<Void, Never>?
    @State private var configured = AISettings.isConfigured
    @State private var showSetup = false
    @State private var askCreate = false

    private var cal: Calendar { Calendar(identifier: .gregorian) }

    private var dayTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        let base = f.string(from: day)
        if cal.isDateInToday(day) { return String(localized: "今天") + " · " + base }
        if cal.isDateInTomorrow(day) { return String(localized: "明天") + " · " + base }
        return base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceM) {
            header
            if configured && !showSetup {
                inputArea
                ScrollView { resultArea.frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: .infinity)
            } else {
                ScrollView { setupArea.frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .padding(JZ.spaceL)
        .frame(minWidth: 540, idealWidth: 580, minHeight: 540, idealHeight: 640)
        .onDisappear { working?.cancel() }
        .confirmationDialog(newItemsQuestion, isPresented: $askCreate) {
            Button("创建并排期") { commit(createNew: true) }
            Button("只应用已有任务") { commit(createNew: false) }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: 头部

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(JZ.accent)
                    .font(.system(size: 17, weight: .medium))
                Text("AI 规划").font(.jzTitle)
                Text(verbatim: dayTitle).font(.jzBody).foregroundStyle(.secondary)
                Spacer()
                if configured && !showSetup {
                    Button {
                        showSetup = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("AI 服务商设置")
                }
            }
            HStack(spacing: 4) {
                Image(systemName: "lock.shield").font(.jzCaption)
                Text("数据只会发给你选择的 AI 服务商")
                if configured {
                    Text(verbatim: "（\(AISettings.provider.name) · \(AISettings.model(for: AISettings.provider))）")
                }
            }
            .font(.jzCaption).foregroundStyle(.secondary)
        }
    }

    // MARK: 首次引导 / 设置

    private var setupArea: some View {
        VStack(alignment: .leading, spacing: JZ.spaceM) {
            if !configured {
                VStack(alignment: .leading, spacing: 6) {
                    Text("先连上你自己的 AI 服务商").font(.jzSection)
                    Text("选一家服务商，粘贴在它后台申请的 API Key 即可。Key 只保存在这台 Mac 的钥匙串里；规划时今朝把当天的任务、日程和习惯直接发给这家服务商，不经过今朝的服务器。")
                        .font(.jzBody).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(JZ.spaceM)
                .background(JZ.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: JZ.radiusM, style: .continuous))
            }
            AISettingsSection()
                .padding(JZ.spaceM)
                .background(JZ.innerFill, in: RoundedRectangle(cornerRadius: JZ.radiusM, style: .continuous))
        }
    }

    // MARK: 输入

    private var inputArea: some View {
        HStack(alignment: .top, spacing: 8) {
            TextField("补充一句（可选），如：下午想留给设计稿", text: $note, axis: .vertical)
                .textFieldStyle(.plain)
                .lineLimit(1...3)
                .padding(10)
                .background(JZ.controlFill, in: RoundedRectangle(cornerRadius: JZ.radiusS, style: .continuous))
                .onSubmit { generate() }
                .disabled(loading)
        }
    }

    // MARK: 结果

    @ViewBuilder
    private var resultArea: some View {
        VStack(alignment: .leading, spacing: JZ.spaceS) {
            if loading {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("正在规划…（最多 30 秒）").font(.jzBody).foregroundStyle(.secondary)
                }
                .padding(.vertical, JZ.spaceL)
                .frame(maxWidth: .infinity)
            }
            if let errorText {
                Label {
                    Text(verbatim: errorText).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.jzBody).foregroundStyle(JZ.danger)
                .padding(JZ.spaceS)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(JZ.danger.opacity(0.08), in: RoundedRectangle(cornerRadius: JZ.radiusS, style: .continuous))
            }
            if let plan, !loading {
                planView(plan)
            } else if plan == nil && !loading && errorText == nil {
                emptyHint
            }
        }
    }

    private var emptyHint: some View {
        let count = AIPlanner.candidateTasks(from: store.tasks, day: day).count
        let events = calendar.events(on: day).count
        return VStack(alignment: .leading, spacing: 6) {
            Text("AI 会参考 \(count) 项未完成任务、\(events) 个日程和你的习惯，把任务排进工作时间里的空档。")
                .font(.jzBody).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("生成后可以逐条勾选，再应用到日历视图。")
                .font(.jzCaption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, JZ.spaceS)
    }

    @ViewBuilder
    private func planView(_ plan: AIPlan) -> some View {
        if !plan.summary.isEmpty {
            Text(verbatim: plan.summary)
                .font(.jzBody.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        if plan.blocks.isEmpty {
            Text("这一天没有能安排的空档或任务。可以调整工作时间，或换一句补充说明再试。")
                .font(.jzBody).foregroundStyle(.secondary)
        } else {
            VStack(spacing: 2) {
                ForEach(plan.blocks) { block in
                    blockRow(block)
                }
            }
            .padding(6)
            .background(JZ.innerFill, in: RoundedRectangle(cornerRadius: JZ.radiusM, style: .continuous))
        }
        if plan.droppedCount > 0 {
            Text("有 \(plan.droppedCount) 条建议和已有日程冲突、放不进空档，已略去。")
                .font(.jzCaption).foregroundStyle(.secondary)
        }
        if !plan.tips.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("建议").font(.jzCaption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(Array(plan.tips.enumerated()), id: \.offset) { _, tip in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "·").foregroundStyle(JZ.accent)
                        Text(verbatim: tip).font(.jzBody).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.top, 4)
        }
    }

    private func blockRow(_ block: AIPlanBlock) -> some View {
        let on = selected.contains(block.id)
        return Button {
            if on { selected.remove(block.id) } else { selected.insert(block.id) }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(on ? JZ.accent : .secondary)
                    .font(.system(size: 15))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: AISettingsSection.hm(minutesOfDay(block.start)))
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    Text(verbatim: "\(block.minutes) min")
                        .font(.jzCaption).foregroundStyle(.secondary)
                }
                .frame(width: 52, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(verbatim: block.title).font(.jzBody).lineLimit(2)
                        kindTag(block)
                        if block.adjusted {
                            Text("已避开冲突").font(.jzCaption).foregroundStyle(JZ.warm)
                        }
                    }
                    if !block.reason.isEmpty {
                        Text(verbatim: block.reason).font(.jzCaption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverHighlight()
    }

    @ViewBuilder
    private func kindTag(_ block: AIPlanBlock) -> some View {
        switch block.kind {
        case "habit": CapsuleTag(text: String(localized: "习惯"), color: Color.teal)
        case "break": CapsuleTag(text: String(localized: "休息"), color: Color.green)
        case "new": CapsuleTag(text: String(localized: "新任务"), color: Color.purple)
        default: EmptyView()
        }
    }

    private func minutesOfDay(_ d: Date) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: d)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    // MARK: 底部按钮

    private var footer: some View {
        HStack(spacing: 8) {
            Button("取消") {
                working?.cancel()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
            .glassButton()
            Spacer()
            if !configured || showSetup {
                Button(configured ? "完成设置" : "设置好了") {
                    configured = AISettings.isConfigured
                    if configured { showSetup = false }
                }
                .glassButton(prominent: true)
            } else if plan == nil {
                Button {
                    generate()
                } label: {
                    Label("生成规划", systemImage: "sparkles")
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(loading)
            } else {
                Button {
                    generate()
                } label: {
                    Label("重新生成", systemImage: "arrow.clockwise")
                }
                .glassButton()
                .disabled(loading)
                Button {
                    apply()
                } label: {
                    Label("应用到日历视图", systemImage: "calendar.badge.checkmark")
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(loading || selectedBlocks.isEmpty)
            }
        }
    }

    // MARK: 动作

    private var selectedBlocks: [AIPlanBlock] {
        (plan?.blocks ?? []).filter { selected.contains($0.id) }
    }

    private var newItemsCount: Int { selectedBlocks.filter { $0.taskID == nil }.count }

    private var newItemsQuestion: String {
        String(localized: "有 \(newItemsCount) 条不是已有任务，要作为新任务创建并排期吗？")
    }

    private func generate() {
        guard !loading else { return }
        configured = AISettings.isConfigured
        guard configured else { showSetup = false; return }
        working?.cancel()
        errorText = nil
        loading = true
        let input = AIPlanner.Input(day: day,
                                    tasks: store.tasks,
                                    events: calendar.events(on: day),
                                    habits: store.habits,
                                    note: note,
                                    workStart: AISettings.workStart,
                                    workEnd: AISettings.workEnd)
        working = Task {
            do {
                let result = try await AIPlanner.generate(input)
                if Task.isCancelled { return }
                plan = result
                selected = Set(result.blocks.filter { $0.taskID != nil }.map(\.id))
            } catch {
                if Task.isCancelled { return }
                errorText = error.localizedDescription
            }
            loading = false
        }
    }

    private func apply() {
        guard !selectedBlocks.isEmpty else { return }
        if newItemsCount > 0 {
            askCreate = true
        } else {
            commit(createNew: false)
        }
    }

    private func commit(createNew: Bool) {
        for block in selectedBlocks {
            if let id = block.taskID {
                guard store.tasks.contains(where: { $0.id == id && !$0.isDone }) else { continue }
                store.schedule(taskID: id, at: block.start, minutes: block.minutes)
            } else if createNew {
                let title = block.title.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { continue }
                store.addTask(title: title)
                if let created = store.tasks.last, created.title == title {
                    store.schedule(taskID: created.id, at: block.start, minutes: block.minutes)
                }
            }
        }
        dismiss()
    }
}
