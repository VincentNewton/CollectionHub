import Foundation

@MainActor
final class BooksViewModel: ObservableObject {
    @Published var items: [Book] = []
    @Published var query = ""
    @Published var lastError = ""
    @Published var importCandidates: [BookSearchCandidate] = []
    @Published var isSearchingImport = false

    private let db = DatabaseManager.shared
    private let remote = RemoteSearchService()

    func load() {
        items = db.fetchBooks(search: query)
    }

    func save(_ book: Book) {
        _ = db.upsertBook(book)
        load()
    }

    func delete(at offsets: IndexSet) {
        for index in offsets {
            if let id = items[index].id {
                _ = db.deleteBook(id: id)
            }
        }
        load()
    }

    func importByISBN(_ isbn: String) async {
        if let book = try? await remote.searchBook(byISBN: isbn) {
            importBook(book)
            lastError = ""
        } else {
            lastError = "未找到图书信息（可能部分数据源暂时不可用）"
        }
    }

    func searchFuzzyImport(_ keyword: String) async {
        isSearchingImport = true
        defer { isSearchingImport = false }
        let candidates = (try? await remote.searchBooksFuzzy(query: keyword)) ?? []
        importCandidates = candidates
        if candidates.isEmpty {
            lastError = "未检索到候选结果（可能部分数据源 TLS 不可用，请换关键词或稍后重试）"
        } else {
            lastError = ""
        }
    }

    func importBook(_ book: Book) {
        var value = book
        if value.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
            value.isbn = "NOISBN-\(suffix)"
        }
        save(value)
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
