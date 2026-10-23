import Foundation
import Combine

@MainActor
final class BooksViewModel: ObservableObject {
    @Published var items: [Book] = []
    @Published var authorEntries: [AuthorLibraryEntry] = []
    @Published var totalBookCount = 0
    @Published var query = ""
    @Published var lastError = ""
    @Published var importCandidates: [BookSearchCandidate] = []
    @Published var isSearchingImport = false

    private let db: DatabaseManager
    private let remote: any BookSearching

    init(db: DatabaseManager = .shared, remote: any BookSearching = RemoteSearchService()) {
        self.db = db
        self.remote = remote
    }

    func load() {
        let authors = db.fetchAuthors()
        let books = db.fetchBooks()
        let mappings = db.fetchMappings()
        totalBookCount = books.count
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        items = books.filter { keyword.isEmpty || SearchNormalizer.fuzzyMatch(keyword, candidate: [$0.title, $0.author, $0.translator, $0.isbn, $0.publisher, $0.authorCountry].joined(separator: " ")) }
        authorEntries = authors.map { AuthorLibraryEntry(author: $0, works: db.booksLinked(to: $0, role: .author, in: books, mappings: mappings), translations: db.booksLinked(to: $0, role: .translator, in: books, mappings: mappings)) }
            .filter { entry in
                keyword.isEmpty || SearchNormalizer.fuzzyMatch(keyword, candidate: [entry.author.name, entry.author.country, entry.author.originalName, entry.author.era, entry.author.biography, entry.books.map(\.title).joined(separator: " ")].joined(separator: " "))
            }
            .sorted { $0.author.name.localizedStandardCompare($1.author.name) == .orderedAscending }
    }

    @discardableResult
    func save(_ book: Book, updateAuthorMetadata: Bool = true) -> Bool {
        var book = book
        if book.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { book.isbn = "NOISBN-" + UUID().uuidString }
        guard db.upsertBook(book, updateAuthorMetadata: updateAuthorMetadata) else {
            lastError = "保存失败，请检查 ISBN 是否与已有书籍重复。"
            return false
        }
        lastError = ""
        load()
        return true
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            if let id = items[index].id {
                _ = db.deleteBook(id: id)
            }
        }
        load()
    }

    func deleteBook(id: Int64) {
        _ = db.deleteBook(id: id)
        load()
    }

    @discardableResult
    func importByISBN(_ isbn: String) async -> Bool {
        if let book = try? await remote.searchBook(byISBN: isbn), !book.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard !Task.isCancelled else { return false }
            return importBook(book)
        }
        guard !Task.isCancelled else { return false }
        lastError = "未找到图书信息，可手动补充书名和作者。"
        return false
    }

    func searchFuzzyImport(_ keyword: String) async {
        isSearchingImport = true
        defer { isSearchingImport = false }
        let candidates = (try? await remote.searchBooksFuzzy(query: keyword, limit: 20)) ?? []
        guard !Task.isCancelled else { return }
        importCandidates = candidates
        if candidates.isEmpty {
            lastError = "没有找到相关图书，请换个关键词，或手动录入。"
        } else {
            lastError = ""
        }
    }

    @discardableResult
    func importBook(_ book: Book) -> Bool {
        var value = book
        if value.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
            value.isbn = "NOISBN-\(suffix)"
        }
        return save(value, updateAuthorMetadata: false)
    }

    func loadImportCandidateDetail(_ candidate: BookSearchCandidate) async -> Book? {
        do {
            let detail = try await remote.fetchBookDetail(for: candidate)
            lastError = ""
            return detail
        } catch {
            lastError = "详情加载失败：\(error.localizedDescription)"
            return nil
        }
    }
}

@MainActor
final class MagazinesViewModel: ObservableObject {
    @Published var items: [Magazine] = []
    @Published var query = ""
    @Published var lastError = ""

    private let db = DatabaseManager.shared
    private let remote = RemoteSearchService()

    func load() {
        items = db.fetchMagazines(search: query)
    }

    func save(_ value: Magazine) {
        _ = db.upsertMagazine(value)
        load()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            if let id = items[index].id {
                _ = db.deleteMagazine(id: id)
            }
        }
        load()
    }

    func importByCode(_ code: String) async {
        do {
            if let item = try await remote.searchMagazine(byCode: code) {
                save(item)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

@MainActor
final class MusicViewModel: ObservableObject {
    @Published var items: [MusicRecord] = []
    @Published var query = ""
    @Published var lastError = ""

    private let db = DatabaseManager.shared
    private let remote = RemoteSearchService()

    func load() {
        items = db.fetchMusic(search: query)
    }

    func save(_ value: MusicRecord) {
        _ = db.upsertMusic(value)
        load()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            if let id = items[index].id {
                _ = db.deleteMusic(id: id)
            }
        }
        load()
    }

    func importByCode(_ code: String) async {
        do {
            if let item = try await remote.searchMusic(byCode: code) {
                save(item)
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}

@MainActor
final class AuthorsViewModel: ObservableObject {
    @Published var authors: [Author] = []
    @Published var mappings: [AuthorWorkMap] = []
    @Published var query = ""

    private let db = DatabaseManager.shared

    func load() {
        authors = db.fetchAuthors(search: query)
        mappings = db.fetchMappings()
    }

    func saveAuthor(_ author: Author) {
        _ = db.upsertAuthor(author)
        load()
    }

    func addMapping(authorId: Int64, mediaType: MediaType, itemId: Int64, displayName: String) {
        let map = AuthorWorkMap(id: nil, authorId: authorId, mediaType: mediaType, itemId: itemId, itemDisplayName: displayName)
        _ = db.upsertMapping(map)
        load()
    }
}
