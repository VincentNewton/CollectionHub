import SwiftUI

struct BooksView: View {
    @StateObject private var vm = BooksViewModel()
    @State private var showEditor = false
    @State private var showImport = false
    @State private var editing = Book(id: nil, isbn: "", title: "", detailURL: "", coverImageURL: "", author: "", translator: "", publisher: "", price: "", pageCount: "", publishDate: "", publicationDate: "", summary: "", authorBio: "", tags: [])

    var body: some View {
        NavigationStack {
            List {
                ForEach(vm.items) { item in
                    Button {
                        editing = item
                        showEditor = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.headline)
                            Text("ISBN: \(item.isbn)").font(.caption).foregroundStyle(.secondary)
                            Text(item.author).font(.subheadline)
                        }
                    }
                }
                .onDelete(perform: vm.delete)
            }
            .searchable(text: $vm.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "书名 / 作者 / ISBN")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .navigationTitle("书籍管理")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("导入") { showImport = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = Book(id: nil, isbn: "", title: "", detailURL: "", coverImageURL: "", author: "", translator: "", publisher: "", price: "", pageCount: "", publishDate: "", publicationDate: "", summary: "", authorBio: "", tags: [])
                        showEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .onAppear { vm.load() }
            .sheet(isPresented: $showEditor) {
                NavigationStack {
                    BookEditorView(book: $editing) { value in
                        vm.save(value)
                        showEditor = false
                    }
                }
            }
            .sheet(isPresented: $showImport) {
                NavigationStack {
                    BookImportView(vm: vm)
                }
            }
        }
    }
}

private struct BookEditorView: View {
    @Binding var book: Book
    let onSave: (Book) -> Void

    var body: some View {
        Form {
            TextField("ISBN", text: $book.isbn)
            TextField("名称", text: $book.title)
            TextField("封面图片 URL", text: $book.coverImageURL)
            TextField("作者", text: $book.author)
            TextField("译者", text: $book.translator)
            TextField("出版社", text: $book.publisher)
            TextField("价格", text: $book.price)
            TextField("页数", text: $book.pageCount)
            TextField("出版时间", text: $book.publishDate)
            TextField("出版日期", text: $book.publicationDate)
            TextField("标签（逗号分隔）", text: Binding(
                get: { book.tags.joined(separator: ",") },
                set: { book.tags = $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } }
            ))
            TextField("内容简介", text: $book.summary, axis: .vertical)
            TextField("作者简介", text: $book.authorBio, axis: .vertical)
        }
        .navigationTitle("编辑图书")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { onSave(book) }
                    .disabled(book.isbn.isEmpty || book.title.isEmpty)
            }
        }
    }
}

private struct BookImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: BooksViewModel
    @State private var isbn = ""
    @State private var keyword = ""
    @State private var showScanner = false
    @State private var showDoubanLogin = false
    @State private var hasDoubanSession = DoubanAuthManager.hasValidDoubanSession()
    @State private var selectedDetail: BookDetailState?
    @State private var loadingDetailID: UUID?

    var body: some View {
        Form {
            Section("ISBN 精准导入") {
                TextField("输入 ISBN", text: $isbn)
                Button("通过 ISBN 导入") {
                    Task {
                        await vm.importByISBN(isbn)
                        dismiss()
                    }
                }
                .disabled(isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button("扫码识别 ISBN") {
                    showScanner = true
                }
            }

            Section("模糊导入（豆瓣 + 中英文图书库）") {
                HStack {
                    Text("豆瓣登录态")
                    Spacer()
                    Text(hasDoubanSession ? "已登录" : "未登录")
                        .foregroundStyle(hasDoubanSession ? .green : .secondary)
                }
                Button("豆瓣登录（保存登录态）") {
                    showDoubanLogin = true
                }
                TextField("输入关键词（书名/作者）", text: $keyword)
                Button(vm.isSearchingImport ? "检索中..." : "模糊检索") {
                    Task { await vm.searchFuzzyImport(keyword) }
                }
                .disabled(keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || vm.isSearchingImport)
            }

            if !vm.lastError.isEmpty {
                Section {
                    Text("错误：\(vm.lastError)")
                        .foregroundStyle(.red)
                        .font(.footnote)
                }
            }

            if !vm.importCandidates.isEmpty {
                Section("候选结果") {
                    ForEach(vm.importCandidates) { candidate in
                        let item = candidate.book
                        Button {
                            loadingDetailID = candidate.id
                            Task {
                                defer { loadingDetailID = nil }
                                if let detail = await vm.loadImportCandidateDetail(candidate) {
                                    selectedDetail = BookDetailState(book: detail)
                                }
                            }
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("标题：\(display(item.title))").font(.headline)
                                    Text("来源：\(candidate.source.rawValue)")
                                        .font(.caption)
                                        .foregroundStyle(.blue)
                                    Text("作者：\(display(item.author))").font(.subheadline)
                                    Text("出版社：\(display(item.publisher))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("出版年：\(display(item.publishDate))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("定价：\(display(item.price))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if loadingDetailID == candidate.id {
                                        ProgressView("加载详情中...")
                                            .font(.caption)
                                    } else {
                                        Text("点击查看详情")
                                            .font(.caption)
                                            .foregroundStyle(.tint)
                                    }
                                }

                                Spacer(minLength: 0)
                                coverView(urlString: item.coverImageURL)
                            }
                            .padding(.vertical, 4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("导入图书")
        .sheet(isPresented: $showScanner) {
            CodeScannerView { code in
                isbn = code
                showScanner = false
            }
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showDoubanLogin, onDismiss: {
            DoubanAuthManager.persistDoubanCookies()
            hasDoubanSession = DoubanAuthManager.hasValidDoubanSession()
        }) {
            DoubanLoginView()
        }
        .sheet(item: $selectedDetail) { state in
            NavigationStack {
                BookImportDetailView(book: state.book) { detailBook in
                    vm.importBook(detailBook)
                    selectedDetail = nil
                    dismiss()
                }
            }
        }
    }

    private func display(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "-" : trimmed
    }

    @ViewBuilder
    private func coverView(urlString: String) -> some View {
        if let url = URL(string: urlString), !urlString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            AsyncImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.gray.opacity(0.15))
                    .overlay(ProgressView().controlSize(.small))
            }
            .frame(width: 64, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.gray.opacity(0.15))
                .frame(width: 64, height: 92)
                .overlay(
                    Text("无封面")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                )
        }
    }
}

private struct BookDetailState: Identifiable {
    let id = UUID()
    let book: Book
}

private struct BookImportDetailView: View {
    let book: Book
    let onImport: (Book) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    detailCoverView(urlString: book.coverImageURL)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(book.title).font(.title3).bold()
                        detailLine("作者", book.author)
                        detailLine("译者", book.translator)
                        detailLine("出版社", book.publisher)
                        detailLine("ISBN", book.isbn)
                        detailLine("页数", book.pageCount)
                        detailLine("定价", book.price)
                        detailLine("出版年", book.publishDate)
                        detailLine("出版日期", book.publicationDate)
                    }
                }

                if !book.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("内容简介").font(.headline)
                    Text(book.summary).font(.subheadline)
                }

                Button("导入此书") {
                    onImport(book)
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .padding()
        }
        .navigationTitle("图书详情")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailLine(_ label: String, _ value: String) -> some View {
        Text("\(label)：\(value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "-" : value)")
            .font(.subheadline)
    }

    @ViewBuilder
    private func detailCoverView(urlString: String) -> some View {
        CachedCoverImageView(urlString: urlString, width: 96, height: 140)
    }
}
