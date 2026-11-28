import SwiftUI
import UniformTypeIdentifiers

struct RootTabView: View {
    var body: some View {
        TabView {
            BooksView()
                .tabItem { Label("书籍", systemImage: "books.vertical") }
            MagazinesView()
                .tabItem { Label("杂志", systemImage: "newspaper") }
            MusicView()
                .tabItem { Label("音乐", systemImage: "music.note.list") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(LibraryStyle.accent)
    }
}


private struct SettingsView: View {
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.system.rawValue

    var body: some View {
        NavigationStack {
            Form {
                Section("显示") {
                    Picker("语言", selection: $appLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(LocalizedStringKey(language.titleKey)).tag(language.rawValue)
                        }
                    }
                }
                Section("收藏管理") {
                    NavigationLink {
                        BookManagementSettingsView()
                    } label: {
                        Label("书籍管理", systemImage: "books.vertical")
                    }
                    NavigationLink {
                        MusicManagementSettingsView()
                    } label: {
                        Label("音乐管理", systemImage: "music.note.list")
                    }
                    NavigationLink {
                        MagazineManagementSettingsView()
                    } label: {
                        Label("杂志管理", systemImage: "newspaper")
                    }
                }
                Section("关于") {
                    LabeledContent("应用", value: "CollectionHub")
                    Text("管理书籍、杂志与音乐收藏")
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(LibraryStyle.background)
            .navigationTitle("设置")
        }
    }
}

private struct BookManagementSettingsView: View {
    @State private var showImporter = false
    @State private var showExporter = false
    @State private var exportDocument = CollectionArchiveDocument()
    @State private var transferMessage: String?
    @State private var importProgress: CollectionImportProgress?
    @State private var pendingImportPlan: CollectionImportPlan?
    @State private var showRebuildIndexConfirmation = false
    @State private var isRebuildingIndex = false
    @State private var indexProgress: (completed: Int, total: Int)?
    @State private var showCleanOrphanAuthorsConfirmation = false
    @State private var isCleaningOrphanAuthors = false
    @State private var pendingOrphanAuthorCount = 0
    @State private var showClearDataConfirmation = false
    @State private var isClearingData = false

    var body: some View {
        Form {
            Section("书籍数据源") {
                Button {
                    do {
                        exportDocument = try CollectionArchiveDocument(
                            archive: CollectionArchiveService.makeArchive()
                        )
                        showExporter = true
                    } catch {
                        transferMessage = "生成备份失败：\(error.localizedDescription)"
                    }
                } label: {
                    Label("导出书籍收藏", systemImage: "square.and.arrow.up")
                }
                Button {
                    showImporter = true
                } label: {
                    Label("导入书籍收藏", systemImage: "square.and.arrow.down")
                }
                .disabled(importProgress != nil)
                Text("数据源仅覆盖书籍、作者和类目维度。每次导入或导出时，由系统文件选择器决定位置。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("类目维度") {
                NavigationLink {
                    CategoryDimensionEditor()
                } label: {
                    Label("管理类目树", systemImage: "list.bullet.indent")
                }
                Text("维护一级、二级、三级类目。书籍类目使用维度 ID 关联。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("维护") {
                Button {
                    showRebuildIndexConfirmation = true
                } label: {
                    if isRebuildingIndex {
                        Label {
                            Text("正在重建书籍与作者索引…")
                        } icon: {
                            ProgressView()
                        }
                    } else {
                        Label("重建书籍与作者索引", systemImage: "arrow.clockwise")
                    }
                }
                .disabled(isRebuildingIndex || isCleaningOrphanAuthors || isClearingData || importProgress != nil)
                if let progress = indexProgress {
                    ProgressView(value: Double(progress.completed), total: Double(max(1, progress.total))) {
                        Text(progress.completed >= progress.total ? "索引重建已完成" : "正在重建书籍与作者索引…")
                    } currentValueLabel: {
                        Text("\(progress.completed) / \(progress.total)")
                            .monospacedDigit()
                    }
                }
                Text("重新扫描书籍、作者和译者，修复搜索索引中的缺失或脏数据。收藏内容不会被修改。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button {
                    checkOrphanAuthors()
                } label: {
                    if isCleaningOrphanAuthors {
                        Label {
                            Text("正在清除无关联作品的作者…")
                        } icon: {
                            ProgressView()
                        }
                    } else {
                        Label("清除无关联作品的作者", systemImage: "person.crop.circle.badge.minus")
                    }
                }
                .disabled(isRebuildingIndex || isCleaningOrphanAuthors || isClearingData || importProgress != nil)
                Text("删除作者库中没有任何关联作品或译著的作者档案，不会影响已有书籍。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button(role: .destructive) {
                    showClearDataConfirmation = true
                } label: {
                    if isClearingData {
                        Label("正在清空本地书籍数据…", systemImage: "trash")
                    } else {
                        Label("清空本地书籍数据", systemImage: "trash")
                    }
                }
                .disabled(isRebuildingIndex || isCleaningOrphanAuthors || isClearingData || importProgress != nil)
                Text("删除本机的书籍、作者和搜索索引，不会影响 iCloud 或导出的 JSON 文件。此操作不可撤销。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("书籍管理")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showExporter,
            document: exportDocument,
            contentType: .json,
            defaultFilename: CollectionArchiveDocument.defaultFilename
        ) { result in
            switch result {
            case .success:
                transferMessage = "书籍收藏 JSON 已导出。"
            case .failure(let error):
                transferMessage = "导出失败：\(error.localizedDescription)"
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            do {
                guard let url = try result.get().first else { return }
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess { url.stopAccessingSecurityScopedResource() }
                }
                let data = try Data(contentsOf: url)
                Task.detached(priority: .userInitiated) {
                    do {
                        let archive = try CollectionArchiveService.decode(data)
                        let plan = CollectionArchiveService.prepareImport(archive)
                        await MainActor.run {
                            if plan.conflicts.isEmpty {
                                startImport(plan.resolvedArchive)
                            } else {
                                pendingImportPlan = plan
                            }
                        }
                    } catch {
                        await MainActor.run {
                            transferMessage = "导入失败：\(error.localizedDescription)"
                        }
                    }
                }
            } catch {
                transferMessage = "导入失败：\(error.localizedDescription)"
            }
        }
        .alert("书籍管理", isPresented: Binding(
            get: { transferMessage != nil },
            set: { if !$0 { transferMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(transferMessage ?? "")
        }
        .confirmationDialog("重建书籍与作者索引？", isPresented: $showRebuildIndexConfirmation) {
            Button("重建索引") { rebuildAllIndexes() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除现有搜索索引并根据书籍与作者数据重新建立。收藏数据本身不会被修改。")
        }
        .confirmationDialog("清除无关联作品的作者？", isPresented: $showCleanOrphanAuthorsConfirmation, titleVisibility: .visible) {
            Button("清除 \(pendingOrphanAuthorCount) 位作者", role: .destructive) { cleanOrphanAuthors() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("检测到 \(pendingOrphanAuthorCount) 位没有任何关联作品或译著的作者，删除后不可撤销。")
        }
        .confirmationDialog("清空本地书籍数据？", isPresented: $showClearDataConfirmation, titleVisibility: .visible) {
            Button("清空本地书籍数据", role: .destructive) { clearBookData() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除本机的书籍、作者和搜索索引。导出的文件不会被删除。")
        }
        .sheet(isPresented: Binding(
            get: { importProgress != nil },
            set: { _ in }
        )) {
            if let progress = importProgress {
                ImportProgressView(progress: progress)
                    .interactiveDismissDisabled()
            }
        }
        .sheet(item: $pendingImportPlan) { plan in
            ImportMergeReviewView(plan: plan) { archive in
                pendingImportPlan = nil
                startImport(archive)
            }
        }
    }

    private func startImport(_ archive: CollectionArchive) {
        let total = archive.authors.count + archive.books.count
        importProgress = CollectionImportProgress(phase: .preparing, completed: 0, total: max(1, total))
        Task.detached(priority: .userInitiated) {
            do {
                let summary = try CollectionArchiveService.importArchive(archive) { value in
                    Task { @MainActor in importProgress = value }
                }
                await MainActor.run {
                    importProgress = nil
                    transferMessage = summary.description
                }
            } catch {
                await MainActor.run {
                    importProgress = nil
                    transferMessage = "导入失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func rebuildAllIndexes() {
        isRebuildingIndex = true
        indexProgress = (0, 1)
        Task.detached(priority: .userInitiated) {
            let success = DatabaseManager.shared.rebuildSearchIndex { completed, total in
                Task { @MainActor in indexProgress = (completed, max(1, total)) }
            }
            await MainActor.run {
                isRebuildingIndex = false
                transferMessage = success ? "书籍与作者索引已重建。" : "索引重建失败，请稍后重试。"
            }
        }
    }

    private func checkOrphanAuthors() {
        isCleaningOrphanAuthors = true
        Task.detached(priority: .userInitiated) {
            let count = DatabaseManager.shared.orphanAuthorCount()
            await MainActor.run {
                isCleaningOrphanAuthors = false
                if count == 0 {
                    transferMessage = "当前没有无关联作品的作者。"
                } else {
                    pendingOrphanAuthorCount = count
                    showCleanOrphanAuthorsConfirmation = true
                }
            }
        }
    }

    private func cleanOrphanAuthors() {
        isCleaningOrphanAuthors = true
        Task.detached(priority: .userInitiated) {
            let deleted = DatabaseManager.shared.deleteOrphanAuthors()
            await MainActor.run {
                isCleaningOrphanAuthors = false
                if let deleted {
                    transferMessage = deleted == 0 ? "当前没有无关联作品的作者。" : "已清除 \(deleted) 位无关联作品的作者。"
                } else {
                    transferMessage = "清除无关联作品的作者失败，请稍后重试。"
                }
            }
        }
    }

    private func clearBookData() {
        isClearingData = true
        Task.detached(priority: .userInitiated) {
            let success = DatabaseManager.shared.clearBookData()
            await MainActor.run {
                isClearingData = false
                indexProgress = nil
                transferMessage = success ? "本地书籍数据已清空。" : "清空本地书籍数据失败，请稍后重试。"
            }
        }
    }
}

private struct MusicManagementSettingsView: View {
    var body: some View {
        List {
            LibraryEmptyState(title: "暂未开放", message: "音乐管理功能将在后续版本中添加。", symbol: "music.note.list")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("音乐管理")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct MagazineManagementSettingsView: View {
    var body: some View {
        List {
            LibraryEmptyState(title: "暂未开放", message: "杂志管理功能将在后续版本中添加。", symbol: "newspaper")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("杂志管理")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ImportMergeReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan: CollectionImportPlan
    @State private var strategy: CollectionMergeStrategy = .fillMissing
    let onConfirm: (CollectionArchive) -> Void

    init(plan: CollectionImportPlan, onConfirm: @escaping (CollectionArchive) -> Void) {
        _plan = State(initialValue: plan)
        self.onConfirm = onConfirm
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("新增书籍", value: "\(plan.newBookCount)")
                    LabeledContent("存在冲突", value: "\(plan.conflicts.count)")
                    LabeledContent("内容相同", value: "\(plan.unchangedBookCount)")
                } header: {
                    Text("导入摘要")
                } footer: {
                    Text("书籍使用 ISBN 作为唯一键。新增书籍会直接加入，冲突书籍按下面的选择合并。")
                }

                Section {
                    Picker("冲突处理", selection: Binding(
                        get: { strategy },
                        set: { apply($0) }
                    )) {
                        ForEach(CollectionMergeStrategy.allCases) { option in
                            Text(LocalizedStringKey(option.rawValue)).tag(option)
                        }
                    }
                } footer: {
                    Text("整体策略会重置下面所有字段的选择。进入单本书后，可以继续逐项调整。")
                }

                Section("冲突书籍") {
                    ForEach($plan.conflicts) { $conflict in
                        NavigationLink {
                            BookImportConflictEditor(conflict: $conflict) {
                                strategy = .custom
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(conflict.imported.title.isEmpty ? conflict.local.title : conflict.imported.title)
                                    .font(.headline)
                                    .lineLimit(2)
                                Text("ISBN \(conflict.id)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Text("\(conflict.differingFields.count) 个字段不同")
                                    .font(.caption)
                                    .foregroundStyle(LibraryStyle.accent)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
            }
            .navigationTitle("处理导入冲突")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认导入") {
                        let archive = plan.resolvedArchive
                        dismiss()
                        onConfirm(archive)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func apply(_ newStrategy: CollectionMergeStrategy) {
        strategy = newStrategy
        guard newStrategy != .custom else { return }
        for index in plan.conflicts.indices {
            plan.conflicts[index].apply(newStrategy)
        }
    }
}

private struct BookImportConflictEditor: View {
    @Binding var conflict: BookImportConflict
    let onCustomize: () -> Void

    var body: some View {
        List {
            Section {
                LabeledContent("ISBN", value: conflict.id)
            }
            ForEach(conflict.differingFields) { field in
                Section(LocalizedStringKey(field.rawValue)) {
                    choiceCard(field: field, source: .local)
                    choiceCard(field: field, source: .imported)
                }
            }
        }
        .navigationTitle("选择保留内容")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choiceCard(field: BookMergeField, source: CollectionMergeSource) -> some View {
        let selected = conflict.choices[field] == source
        let value = conflict.value(for: field, source: source)
        return Button {
            conflict.choices[field] = source
            onCustomize()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? LibraryStyle.accent : .secondary)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 5) {
                    Text(LocalizedStringKey(source.rawValue))
                        .font(.subheadline.weight(.semibold))
                    Text(value.isEmpty ? "空" : value)
                        .font(.subheadline)
                        .foregroundStyle(value.isEmpty ? .tertiary : .secondary)
                        .lineLimit(field == .summary ? 6 : 3)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ImportProgressView: View {
    let progress: CollectionImportProgress

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "square.and.arrow.down")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(LibraryStyle.accent)
                .frame(width: 72, height: 72)
                .background(LibraryStyle.accent.opacity(0.10), in: Circle())
            VStack(spacing: 8) {
                Text("正在导入收藏").font(.title3.weight(.semibold))
                Text(LocalizedStringKey(progress.phase.rawValue))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: progress.fraction)
                .tint(LibraryStyle.accent)
            Text("\(progress.completed) / \(progress.total)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(28)
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.hidden)
    }
}

private struct CollectionArchiveDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    static var defaultFilename: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return "CollectionHub-\(formatter.string(from: Date()))"
    }

    private var data = Data()

    init() {}

    init(archive: CollectionArchive) throws {
        data = try CollectionArchiveService.encode(archive)
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}


enum LibraryStyle {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.52, green: 0.76, blue: 0.66, alpha: 1) : UIColor(red: 0.17, green: 0.36, blue: 0.30, alpha: 1)
    })
    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground : UIColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1)
    })
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

struct LibraryEmptyState: View {
    let title: String
    let message: String
    let symbol: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 38, weight: .light))
                .foregroundStyle(LibraryStyle.accent)
                .padding(22)
                .background(LibraryStyle.accent.opacity(0.07), in: Circle())
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 44).padding(.horizontal, 24)
    }
}

struct ToolbarSearchField: View {
    @Binding var text: String
    let prompt: String
    var hasLeadingItem: Bool = false
    var onClear: (() -> Void)? = nil
    @FocusState private var isFocused: Bool

    var body: some View {
        let content = HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isFocused ? LibraryStyle.accent : .secondary)
            TextField(LocalizedStringKey(prompt), text: $text)
                .font(.subheadline)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
            if !text.isEmpty || isFocused {
                Button {
                    text = ""
                    isFocused = false
                    onClear?()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, 14)

        if #available(iOS 26.0, *) {
            content
                .frame(minWidth: hasLeadingItem ? 180 : 220, idealWidth: hasLeadingItem ? 250 : 320, maxWidth: .infinity)
                .frame(height: 44)
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .frame(minWidth: hasLeadingItem ? 160 : 200, idealWidth: hasLeadingItem ? 230 : 300, maxWidth: .infinity)
                .frame(height: 36)
                .background(LibraryStyle.card, in: Capsule())
                .overlay {
                    Capsule()
                        .strokeBorder(isFocused ? LibraryStyle.accent.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 0.75)
                }
        }
    }
}

struct ToolbarSearchBarItem: ToolbarContent {
    @Binding var text: String
    let prompt: String
    var hasLeadingItem: Bool = false
    var onClear: (() -> Void)? = nil

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .principal) {
                ToolbarSearchField(text: $text, prompt: prompt, hasLeadingItem: hasLeadingItem, onClear: onClear)
            }
            .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .principal) {
                ToolbarSearchField(text: $text, prompt: prompt, hasLeadingItem: hasLeadingItem, onClear: onClear)
            }
        }
    }
}
