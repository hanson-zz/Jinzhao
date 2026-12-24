import SwiftUI
import AppKit

/// 三栏外壳（照效果图）：左导航（渐变玻璃）｜ 中「今天」｜ 右常驻收件箱栏
struct ShellView: View {
    let today: Date
    @State private var selection: Section = .today
    @State private var searchText = ""
    /// 今天页正在看的日子（nil = 今天）；日期条和右栏小日历共用
    @State private var focusDay: Date?
    @AppStorage(AppearanceSetting.storageKey) private var appearanceRaw: String = AppearanceSetting.system.rawValue
    @State private var showAbout = false
    @State private var showSettings = false
    @Environment(\.openWindow) private var openWindow
    @FocusState private var searchFocused: Bool
    @EnvironmentObject private var store: DataStore

    enum Section: String, CaseIterable {
        case today = "今天"
        case upcoming = "即将到来"
        case calendar = "日历"
        case notes = "笔记"
        case tasks = "任务"
        case habits = "习惯"
        case inbox = "收件箱"

        var symbol: String {
            switch self {
            case .today: return "sun.max"
            case .upcoming: return "arrow.right"
            case .calendar: return "calendar"
            case .notes: return "doc.text"
            case .tasks: return "checklist"
            case .habits: return "repeat"
            case .inbox: return "tray"
            }
        }
    }

    var body: some View {
        HStack(spacing: JZ.spaceS) {
            SidebarView(selection: $selection)
                .frame(width: 208)
                .layoutPriority(2) // 两侧栏定宽优先保住
            center
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(0) // 窗口拉窄时只有中间栏变窄，右栏不溢出
                .transition(.opacity)
            InboxRailView(today: today, focusDay: $focusDay) { selection = .today }
                .frame(width: 272)
                .layoutPriority(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(10) // 统一较窄的分栏间距，避免中栏像独立浮窗
        .background(WindowBackdrop())
        .animation(.easeInOut(duration: 0.18), value: selection)
        .onAppear {
            JZGlobalHotkey.shared.install()
            AppearanceManager.shared.start()
        }
        .toolbar {
            // 搜索框挪到工具栏（原在侧边栏里）
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("搜索或新建", text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .frame(width: 170)
                        .onSubmit {
                            // 工具栏搜索：回车打开快速启动器并带上关键词
                            UserDefaults.standard.set(searchText, forKey: "jinzhao.launcherSeed")
                            searchText = ""
                            openWindow(id: "quick-launcher")
                        }
                    Text("⌘K").font(.jzCaption).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(JZ.controlFill, in: Capsule())
            }
            ToolbarItem(placement: .automatic) {
                Button {
                    openWindow(id: "today-floating")
                } label: {
                    Label("今日浮窗", systemImage: "rectangle.on.rectangle")
                }
                .help("打开独立今日浮窗")
            }
            // 新建按钮挪到工具栏：玻璃样式，不抢日期条「今天」的蓝色焦点
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("新建任务") { NotificationCenter.default.post(name: .jinzhaoNewTask, object: nil) }
                    Button("新建日程") { NotificationCenter.default.post(name: .jinzhaoNewEvent, object: nil) }
                    Button("新建笔记") { NotificationCenter.default.post(name: .jinzhaoNewNote, object: nil) }
                    Button("随手记到收件箱") { NotificationCenter.default.post(name: .jinzhaoQuickCapture, object: nil) }
                } label: {
                    Label("新建", systemImage: "plus")
                }
                .glassButton()
            }
        }
        .preferredColorScheme((AppearanceSetting(rawValue: appearanceRaw) ?? .system).colorScheme)
        .tint(JZ.accent)
        // 菜单栏命令接线（命令在 JinzhaoApp 的 .commands 里定义）
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoSwitchSection)) { note in
            if let name = note.object as? String, let s = Section(rawValue: name) { selection = s }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoNewTask)) { _ in
            selection = .tasks
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(name: .jinzhaoFocusTaskField, object: nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoNewEvent)) { _ in
            selection = .calendar
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NotificationCenter.default.post(name: .jinzhaoOpenNewEvent, object: nil)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoNewNote)) { _ in
            let id = store.addNote()
            selection = .notes
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                NotificationCenter.default.post(name: .jinzhaoOpenNote, object: id)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoOpenNote)) { _ in
            if selection != .notes { selection = .notes }
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoQuickLaunch)) { _ in
            openWindow(id: "quick-launcher")
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoShowFloatingToday)) { _ in
            openWindow(id: "today-floating")
        }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoShowAbout)) { _ in showAbout = true }
        .onReceive(NotificationCenter.default.publisher(for: .jinzhaoShowSettings)) { _ in showSettings = true }
        .sheet(isPresented: $showAbout) { AboutView() }
        .sheet(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private var center: some View {
        switch selection {
        case .today:
            TodayView(today: today, selectedDay: $focusDay)
        case .upcoming:
            UpcomingView()
        case .calendar:
            CalendarView()
        case .tasks:
            TasksView()
        case .notes:
            NotesView()
        case .habits:
            HabitsView()
        case .inbox:
            InboxPageView(selection: $selection)
        }
    }
}

/// 窗口底色：系统窗口底（自定义渐变已删除，浅/深由系统适配）
struct WindowBackdrop: View {
    var body: some View {
        JZ.windowBg.ignoresSafeArea()
    }
}

/// 玻璃容器（只给悬浮层级用：侧栏、右栏这类窗口铬件）：
/// macOS 26 用原生液态玻璃；系统开了「降低透明度」时自动变实底
struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = JZ.radiusL
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder var content: Content

    @ViewBuilder var body: some View {
        if reduceTransparency {
            content
                .background(JZ.cardBg, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else if #available(macOS 26.0, *) {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            content
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(JZ.separator, lineWidth: 1)
                )
        }
    }
}

/// 主内容使用低层级的原生面板：与左右侧栏对齐，而非漂浮在窗口上的白板。
/// 不叠加投影，保持浅色/深色与「降低透明度」辅助功能的可读性。
struct SolidCard<Content: View>: View {
    var cornerRadius: CGFloat = JZ.radiusL
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(JZ.windowBg, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(JZ.separator.opacity(0.38), lineWidth: 0.5)
            }
    }
}

/// 关于今朝（菜单栏「今朝 → 关于今朝」）：图标 / 版本 / 宣传语 / holiday-cn MIT 致谢
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    /// 版本号读 Info.plist（打包时写入），不在代码里写死
    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
    }

    var body: some View {
        VStack(spacing: JZ.spaceS) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
            Text("今朝").font(.jzTitle)
            Text("版本 \(appVersion) · 公测版").font(.jzCaption).foregroundStyle(.secondary)
            Text("把今天，过得井井有条。").font(.jzBody).padding(.top, 4)
            Divider().padding(.vertical, 6)
            Text("节假日数据来自 NateScarlet/holiday-cn，MIT 许可，随应用内置并可自动更新。你的数据只保存在本机，不上传。")
                .font(.jzCaption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("好") { dismiss() }
                .glassButton(prominent: true)
                .keyboardShortcut(.defaultAction)
                .padding(.top, 6)
        }
        .padding(JZ.spaceL)
        .frame(width: 340)
    }
}

/// 设置（菜单栏「今朝 → 设置…」⌘,）：分页 —— 通用 / 任务同步 / 数据与备份 / AI 规划 / 更新
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tab = "general"

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置").font(.jzTitle)
                Spacer()
                Button("完成") { dismiss() }
                    .glassButton(prominent: true)
                    .keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .top], JZ.spaceL)
            .padding(.bottom, JZ.spaceS)
            Picker("", selection: $tab) {
                Text("通用").tag("general")
                Text("任务同步").tag("sync")
                Text("数据与备份").tag("data")
                Text("AI 规划").tag("ai")
                Text("更新").tag("update")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, JZ.spaceL)
            Divider().padding(.top, JZ.spaceS)
            ScrollView {
                VStack(alignment: .leading, spacing: JZ.spaceM) {
                    switch tab {
                    case "sync": TaskSyncSettingsSection()
                    case "data": DataSettingsSection()
                    case "ai": AISettingsSection()
                    case "update": UpdateSettingsSection()
                    default: GeneralSettingsSection()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(JZ.spaceL)
            }
        }
        .frame(width: 560, height: 560)
    }
}

/// 设置 · 通用：外观、语言
struct GeneralSettingsSection: View {
    @AppStorage(AppearanceSetting.storageKey) private var appearanceRaw: String = AppearanceSetting.system.rawValue
    @AppStorage(LanguageSetting.storageKey) private var languageRaw = LanguageSetting.system.rawValue
    @State private var showRestart = false

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceM) {
            HStack {
                Text("外观").font(.jzBody)
                Spacer()
                Picker("", selection: $appearanceRaw) {
                    ForEach(AppearanceSetting.allCases, id: \.self) { s in
                        Text(LocalizedStringKey(s.rawValue)).tag(s.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 250)
            }
            Text("图标会跟着外观一起切换：浅色是睁眼的朝朝，深色是闭眼的朝朝。")
                .font(.jzCaption).foregroundStyle(.secondary)
            HStack {
                Text("语言").font(.jzBody)
                Spacer()
                Picker("", selection: Binding(get: { languageRaw }, set: { v in
                    guard v != languageRaw else { return }
                    languageRaw = v
                    (LanguageSetting(rawValue: v) ?? .system).applyForNextLaunch()
                    showRestart = true
                })) {
                    ForEach(LanguageSetting.allCases, id: \.self) { l in
                        Text(LocalizedStringKey(l.rawValue)).tag(l.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 250)
            }
            if showRestart {
                HStack {
                    Text("重启今朝后生效").font(.jzCaption).foregroundStyle(JZ.warm)
                    Spacer()
                    Button("立即重启") { LanguageSetting.relaunch() }.glassButton().controlSize(.small)
                }
            }
        }
    }
}

/// 设置 · 任务同步（苹果日历）
struct TaskSyncSettingsSection: View {
    @AppStorage("jinzhao.taskCalendarSyncMode") private var taskCalendarSyncMode = "manual"
    @EnvironmentObject private var calendar: CalendarService

    var body: some View {
        VStack(alignment: .leading, spacing: JZ.spaceM) {
            Text("任务同步").font(.jzSection)
            HStack {
                Text("同步目标").font(.jzBody)
                Spacer()
                Label("苹果日历", systemImage: "calendar")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Text("同步方式").font(.jzBody)
                Spacer()
                Picker("同步方式", selection: $taskCalendarSyncMode) {
                    Text("手动同步").tag("manual")
                    Text("关闭").tag("off")
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
            HStack {
                Text(calendar.authState == .authorized ? "日历访问已授权" : "日历尚未获得完整授权")
                    .font(.jzCaption)
                    .foregroundStyle(.secondary)
                Spacer()
                if calendar.authState == .notDetermined {
                    Button("连接苹果日历") {
                        Task { await calendar.requestAccess() }
                    }
                    .glassButton()
                } else if calendar.authState != .authorized {
                    Button("日历权限设置") { calendar.openPrivacySettings() }
                        .glassButton()
                }
            }
            Text("在「任务」页为任务设置截止日期后，点击任务右侧的日历按钮才会写入苹果日历。每项任务关联同一个日程；完成或删除今朝任务不会自动删除日历事件。")
                .font(.jzCaption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
