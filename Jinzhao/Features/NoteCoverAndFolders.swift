import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 笔记文件夹（UserDefaults 只存文件夹名列表，笔记里的 folder 才是归属）

enum NoteFolders {
    static let defaultsKey = "jinzhao.noteFolders"

    static func loadSaved() -> [String] {
        UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
    }

    static func save(_ list: [String]) {
        UserDefaults.standard.set(list, forKey: defaultsKey)
    }

    /// 文件夹列表：先按保存的顺序，再补上笔记里出现、但列表里还没有的（按名字排序）
    static func all(saved: [String], notes: [NoteItem]) -> [String] {
        var out: [String] = []
        for f in saved where !f.isEmpty && !out.contains(f) { out.append(f) }
        let extra = Set(notes.compactMap { n -> String? in
            guard let f = n.folder, !f.isEmpty else { return nil }
            return f
        }).subtracting(out)
        out.append(contentsOf: extra.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        return out
    }
}

// MARK: - 封面预设色（温和的朝朝系渐变）

struct NoteCoverPreset: Identifiable {
    let id: String
    let label: String
    let from: Color
    let to: Color
    var gradient: LinearGradient {
        LinearGradient(colors: [from, to], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

enum NoteCoverPalette {
    static let presets: [NoteCoverPreset] = [
        NoteCoverPreset(id: "dawn", label: "朝霞",
                        from: Color(red: 1.00, green: 0.82, blue: 0.64), to: Color(red: 0.97, green: 0.62, blue: 0.50)),
        NoteCoverPreset(id: "apricot", label: "杏子",
                        from: Color(red: 1.00, green: 0.91, blue: 0.72), to: Color(red: 0.98, green: 0.74, blue: 0.46)),
        NoteCoverPreset(id: "sage", label: "青苔",
                        from: Color(red: 0.84, green: 0.92, blue: 0.80), to: Color(red: 0.62, green: 0.78, blue: 0.66)),
        NoteCoverPreset(id: "mist", label: "晴空",
                        from: Color(red: 0.82, green: 0.90, blue: 0.98), to: Color(red: 0.62, green: 0.74, blue: 0.92)),
        NoteCoverPreset(id: "lavender", label: "薰衣草",
                        from: Color(red: 0.90, green: 0.86, blue: 0.98), to: Color(red: 0.74, green: 0.68, blue: 0.91)),
        NoteCoverPreset(id: "sand", label: "暖沙",
                        from: Color(red: 0.96, green: 0.93, blue: 0.87), to: Color(red: 0.85, green: 0.79, blue: 0.70)),
    ]

    static func preset(_ name: String?) -> NoteCoverPreset? {
        guard let name else { return nil }
        return presets.first { $0.id == name }
    }
}

// MARK: - 封面图片（复用笔记图片目录 NoteImageStore）

enum NoteCoverStore {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(_ name: String) -> NSImage? {
        if let img = cache.object(forKey: name as NSString) { return img }
        guard let img = NSImage(contentsOf: NoteImageStore.url(name)) else { return nil }
        cache.setObject(img, forKey: name as NSString)
        return img
    }

    /// 选一张图片，复制进笔记图片目录，返回文件名
    @MainActor static func pickImage() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "设为封面")
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        return NoteImageStore.importImage(from: url)
    }
}

extension NoteItem {
    var hasCover: Bool {
        (coverImageFile.map { !$0.isEmpty } ?? false) || NoteCoverPalette.preset(coverColor) != nil
    }
    var emojiText: String? {
        guard let e = emoji?.trimmingCharacters(in: .whitespaces), !e.isEmpty else { return nil }
        return e
    }
}

/// 封面画面：图片优先，其次预设色；什么都没有时为空
struct NoteCoverFill: View {
    let note: NoteItem

    var body: some View {
        if let name = note.coverImageFile, !name.isEmpty, let img = NoteCoverStore.image(name) {
            Color.clear.overlay {
                Image(nsImage: img).resizable().scaledToFill()
            }
            .clipped()
        } else if note.coverImageFile != nil && !(note.coverImageFile ?? "").isEmpty {
            // 图片文件丢了：灰底占位
            JZ.controlFill.overlay {
                Image(systemName: "photo.badge.exclamationmark").foregroundStyle(.secondary)
            }
        } else if let p = NoteCoverPalette.preset(note.coverColor) {
            Rectangle().fill(p.gradient)
        } else {
            Color.clear
        }
    }
}

// MARK: - 编辑器顶部：封面 + 图标

struct NoteCoverHeader: View {
    let noteID: UUID
    /// 鼠标是否停在标题区域：没有封面/图标时，悬停才显示「添加封面」「添加图标」
    var hovering: Bool
    @EnvironmentObject private var store: DataStore
    @State private var coverHover = false
    @State private var showCoverPicker = false
    @State private var showEmojiPicker = false

    static let coverHeight: CGFloat = 140

    private var note: NoteItem? { store.notes.first { $0.id == noteID } }

    var body: some View {
        if let note {
            VStack(alignment: .leading, spacing: 6) {
                if note.hasCover {
                    NoteCoverFill(note: note)
                        .frame(height: Self.coverHeight)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: JZ.radiusL, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: JZ.radiusL, style: .continuous)
                                .strokeBorder(JZ.separator.opacity(0.35), lineWidth: 0.5)
                        }
                        .overlay(alignment: .bottomTrailing) {
                            HStack(spacing: 6) {
                                coverButton(title: "更换封面", symbol: "photo.on.rectangle")
                                Button { removeCover() } label: {
                                    pill("移除封面", symbol: "xmark")
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(10)
                            .opacity(coverHover ? 1 : 0)
                        }
                        .onHover { coverHover = $0 }
                        .animation(.easeOut(duration: 0.15), value: coverHover)
                }
                if let e = note.emojiText {
                    Button { showEmojiPicker = true } label: {
                        Text(verbatim: e).font(.system(size: 46))
                            .frame(width: 64, height: 64)
                            .background(note.hasCover ? JZ.windowBg : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("更换图标")
                    .popover(isPresented: $showEmojiPicker, arrowEdge: .bottom) { emojiPopover(current: e) }
                    .padding(.top, note.hasCover ? -40 : 0)
                    .padding(.leading, 8)
                }
                if !note.hasCover || note.emojiText == nil {
                    HStack(spacing: 6) {
                        if note.emojiText == nil {
                            Button { showEmojiPicker = true } label: {
                                ghost("添加图标", symbol: "face.smiling")
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showEmojiPicker, arrowEdge: .bottom) { emojiPopover(current: nil) }
                        }
                        if !note.hasCover {
                            Button { showCoverPicker = true } label: {
                                ghost("添加封面", symbol: "photo")
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: $showCoverPicker, arrowEdge: .bottom) { coverPopover(note) }
                        }
                    }
                    .opacity(hovering || showCoverPicker || showEmojiPicker ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: hovering)
                }
            }
        }
    }

    // MARK: 小部件

    private func ghost(_ title: String, symbol: String) -> some View {
        Label(LocalizedStringKey(title), systemImage: symbol)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(JZ.controlFill, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }

    private func pill(_ title: String, symbol: String) -> some View {
        Label(LocalizedStringKey(title), systemImage: symbol)
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
            .contentShape(Capsule())
    }

    private func coverButton(title: String, symbol: String) -> some View {
        Button { showCoverPicker = true } label: { pill(title, symbol: symbol) }
            .buttonStyle(.plain)
            .popover(isPresented: $showCoverPicker, arrowEdge: .bottom) {
                if let note { coverPopover(note) }
            }
    }

    private func coverPopover(_ note: NoteItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("封面").font(.jzSection)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(78), spacing: 10), count: 3), spacing: 10) {
                ForEach(NoteCoverPalette.presets) { p in
                    let on = note.coverImageFile == nil && note.coverColor == p.id
                    Button { setColor(p.id) } label: {
                        VStack(spacing: 4) {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(p.gradient)
                                .frame(width: 78, height: 42)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(on ? JZ.accent : JZ.separator.opacity(0.4), lineWidth: on ? 2 : 0.5)
                                }
                            Text(LocalizedStringKey(p.label)).font(.jzCaption).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Divider()
            HStack {
                Button("从图片选择…") { pickImage() }
                    .glassButton().controlSize(.small)
                Spacer()
                if note.hasCover {
                    Button("移除封面", role: .destructive) { removeCover() }
                        .glassButton().controlSize(.small)
                }
            }
        }
        .padding(16)
        .frame(width: 290)
    }

    private func emojiPopover(current: String?) -> some View {
        NoteEmojiPicker(current: current) { picked in
            store.updateNote(noteID) { $0.emoji = picked }
            showEmojiPicker = false
        }
    }

    // MARK: 动作

    private func setColor(_ name: String) {
        store.updateNote(noteID) { $0.coverColor = name; $0.coverImageFile = nil }
        showCoverPicker = false
    }

    private func removeCover() {
        store.updateNote(noteID) { $0.coverColor = nil; $0.coverImageFile = nil }
        showCoverPicker = false
    }

    private func pickImage() {
        showCoverPicker = false
        // 等浮层收起再弹文件面板
        Task { @MainActor in
            guard let name = NoteCoverStore.pickImage() else { return }
            store.updateNote(noteID) { $0.coverImageFile = name; $0.coverColor = nil }
        }
    }
}

// MARK: - 图标选择浮层

struct NoteEmojiPicker: View {
    let current: String?
    let onPick: (String?) -> Void

    static let emojis: [String] = [
        "📝", "📌", "💡", "✅", "📅", "🎯",
        "📚", "🍞", "🧁", "🎂", "☕️", "🌅",
        "🌱", "🌸", "🔥", "⭐️", "❤️", "🎨",
        "💼", "🧾", "🚗", "✈️", "🏠", "🎵",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("图标").font(.jzSection)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 6), spacing: 4) {
                ForEach(Self.emojis, id: \.self) { e in
                    Button { onPick(e) } label: {
                        Text(verbatim: e).font(.system(size: 22))
                            .frame(width: 34, height: 34)
                            .background(current == e ? JZ.accent.opacity(0.16) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .hoverHighlight()
                }
            }
            if current != nil {
                Divider()
                Button("移除图标", role: .destructive) { onPick(nil) }
                    .glassButton().controlSize(.small)
            }
        }
        .padding(14)
    }
}
