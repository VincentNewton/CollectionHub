import Foundation
import Combine

@MainActor
final class BooksViewModel: ObservableObject {
    @Published var items: [Book] = []
    @Published var people: [Author] = []
    @Published var publishers: [String] = []
    @Published var tags: [String] = []
    @Published var categoryDimensions: [BookCategoryDimension] = []
    @Published var categoryDimensionMap: [String: BookCategoryDimension] = [:]
    @Published var countryCounts: [String: Int] = [:]
    @Published var publisherCounts: [String: Int] = [:]
    @Published var authorCountries: [String: String] = [:]
    @Published var authorEntries: [AuthorLibraryEntry] = []
    @Published var authorCountryOptions: [String] = []
    @Published var authorEraOptions: [String] = []
    @Published var authorInitialOptions: [String] = []
    @Published var totalBookCount = 0
    @Published var totalAuthorCount = 0
    @Published var query = ""
    @Published var lastError = ""
    @Published var importCandidates: [BookSearchCandidate] = []
    @Published var isSearchingImport = false
    @Published private(set) var hasMoreImportResults = false
    private var importQuery = ""
    private var importCursor: BookSearchCursor?
    private var importGeneration = UUID()
    private var allBooks: [Book] = []
    private var allAuthorEntries: [AuthorLibraryEntry] = []

    private let db: DatabaseManager
    private let remote: any BookSearching

    init(db: DatabaseManager = .shared, remote: any BookSearching = RemoteSearchService()) {
        self.db = db
        self.remote = remote
    }

    func load() {
        let authors = db.fetchAuthors()
        let books = db.fetchBooks()
        categoryDimensions = db.fetchCategoryDimensions()
        categoryDimensionMap = Dictionary(uniqueKeysWithValues: categoryDimensions.map { ($0.id, $0) })
        let mappings = db.fetchMappings() + db.fetchBookContributorMappings()
        allBooks = books
        totalBookCount = books.count
        people = authors.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        authorCountries = authors.reduce(into: [:]) { result, author in
            guard !author.country.isEmpty else { return }
            result[author.name] = author.country
            if !author.originalName.isEmpty { result[author.originalName] = author.country }
        }
        publishers = Array(Set(books.map(\.publisher).filter { !$0.isEmpty }))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        publisherCounts = Dictionary(grouping: books.map(\.publisher).filter { !$0.isEmpty }, by: { $0 })
            .mapValues(\.count)
        tags = []
        countryCounts = Dictionary(grouping: books.compactMap { book in
            book.authorNames.lazy.compactMap { self.authorCountries[$0] }.first { !$0.isEmpty }
        }, by: { $0 }).mapValues(\.count)
        allAuthorEntries = Self.makeAuthorEntries(authors: authors, books: books, mappings: mappings)
            .sorted { $0.sortKey < $1.sortKey }
        totalAuthorCount = allAuthorEntries.count
        authorCountryOptions = Array(Set(allAuthorEntries.map(\.author.country).filter { !$0.isEmpty }))
            .sorted { AlphabeticalSortKey.key(for: $0) < AlphabeticalSortKey.key(for: $1) }
        authorEraOptions = Array(Set(allAuthorEntries.map(\.author.era).filter { !$0.isEmpty }))
            .sorted { AlphabeticalSortKey.key(for: $0) < AlphabeticalSortKey.key(for: $1) }
        authorInitialOptions = Array(Set(allAuthorEntries.map(\.initial).filter { !$0.isEmpty })).sorted()
        applySearch(includeAuthors: true)
    }

    func applySearch(includeAuthors: Bool) {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        items = keyword.isEmpty ? allBooks : db.fetchBooks(search: keyword)
        guard includeAuthors else {
            authorEntries = allAuthorEntries
            return
        }
        if keyword.isEmpty {
            authorEntries = allAuthorEntries
        } else {
            let hits = db.searchAuthors(keyword)
            authorEntries = Self.orderedAuthorEntries(from: hits, lookup: allAuthorEntries)
        }
    }

    func applySearchAsync(includeAuthors: Bool) async {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if keyword.isEmpty {
            items = allBooks
            authorEntries = allAuthorEntries
            return
        }
        let database = db
        let (booksResult, authorHits) = await Task.detached(priority: .userInitiated) {
            let books = database.fetchBooks(search: keyword)
            let authors = includeAuthors ? database.searchAuthors(keyword) : []
            return (books, authors)
        }.value
        guard !Task.isCancelled,
              keyword == query.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
        items = booksResult
        guard includeAuthors else {
            authorEntries = allAuthorEntries
            return
        }
        authorEntries = Self.orderedAuthorEntries(from: authorHits, lookup: allAuthorEntries)
    }

    private static func orderedAuthorEntries(from hits: [AuthorSearchHit], lookup: [AuthorLibraryEntry]) -> [AuthorLibraryEntry] {
        let entriesByID = Dictionary(uniqueKeysWithValues: lookup.compactMap { entry in
            entry.author.id.map { ($0, entry) }
        })
        return hits.compactMap { entriesByID[$0.authorID] }
    }

    static func makeAuthorEntries(authors: [Author], books: [Book], mappings: [AuthorWorkMap]) -> [AuthorLibraryEntry] {
        let booksByID = Dictionary(uniqueKeysWithValues: books.compactMap { book in book.id.map { ($0, book) } })
        var authored: [Int64: [Book]] = [:]
        var translated: [Int64: [Book]] = [:]

        for book in books {
            if let authorID = book.authorID { authored[authorID, default: []].append(book) }
            if let translatorID = book.translatorID { translated[translatorID, default: []].append(book) }
        }
        for mapping in mappings where mapping.mediaType == .book {
            guard let book = booksByID[mapping.itemId] else { continue }
            switch mapping.role {
            case .author:
                if authored[mapping.authorId]?.contains(where: { $0.id == book.id }) != true {
                    authored[mapping.authorId, default: []].append(book)
                }
            case .translator:
                if translated[mapping.authorId]?.contains(where: { $0.id == book.id }) != true {
                    translated[mapping.authorId, default: []].append(book)
                }
            }
        }

        return authors.map { author in
            guard let id = author.id else { return AuthorLibraryEntry(author: author, works: [], translations: []) }
            return AuthorLibraryEntry(author: author, works: authored[id] ?? [], translations: translated[id] ?? [])
        }
    }

    @discardableResult
    func save(_ book: Book) -> Bool {
        var book = book
        if book.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { book.isbn = "NOISBN-" + UUID().uuidString }
        guard db.upsertBook(book) else {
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

    func updateSelection(_ ids: Set<Int64>, tags: [String] = [], status: ReadingStatus? = nil, remove: Bool = false) {
        lastError = ""
        for var book in db.fetchBooks() where book.id.map(ids.contains) == true {
            if remove {
                if !db.deleteBook(id: book.id!) { lastError = "部分书籍取消收藏失败，请重试。" }
            } else {
                if let status { book.readingStatus = status }
                if !db.upsertBook(book) { lastError = "部分书籍更新失败，请重试。" }
            }
        }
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

    func resetImportSearch() {
        importGeneration = UUID()
        importQuery = ""
        importCursor = nil
        importCandidates = []
        hasMoreImportResults = false
        isSearchingImport = false
        lastError = ""
    }

    func searchFuzzyImport(_ keyword: String) async {
        resetImportSearch()
        importQuery = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !importQuery.isEmpty else { return }
        await fetchImportPage()
    }

    func loadMoreImportResults() async {
        guard hasMoreImportResults, !isSearchingImport else { return }
        await fetchImportPage()
    }

    private func fetchImportPage() async {
        let generation = importGeneration
        let cursor = importCursor
        isSearchingImport = true
        lastError = ""
        defer { if generation == importGeneration { isSearchingImport = false } }
        do {
            let page = try await remote.searchBooksPage(query: importQuery, cursor: cursor)
            guard !Task.isCancelled, generation == importGeneration else { return }
            var seen = Set(importCandidates.map { $0.book.detailURL })
            let unique = page.candidates.filter { seen.insert($0.book.detailURL).inserted }
            importCandidates += unique
            // A repeated page must not create an endless load-more loop.
            hasMoreImportResults = !unique.isEmpty && page.nextCursor != nil && page.nextCursor != cursor
            importCursor = hasMoreImportResults ? page.nextCursor : nil
            if importCandidates.isEmpty { lastError = "没有找到相关图书，请换个关键词，或手动录入。" }
        } catch {
            guard !Task.isCancelled, generation == importGeneration else { return }
            lastError = "豆瓣搜索失败：\(error.localizedDescription)"
            // Keep the cursor and loaded results so the same page can be retried.
        }
    }

    @discardableResult
    func importBook(_ book: Book) -> Bool {
        var value = book
        if value.isbn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
            value.isbn = "NOISBN-\(suffix)"
        }
        return save(value)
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
