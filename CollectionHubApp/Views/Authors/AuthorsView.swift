import SwiftUI

struct AuthorLibraryRow: View {
    let entry: AuthorLibraryEntry

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            AuthorMonogram(name: entry.author.name, size: 58)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.author.name).font(.system(.headline, design: .serif)).foregroundStyle(.primary)
                    if !entry.works.isEmpty {
                        roleBadge("作者")
                    }
                    if !entry.translations.isEmpty {
                        roleBadge("译者")
                    }
                    Spacer(minLength: 6)
                    Text("\(entry.books.count) 本").font(.caption).foregroundStyle(LibraryStyle.accent)
                }
                let subtitle = [entry.author.country, entry.author.era, entry.author.originalName]
                    .filter { !$0.isEmpty }
                    .joined(separator: " · ")
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                if !entry.author.biography.isEmpty {
                    Text(entry.author.biography).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                if !entry.works.isEmpty {
                    rolePreview("作品", books: entry.works)
                }
                if !entry.translations.isEmpty {
                    rolePreview("译著", books: entry.translations)
                }
            }
        }
        .padding(.vertical, 10)
    }

    private func roleBadge(_ title: String) -> some View {
        Text(title)
            .font(.caption2.weight(.medium))
            .foregroundStyle(LibraryStyle.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(LibraryStyle.accent.opacity(0.12), in: Capsule())
            .fixedSize()
    }

    private func rolePreview(_ title: String, books: [Book]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(title) · \(books.count) 本").font(.caption.weight(.medium)).foregroundStyle(LibraryStyle.accent)
            Text(books.prefix(3).map(\.title).joined(separator: " / "))
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
        }
    }

}

struct AuthorMonogram: View {
    let name: String
    let size: CGFloat
    var body: some View {
        Text(String(name.prefix(1))).font(.system(size: size * 0.40, weight: .medium, design: .serif))
            .foregroundStyle(LibraryStyle.accent)
            .frame(width: size, height: size)
            .background(LibraryStyle.accent.opacity(0.09), in: RoundedRectangle(cornerRadius: size * 0.30))
            .accessibilityHidden(true)
    }
}

struct AuthorDetailView: View {
    @State var author: Author
    var onChanged: () -> Void = {}
    @StateObject private var booksVM = BooksViewModel()
    @State private var works: [Book] = []
    @State private var translations: [Book] = []
    @State private var sheet: AuthorSheet?
    private let db = DatabaseManager.shared

    private enum AuthorSheet: Identifiable {
        case edit, link(BookContributionRole), book(Book)
        var id: String {
            switch self {
            case .edit: return "edit"
            case .link(let role): return "link-" + role.rawValue
            case .book(let book): return "book-\(book.id ?? 0)"
            }
        }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .center, spacing: 18) {
                        AuthorMonogram(name: author.name, size: 76)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(author.name).font(.system(.title, design: .serif, weight: .semibold))
                            if !author.originalName.isEmpty {
                                Text(author.originalName).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Text([author.country.isEmpty ? "国别待补充" : author.country, author.era].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(LibraryStyle.accent)
                        }
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "books.vertical")
                        Text("作品 \(works.count) 本 · 译著 \(translations.count) 本")
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 12)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 4, bottom: 12, trailing: 4))

            Section("关于作者") {
                if author.biography.isEmpty {
                    Button { sheet = .edit } label: {
                        Label("补充作者生平与简介", systemImage: "square.and.pencil").padding(.vertical, 10)
                    }
                } else {
                    Text(author.biography).font(.body).lineSpacing(6).textSelection(.enabled).padding(.vertical, 8)
                }
            }
            if !author.representativeWorks.isEmpty {
                Section("代表作品") {
                    Text(author.representativeWorks).font(.subheadline).lineSpacing(5).padding(.vertical, 8)
                }
            }
            bookSection(role: .author, books: works)
            bookSection(role: .translator, books: translations)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("作者档案")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("编辑") { sheet = .edit }
            }
        }
        .onAppear { reload() }
        .sheet(item: $sheet, onDismiss: { reload(); onChanged() }) { destination in
            switch destination {
            case .edit:
                AuthorEditorSheet(initialAuthor: author) { updated in
                    author = updated
                    reload()
                    onChanged()
                }
            case .link(let role):
                NavigationStack { AuthorBookLinkView(author: author, role: role) { reload(); onChanged() } }
            case .book(let book):
                BookEditorSheet(initialBook: book, vm: booksVM)
            }
        }
    }

    private func bookSection(role: BookContributionRole, books: [Book]) -> some View {
        Section {
            if books.isEmpty {
                Text("暂无关联\(role.title)").font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                ForEach(books) { book in
                    Button { sheet = .book(book) } label: {
                        BookLibraryRow(book: book)
                    }.buttonStyle(.plain)
                }
            }
            Button { sheet = .link(role) } label: {
                Label("关联\(role.title)", systemImage: "link.badge.plus").padding(.vertical, 6)
            }
        } header: {
            HStack { Text(role.title + "列表"); Spacer(); Text("\(books.count) 本") }.textCase(nil)
        }
    }

    private func reload() {
        if let fresh = db.fetchAuthors().first(where: { $0.id == author.id }) { author = fresh }
        let books = db.fetchBooks()
        let mappings = db.fetchMappings(authorId: author.id)
        works = db.booksLinked(to: author, role: .author, in: books, mappings: mappings)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        translations = db.booksLinked(to: author, role: .translator, in: books, mappings: mappings)
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

struct AuthorEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var initialAuthor: Author
    let onSave: (Author) -> Void
    @State private var showError = false

    var body: some View {
        NavigationStack {
            Form {
                Section("作者资料") {
                    field("中文名", text: $initialAuthor.name)
                    field("原名", text: $initialAuthor.originalName)
                    enumPicker("国别", selection: $initialAuthor.country, values: AuthorCountry.allCases.map(\.rawValue))
                    let eraOptions = AuthorEra.options(for: initialAuthor.country).map(\.rawValue)
                    if !eraOptions.isEmpty {
                        enumPicker("时代／朝代", selection: $initialAuthor.era, values: eraOptions)
                    }
                }
                Section("生平与简介") {
                    TextField("介绍这位作者……", text: $initialAuthor.biography, axis: .vertical).lineLimit(5...12)
                }
                Section("代表作品") {
                    TextField("补充代表作品……", text: $initialAuthor.representativeWorks, axis: .vertical).lineLimit(3...6)
                }
            }
            .scrollContentBackground(.hidden).background(LibraryStyle.background)
            .navigationTitle("编辑作者").navigationBarTitleDisplayMode(.inline)
            .onChange(of: initialAuthor.country) { _, country in
                let validEras = AuthorEra.options(for: country).map(\.rawValue)
                if !validEras.contains(initialAuthor.era) { initialAuthor.era = "" }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        initialAuthor.name = initialAuthor.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        initialAuthor.country = AuthorIdentity.normalizeCountry(initialAuthor.country)
                        if initialAuthor.country == AuthorCountry.china.rawValue,
                           initialAuthor.originalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            initialAuthor.originalName = initialAuthor.name
                        }
                        if let id = DatabaseManager.shared.upsertAuthor(initialAuthor) {
                            initialAuthor.id = id
                            onSave(initialAuthor)
                            dismiss()
                        } else { showError = true }
                    }
                    .fontWeight(.semibold)
                    .disabled(initialAuthor.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("未能保存", isPresented: $showError) { Button("好", role: .cancel) {} } message: {
                Text("可能已存在同名作者，请检查姓名后重试。")
            }
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        LabeledContent { TextField("选填", text: text).multilineTextAlignment(.trailing) } label: { Text(title).foregroundStyle(.secondary) }
    }

    private func enumPicker(_ label: String, selection: Binding<String>, values: [String]) -> some View {
        Picker(label, selection: selection) {
            Text("未设置").tag("")
            if !selection.wrappedValue.isEmpty, !values.contains(selection.wrappedValue) {
                Text(selection.wrappedValue).tag(selection.wrappedValue)
            }
            ForEach(values, id: \.self) { Text(LocalizedStringKey($0)).tag($0) }
        }
    }
}

private struct AuthorBookLinkView: View {
    @Environment(\.dismiss) private var dismiss
    let author: Author
    @State var role: BookContributionRole
    let onSave: () -> Void
    @State private var available: [Book] = []
    @State private var selected: Set<Int64> = []
    @State private var error = ""

    var body: some View {
        List {
            Section {
                Picker("关联身份", selection: $role) {
                    ForEach(BookContributionRole.allCases) { role in
                        Text("\(role.title)（\(role.personTitle)）").tag(role)
                    }
                }
            } footer: { Text("作品和译著分别关联，同一本书可以同时属于两类。") }
            if available.isEmpty {
                LibraryEmptyState(title: "没有可关联的书籍", message: "书房中的书籍已关联，或尚未添加其他藏书。", symbol: "checkmark.circle")
            }
            ForEach(available) { book in
                Button {
                    guard let id = book.id else { return }
                    if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                } label: {
                    HStack {
                        Text(book.title).foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: selected.contains(book.id ?? 0) ? "checkmark.circle.fill" : "circle")
                    }.padding(.vertical, 8)
                }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.red) }
        }
        .scrollContentBackground(.hidden).background(LibraryStyle.background)
        .navigationTitle("关联藏书").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("关联") {
                    guard let authorID = author.id else { return }
                    for book in available where selected.contains(book.id ?? 0) {
                        guard let id = book.id else { continue }
                        guard DatabaseManager.shared.upsertMapping(AuthorWorkMap(id: nil, authorId: authorID, mediaType: .book, itemId: id, itemDisplayName: book.title, role: role)) else {
                            error = "部分书籍未能关联，请重试。"; onSave(); return
                        }
                    }
                    onSave(); dismiss()
                }
                .disabled(selected.isEmpty)
            }
        }
        .onAppear { reloadAvailable() }
        .onChange(of: role) { _, _ in selected = []; reloadAvailable() }
    }

    private func reloadAvailable() {
        let db = DatabaseManager.shared
        let allBooks = db.fetchBooks()
        let ids = Set(db.booksLinked(to: author, role: role, in: allBooks).compactMap(\.id))
        available = allBooks.filter { !ids.contains($0.id ?? 0) }
    }
}
