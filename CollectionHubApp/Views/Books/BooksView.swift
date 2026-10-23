import SwiftUI
import UIKit
import CryptoKit
import PhotosUI

private enum BookSheet: Identifiable {
    case editor(Book), search, scan
    var id: String {
        switch self {
        case .editor(let book): return "editor-\(book.id.map(String.init) ?? "new")"
        case .search: return "search"
        case .scan: return "scan"
        }
    }
}

struct BooksView: View {
    @StateObject private var vm = BooksViewModel()
    @State private var sheet: BookSheet?
    @State private var sortOption: BookSortOption = .titleAsc
    @State private var groupOption: BookGroupOption = .none

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CollectionHeading(title: "在书页间，收藏世界。", subtitle: "\(vm.totalBookCount) 本藏书 · \(vm.authorEntries.count) 位作者", symbol: "books.vertical")
                    libraryControls
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 8, trailing: 4))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if groupOption == .author {
                    authorRows
                } else if vm.items.isEmpty {
                    LibraryEmptyState(title: vm.query.isEmpty ? "书房，等你添上第一本书" : "没有找到相关藏书", message: vm.query.isEmpty ? "点击右上角 +，搜索、扫码或手动录入。" : "试试其他书名、作者或 ISBN。", symbol: "book.closed")
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    ForEach(groupedBooks) { section in
                        Section {
                            ForEach(section.items) { item in
                                Button { sheet = .editor(item) } label: { BookLibraryRow(book: item) }
                                    .buttonStyle(.plain)
                            }
                            .onDelete { offsets in
                                for index in offsets {
                                    if let id = section.items[index].id { vm.deleteBook(id: id) }
                                }
                            }
                        } header: {
                            HStack {
                                Text(section.title)
                                Spacer()
                                Text("\(section.items.count) 本").monospacedDigit()
                            }
                            .textCase(nil)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(LibraryStyle.background)
            .searchable(text: $vm.query, prompt: "搜索书名、作者或 ISBN")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .navigationTitle("我的书房")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .editor(.empty()) } label: { Label("手动导入", systemImage: "square.and.pencil") }
                        Button { sheet = .search } label: { Label("搜索导入", systemImage: "magnifyingglass") }
                        Button { sheet = .scan } label: { Label("扫码导入", systemImage: "barcode.viewfinder") }
                    } label: {
                        Image(systemName: "plus").font(.headline)
                            .frame(width: 38, height: 38)
                            .background(LibraryStyle.accent.opacity(0.10), in: Circle())
                    }
                    .accessibilityLabel("添加书籍")
                }
            }
            .onAppear { vm.load() }
            .sheet(item: $sheet, onDismiss: { vm.load() }) { destination in
                switch destination {
                case .editor(let book): BookEditorSheet(initialBook: book, vm: vm)
                case .search: NavigationStack { BookImportView(vm: vm) }
                case .scan: BookScanImportView(vm: vm)
                }
            }
        }
    }

    private var libraryControls: some View {
        HStack(spacing: 8) {
            ForEach([BookGroupOption.none, .author, .country]) { option in
                Button { groupOption = option } label: {
                    Text(option == .none ? "书籍" : option == .author ? "作者" : "国别")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 17).padding(.vertical, 10)
                        .foregroundStyle(groupOption == option ? Color(uiColor: .systemBackground) : .primary)
                        .background(groupOption == option ? LibraryStyle.accent : LibraryStyle.card, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(groupOption == option ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Menu {
                Picker("分组", selection: $groupOption) {
                    ForEach(BookGroupOption.allCases) { Text($0.title).tag($0) }
                }
                Picker("排序", selection: $sortOption) {
                    ForEach(BookSortOption.allCases) { Text($0.title).tag($0) }
                }
            } label: {
                Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
            }
            .accessibilityLabel("排序与分组")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var authorRows: some View {
        if vm.authorEntries.isEmpty {
            LibraryEmptyState(title: "还没有相关作者", message: "导入书籍后自动建立作者档案，也可换一个关键词。", symbol: "person.crop.rectangle")
                .listRowBackground(Color.clear).listRowSeparator(.hidden)
        } else {
            Section {
                ForEach(vm.authorEntries) { entry in
                    NavigationLink {
                        AuthorDetailView(author: entry.author, onChanged: { vm.load() })
                    } label: { AuthorLibraryRow(entry: entry) }
                }
            } header: { Text("作者档案").textCase(nil) }
        }
    }

    private var groupedBooks: [BookSection] {
        let sorted = vm.items.sorted {
            let ascending = $0.title.localizedStandardCompare($1.title) == .orderedAscending
            return sortOption == .titleAsc ? ascending : $0.title.localizedStandardCompare($1.title) == .orderedDescending
        }
        let key: (Book) -> String
        switch groupOption {
        case .none: return [BookSection(title: "全部藏书", items: sorted)]
        case .author: key = { $0.author.isEmpty ? "未知作者" : $0.author }
        case .title: key = { $0.title.isEmpty ? "未知书名" : $0.title }
        case .country: key = { $0.authorCountry.isEmpty ? "未知国别" : $0.authorCountry }
        case .publisher: key = { $0.publisher.isEmpty ? "未知出版社" : $0.publisher }
        }
        let grouped = Dictionary(grouping: sorted, by: key)
        return grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { BookSection(title: $0, items: grouped[$0] ?? []) }
    }
}

struct BookLibraryRow: View {
    let book: Book
    var showsTranslator = false
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            CachedCoverImageView(urlString: book.coverImageURL, width: 62, height: 88)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                Text(book.title).font(.system(.headline, design: .serif)).foregroundStyle(.primary).lineLimit(2)
                Text(book.author.isEmpty ? "作者待补充" : book.author)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if showsTranslator && !book.translator.isEmpty {
                    Text("译者：" + book.translator).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 6) {
                    if !book.authorCountry.isEmpty { Text(book.authorCountry) }
                    if !book.authorEra.isEmpty { Text("· " + book.authorEra) }
                    if book.authorCountry.isEmpty && book.authorEra.isEmpty {
                        Text(book.publisher.isEmpty ? "藏书" : book.publisher)
                    }
                }
                .font(.caption).foregroundStyle(LibraryStyle.accent).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

struct BookEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var initialBook: Book
    @ObservedObject var vm: BooksViewModel
    @State private var showError = false

    var body: some View {
        NavigationStack {
            BookEditorView(book: $initialBook) { value in
                if vm.save(value) { dismiss() } else { showError = true }
            }
        }
        .alert("未能保存", isPresented: $showError) { Button("好", role: .cancel) {} } message: { Text(vm.lastError) }
    }
}

struct BookEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var book: Book
    var notice: String? = nil
    let onSave: (Book) -> Void
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showIntroFullscreen = false

    var body: some View {
        Form {
            if let notice {
                Section {
                    Label(notice, systemImage: "info.circle").font(.subheadline).foregroundStyle(LibraryStyle.accent)
                }
            }
            Section {
                HStack(alignment: .center, spacing: 20) {
                    CachedCoverImageView(urlString: book.coverImageURL, width: 82, height: 116)
                    VStack(alignment: .leading, spacing: 12) {
                        Text("给这本书留个位置").font(.system(.headline, design: .serif))
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label("选择封面", systemImage: "photo")
                        }
                        .buttonStyle(.bordered)
                        if !book.coverImageURL.isEmpty {
                            Button("移除封面", role: .destructive) { book.coverImageURL = "" }.font(.caption)
                        }
                    }
                }
                .padding(.vertical, 10)
            }
            Section("书籍信息") {
                field("书名", text: $book.title, prompt: "必填")
                field("作者", text: $book.author, prompt: "作者姓名")
                field("国别", text: $book.authorCountry, prompt: "如：英国")
                field("时代／朝代", text: $book.authorEra, prompt: "如：北宋、现代")
                Button { recognizeAuthor() } label: { Label("识别作者国别与时代", systemImage: "wand.and.stars") }
                field("译者", text: $book.translator)
            }
            Section {
                field("ISBN", text: $book.isbn, prompt: "可稍后补充")
                field("出版社", text: $book.publisher)
                DisclosureGroup("更多出版信息") {
                    field("定价", text: $book.price)
                    field("页数", text: $book.pageCount)
                    field("出版时间", text: $book.publishDate)
                    field("出版日期", text: $book.publicationDate)
                    field("详情链接", text: $book.detailURL)
                    field("标签", text: Binding(get: { book.tags.joined(separator: ",") }, set: { book.tags = $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } }))
                }
            } header: { Text("出版资料") } footer: {
                Text("国别和时代可手动修正，保存后同步到作者档案。")
            }
            Section("内容简介") {
                Button { showIntroFullscreen = true } label: { Label("全屏阅读简介", systemImage: "arrow.up.left.and.arrow.down.right") }
                TextField("记录这本书的内容……", text: $book.summary, axis: .vertical).lineLimit(4...10)
            }
            Section("作者简介") {
                TextField("补充作者生平……", text: $book.authorBio, axis: .vertical).lineLimit(3...8)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle(book.id == nil ? "添加书籍" : "书籍资料")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { recognizeAuthor() }
        .fullScreenCover(isPresented: $showIntroFullscreen) { IntroFullscreenView(summary: book.summary, authorBio: book.authorBio) }
        .task(id: selectedPhoto?.itemIdentifier) {
            guard let selectedPhoto else { return }
            if let path = await savePickedPhotoToLocalPath(selectedPhoto) { book.coverImageURL = path }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { onSave(book) }.fontWeight(.semibold)
                    .disabled(book.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String = "选填") -> some View {
        LabeledContent {
            TextField(prompt, text: text, axis: .vertical).multilineTextAlignment(.trailing)
        } label: { Text(label).foregroundStyle(.secondary) }
    }

    private func recognizeAuthor() {
        let identity = AuthorIdentity.parse(book.author)
        book.author = identity.name
        if !identity.country.isEmpty { book.authorCountry = identity.country }
        if !identity.era.isEmpty { book.authorEra = identity.era }
        book.authorCountry = AuthorIdentity.normalizeCountry(book.authorCountry)
    }

    private func savePickedPhotoToLocalPath(_ item: PhotosPickerItem) async -> String? {
        guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else { return nil }
        guard let image = UIImage(data: data),
              let jpegData = image.jpegData(compressionQuality: 0.9) else { return nil }

        let fm = FileManager.default
        guard let doc = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let folder = doc.appendingPathComponent("BookCovers", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let name = "cover_\(UUID().uuidString).jpg"
        let fileURL = folder.appendingPathComponent(name)
        do {
            try jpegData.write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            return nil
        }
    }
}

private struct IntroFullscreenView: View {
    @Environment(\.dismiss) private var dismiss
    let summary: String
    let authorBio: String
    @State private var tabIndex = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("简介类型", selection: $tabIndex) {
                    Text("内容简介").tag(0)
                    Text("作者简介").tag(1)
                }
                .pickerStyle(.segmented)
                .padding()

                TabView(selection: $tabIndex) {
                    IntroContentPage(text: summary).tag(0)
                    IntroContentPage(text: authorBio).tag(1)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
            .navigationTitle("简介全屏浏览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct IntroContentPage: View {
    let text: String

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "暂无内容" : text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .frame(minHeight: geo.size.height * 0.65, alignment: .top)
            }
        }
    }
}

private struct BookImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: BooksViewModel
    @State private var keyword = ""
    @State private var searching = false
    @State private var selectedDetail: BookDetailState?
    @State private var loadingDetailID: UUID?
    @State private var task: Task<Void, Never>?
    @State private var manualBook: Book?

    var body: some View {
        List {
            Section {
                CollectionHeading(title: "下一本好书，从这里开始。", subtitle: "输入书名、作者或 ISBN，查找图书资料。", symbol: "magnifyingglass")
                    .listRowBackground(Color.clear)
            }
            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("书名、作者或 ISBN", text: $keyword)
                        .submitLabel(.search).onSubmit { search() }
                        .autocorrectionDisabled()
                }
                Button(action: search) {
                    HStack {
                        Spacer()
                        if searching { ProgressView().padding(.trailing, 6) }
                        Text(searching ? "正在查找图书…" : "搜索图书").fontWeight(.semibold)
                        Spacer()
                    }.padding(.vertical, 6)
                }
                .disabled(searching || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: { Text("支持豆瓣与 Open Library。豆瓣账号可在「设置」中登录。") }
            if !vm.lastError.isEmpty {
                Section {
                    Label(vm.lastError, systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary)
                    Button("改为手动导入") { manualBook = .empty(isbn: BookISBN.normalize(keyword) ?? "") }
                }
            }
            if !vm.importCandidates.isEmpty {
                Section("找到 \(vm.importCandidates.count) 本图书") {
                    ForEach(vm.importCandidates) { candidate in
                        Button {
                            guard loadingDetailID == nil else { return }
                            loadingDetailID = candidate.id
                            task = Task {
                                defer { loadingDetailID = nil }
                                if let detail = await vm.loadImportCandidateDetail(candidate), !Task.isCancelled {
                                    selectedDetail = BookDetailState(book: detail)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                BookLibraryRow(book: candidate.book)
                                HStack {
                                    if loadingDetailID == candidate.id { ProgressView().controlSize(.small) }
                                    Text(candidate.source == .douban ? "豆瓣读书" : "Open Library")
                                    if !candidate.book.publisher.isEmpty { Text("· " + candidate.book.publisher).lineLimit(1) }
                                }.font(.caption).foregroundStyle(.secondary)
                            }.padding(.bottom, 6)
                        }
                        .buttonStyle(.plain)
                        .disabled(loadingDetailID != nil)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden).background(LibraryStyle.background)
        .navigationTitle("搜索导入").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .onAppear { vm.lastError = ""; vm.importCandidates = [] }
        .onDisappear { task?.cancel() }
        .sheet(item: $selectedDetail) { state in
            NavigationStack {
                BookImportDetailView(book: state.book) { detail in
                    if vm.save(detail) { dismiss() }
                }
            }
        }
        .sheet(item: $manualBook) { book in BookEditorSheet(initialBook: book, vm: vm) }
    }

    private func search() {
        guard !searching, !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        searching = true
        vm.lastError = ""
        vm.importCandidates = []
        let query = keyword
        task = Task {
            defer { searching = false }
            if let isbn = BookISBN.normalize(query) {
                // ISBN search previews details; scan import is the automatic path.
                if let book = try? await RemoteSearchService().searchBook(byISBN: isbn), !Task.isCancelled {
                    selectedDetail = BookDetailState(book: book)
                } else if !Task.isCancelled {
                    vm.lastError = "没有找到这个 ISBN，可以换个关键词或手动录入。"
                }
            } else {
                await vm.searchFuzzyImport(query)
            }
        }
    }
}

private struct BookDetailState: Identifiable {
    let id = UUID()
    let book: Book
}

private struct BookScanImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: BooksViewModel
    @State private var stage = Stage.scanning
    @State private var isbn = ""
    @State private var draft = Book.empty()
    @State private var message = ""
    @State private var saveError = false
    private enum Stage { case scanning, searching, manual }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .scanning:
                    VStack(spacing: 20) {
                        CodeScannerView { value in
                            guard stage == .scanning else { return }
                            guard let normalized = BookISBN.normalize(value) else {
                                message = "这不是有效的 ISBN，请对准以 978 或 979 开头的图书条码。"
                                return
                            }
                            isbn = normalized
                            stage = .searching
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .overlay(alignment: .center) {
                            RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.8), lineWidth: 2)
                                .frame(maxWidth: 270, maxHeight: 130).padding(24).allowsHitTesting(false)
                        }
                        VStack(spacing: 10) {
                            Text("对准书籍背面的 ISBN 条码").font(.headline)
                            Text(message.isEmpty ? "识别后自动联网查询，并加入你的书房。" : message)
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("手动输入 ISBN") { draft = .empty(); stage = .manual }
                                .buttonStyle(.bordered).padding(.top, 8)
                        }
                        .padding(.bottom, 20)
                    }
                    .padding(20)
                case .searching:
                    VStack(spacing: 20) {
                        ProgressView().controlSize(.large)
                        Text("正在查找这本书").font(.system(.title2, design: .serif, weight: .semibold))
                        Text("ISBN \(isbn)").font(.subheadline.monospaced()).foregroundStyle(.secondary)
                        Text("查到后自动加入书房；没有结果时，可继续手动填写。")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .manual:
                    BookEditorView(book: $draft, notice: message) { book in
                        if vm.save(book) { dismiss() } else { saveError = true }
                    }
                }
            }
            .background(LibraryStyle.background)
            .navigationTitle(stage == .manual ? "手动补充" : "扫码导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if stage != .manual {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                }
            }
            .task(id: isbn) {
                guard !isbn.isEmpty, stage == .searching else { return }
                let imported = await vm.importByISBN(isbn)
                guard !Task.isCancelled else { return }
                if imported { dismiss() }
                else {
                    draft = .empty(isbn: isbn)
                    message = vm.lastError + " 已保留识别到的 ISBN。"
                    stage = .manual
                }
            }
            .alert("未能保存", isPresented: $saveError) { Button("好", role: .cancel) {} } message: { Text(vm.lastError) }
        }
    }
}

private struct BookSection: Identifiable {
    var id: String { title }
    let title: String
    let items: [Book]
}

private enum BookSortOption: String, CaseIterable, Identifiable {
    case titleAsc
    case titleDesc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .titleAsc: return "书名 A-Z"
        case .titleDesc: return "书名 Z-A"
        }
    }
}

private enum BookGroupOption: String, CaseIterable, Identifiable {
    case none
    case author
    case title
    case country
    case publisher

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不分组"
        case .author: return "按作者分组"
        case .title: return "按书名分组"
        case .country: return "按作者国别分组"
        case .publisher: return "按出版社分组"
        }
    }
}

private struct BookImportDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State var book: Book
    let onImport: (Book) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 20) {
                    CachedCoverImageView(urlString: book.coverImageURL, width: 100, height: 146)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(book.title).font(.system(.title2, design: .serif, weight: .semibold))
                        Text(book.author).font(.headline)
                        Text([book.authorCountry, book.authorEra].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(LibraryStyle.accent)
                        Text(book.publisher).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                GroupBox("作者识别结果 · 可修改") {
                    VStack(spacing: 12) {
                        TextField("作者姓名", text: $book.author)
                        TextField("国别", text: $book.authorCountry)
                        TextField("时代／朝代", text: $book.authorEra)
                    }.padding(.vertical, 8).textFieldStyle(.roundedBorder)
                }
                VStack(alignment: .leading, spacing: 12) {
                    detailLine("ISBN", book.isbn)
                    detailLine("译者", book.translator)
                    detailLine("出版时间", book.publishDate)
                    detailLine("定价", book.price)
                    detailLine("页数", book.pageCount)
                }
                if !book.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("关于这本书").font(.headline)
                        Text(book.summary).lineSpacing(5).foregroundStyle(.secondary)
                    }
                }
                Button { onImport(book) } label: {
                    Label("加入我的书房", systemImage: "plus").fontWeight(.semibold)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }.padding(24)
        }
        .background(LibraryStyle.background)
        .navigationTitle("图书详情").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("返回") { dismiss() } } }
        .onAppear {
            let identity = AuthorIdentity.parse(book.author)
            book.author = identity.name
            if !identity.country.isEmpty { book.authorCountry = identity.country }
            if !identity.era.isEmpty { book.authorEra = identity.era }
        }
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value).multilineTextAlignment(.trailing)
        }.font(.subheadline)
    }
}

struct CachedCoverImageView: View {
    let urlString: String
    let width: CGFloat
    let height: CGFloat

    @StateObject private var loader = CachedCoverImageLoader()

    var body: some View {
        Group {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if loader.isLoading {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.15))
                    .overlay(ProgressView())
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.15))
                    .overlay(Text("无封面").font(.caption2).foregroundStyle(.secondary))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: urlString) {
            await loader.load(urlString: urlString)
        }
    }
}

@MainActor
private final class CachedCoverImageLoader: ObservableObject {
    @Published var image: UIImage?
    @Published var isLoading = false

    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    func load(urlString: String) async {
        purgeExpiredCacheIfNeeded()

        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            image = nil
            isLoading = false
            return
        }

        if let localImage = loadLocalImageIfPossible(from: trimmed) {
            image = localImage
            isLoading = false
            return
        }

        guard let remoteURL = URL(string: trimmed) else {
            image = nil
            isLoading = false
            return
        }

        if let local = cachedFileURL(for: trimmed),
           FileManager.default.fileExists(atPath: local.path),
           let data = try? Data(contentsOf: local),
           let image = UIImage(data: data) {
            self.image = image
            self.isLoading = false
            return
        }

        isLoading = true
        defer { isLoading = false }

        guard let data = await fetchRemoteImageData(url: remoteURL),
              let image = UIImage(data: data) else {
            return
        }

        self.image = image
        if let local = cachedFileURL(for: trimmed) {
            try? FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: local, options: .atomic)
        }
    }

    private func cachedFileURL(for urlString: String) -> URL? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = cacheDir.appendingPathComponent("CollectionHubCoverCache", isDirectory: true)
        let hash = SHA256.hash(data: Data(urlString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(hash).img")
    }

    private func purgeExpiredCacheIfNeeded() {
        let defaults = UserDefaults.standard
        let now = Date()
        let checkInterval: TimeInterval = 24 * 60 * 60
        let ttl: TimeInterval = 7 * 24 * 60 * 60
        let key = "CollectionHubCoverCacheLastCleanupAt"

        if let last = defaults.object(forKey: key) as? Date,
           now.timeIntervalSince(last) < checkInterval {
            return
        }
        defaults.set(now, forKey: key)

        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return
        }
        let folder = cacheDir.appendingPathComponent("CollectionHubCoverCache", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for file in files {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
            let modifiedAt = values?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modifiedAt) > ttl {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func loadLocalImageIfPossible(from raw: String) -> UIImage? {
        if raw.hasPrefix("file://"),
           let fileURL = URL(string: raw),
           let data = try? Data(contentsOf: fileURL),
           let image = UIImage(data: data) {
            return image
        }
        if raw.hasPrefix("/") {
            let fileURL = URL(fileURLWithPath: raw)
            if let data = try? Data(contentsOf: fileURL),
               let image = UIImage(data: data) {
                return image
            }
        }
        return nil
    }

    private func fetchRemoteImageData(url: URL) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://book.douban.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 20

        if let (data, response) = try? await URLSession.shared.data(for: request),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode) {
            return data
        }

        // 一些 CDN 会校验 Referer，失败时再试一次无 Referer 请求
        var fallback = URLRequest(url: url)
        fallback.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        fallback.timeoutInterval = 20
        if let (data, response) = try? await URLSession.shared.data(for: fallback),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode) {
            return data
        }

        return nil
    }
}
