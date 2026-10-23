// Standalone tests: compile with Entities, SearchNormalizer, DatabaseManager and CollectionViewModels.
// The app's network implementation is replaced below to keep these tests deterministic and offline.
import Foundation

struct RemoteSearchService: BookSearching {
    var result: Book? = nil
    var fail = false
    var delay = false
    func searchBook(byISBN isbn: String) async throws -> Book? {
        if delay { try await Task.sleep(nanoseconds: 50_000_000) }
        if fail { throw URLError(.notConnectedToInternet) }
        return result
    }
    func searchBooksFuzzy(query: String, limit: Int) async throws -> [BookSearchCandidate] { [] }
    func fetchBookDetail(for candidate: BookSearchCandidate) async throws -> Book { candidate.book }
    func searchMagazine(byCode code: String) async throws -> Magazine? { nil }
    func searchMusic(byCode code: String) async throws -> MusicRecord? { nil }
}

@main
struct LibraryFlowTests {
    @MainActor static func main() async {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CollectionHubTests-" + UUID().uuidString)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let db = DatabaseManager(databaseURL: folder.appendingPathComponent("test.sqlite"))
        let valid = "9780141036144"
        for input in [valid, "ISBN 978-0-14-103614-4", "https://example.com/books/" + valid, "0-14-103614-1", "080442957X"] {
            precondition(BookISBN.normalize(input) != nil, input)
        }
        for input in ["12345678", "9780141036145", "https://example.com/not-a-book", "", "0000000000000"] {
            precondition(BookISBN.normalize(input) == nil, input)
        }

        let missing = BooksViewModel(db: db, remote: RemoteSearchService())
        let notFound = await missing.importByISBN(valid)
        precondition(!notFound && db.fetchBooks().isEmpty && !missing.lastError.isEmpty)
        var fallback = Book.empty(isbn: valid)
        precondition(fallback.isbn == valid)
        fallback.title = "手动补充"
        precondition(missing.save(fallback))
        precondition(db.fetchBooks().first!.isbn == valid)
        precondition(db.deleteBook(id: db.fetchBooks().first!.id!))

        let offline = BooksViewModel(db: db, remote: RemoteSearchService(fail: true))
        let networkFailure = await offline.importByISBN(valid)
        precondition(!networkFailure && db.fetchBooks().isEmpty)

        var imported = Book.empty(isbn: valid)
        imported.title = "1984"
        imported.author = "[英]·乔治·奥威尔"
        imported.authorBio = "英国作家"
        let vm = BooksViewModel(db: db, remote: RemoteSearchService(result: imported))
        let firstImport = await vm.importByISBN(valid)
        precondition(firstImport && vm.items.count == 1)
        precondition(vm.items[0].author == "乔治·奥威尔" && vm.items[0].authorCountry == "英国")
        let repeatedImport = await vm.importByISBN(valid)
        precondition(repeatedImport && db.fetchBooks().count == 1)

        var author = db.fetchAuthors().first { $0.name == "乔治·奥威尔" }!
        let originalID = author.id!
        author.name = "奥威尔"
        author.originalName = "George Orwell"
        author.representativeWorks = "1984、动物农场"
        precondition(db.upsertAuthor(author) == originalID)
        precondition(db.fetchAuthors().filter { $0.id == originalID }.count == 1)
        precondition(!db.fetchAuthors().contains { $0.name == "乔治·奥威尔" })
        let linked = db.booksLinked(to: author)
        precondition(linked.count == 1 && linked[0].author == "奥威尔")

        var other = Book.empty(isbn: "other")
        other.title = "另一位作者的书"
        other.author = "其他作者"
        precondition(db.upsertBook(other))
        let otherBook = db.fetchBooks().first { $0.isbn == "other" }!
        precondition(db.upsertMapping(AuthorWorkMap(id: nil, authorId: originalID, mediaType: .book, itemId: otherBook.id!, itemDisplayName: otherBook.title)))
        precondition(db.upsertMapping(AuthorWorkMap(id: nil, authorId: originalID, mediaType: .book, itemId: linked[0].id!, itemDisplayName: linked[0].title)))
        precondition(db.booksLinked(to: author).count == 2) // Direct link and mapping are deduplicated.
        vm.load()
        precondition(vm.authorEntries.first { $0.author.id == originalID }!.books.count == 2)
        vm.query = "George Orwell"
        vm.load()
        precondition(vm.authorEntries.count == 1)
        vm.query = "1984"
        vm.load()
        precondition(vm.items.count == 1)

        var noISBN = Book.empty()
        noISBN.title = "没有 ISBN 的藏书"
        precondition(vm.save(noISBN))
        precondition(db.fetchBooks().contains { $0.title == noISBN.title && $0.isbn.hasPrefix("NOISBN-") })

        let canceled = BooksViewModel(db: db, remote: RemoteSearchService(result: .empty(isbn: "cancel"), delay: true))
        let task = Task { await canceled.importByISBN(valid) }
        task.cancel()
        let canceledImport = await task.value
        precondition(!canceledImport && !db.fetchBooks().contains { $0.isbn == "cancel" })
        let legacyURL = folder.appendingPathComponent("legacy.sqlite")
        let legacy = DatabaseManager(databaseURL: legacyURL)
        precondition(legacy.execute(sql: "INSERT INTO authors (id, name, country, biography) VALUES (1, '[英] 奥威尔', '', '旧版生平'), (2, '奥威尔', '英', '已有资料')"))
        precondition(legacy.execute(sql: "INSERT INTO books (isbn, title, author, author_id) VALUES ('legacy', '旧书', '[英] 奥威尔', 1)"))
        precondition(legacy.upsertMapping(AuthorWorkMap(id: nil, authorId: 1, mediaType: .book, itemId: 1, itemDisplayName: "旧书")))
        let migrated = DatabaseManager(databaseURL: legacyURL)
        let merged = migrated.fetchAuthors()
        precondition(merged.count == 1 && merged[0].country == "英国")
        precondition(merged[0].biography.contains("旧版生平") && merged[0].biography.contains("已有资料"))
        precondition(migrated.fetchBooks().first!.authorID == 2)
        precondition(migrated.fetchMappings().first!.authorId == 2)
        precondition(migrated.booksLinked(to: merged[0]).count == 1)
        precondition(DatabaseManager(databaseURL: legacyURL).fetchAuthors().count == 1)
        let rolesDB = DatabaseManager(databaseURL: folder.appendingPathComponent("roles.sqlite"))
        var translated = Book.empty(isbn: "translated")
        translated.title = "译著测试"
        translated.author = "[英] 原作者"
        translated.translator = "[中] 译者甲"
        precondition(rolesDB.upsertBook(translated))
        let rolesVM = BooksViewModel(db: rolesDB, remote: RemoteSearchService())
        rolesVM.load()
        var translator = rolesDB.fetchAuthors().first { $0.name == "译者甲" }!
        let writer = rolesDB.fetchAuthors().first { $0.name == "原作者" }!
        let translation = rolesDB.fetchBooks().first!
        precondition(translation.authorID == writer.id && translation.translatorID == translator.id)
        precondition(rolesVM.authorEntries.first { $0.author.id == translator.id }!.translations.count == 1)
        precondition(rolesVM.authorEntries.first { $0.author.id == translator.id }!.works.isEmpty)
        precondition(rolesDB.booksLinked(to: writer, role: .author).count == 1)
        precondition(rolesDB.booksLinked(to: writer, role: .translator).isEmpty)
        translator.name = "译者改名"
        precondition(rolesDB.upsertAuthor(translator) == translator.id)
        precondition(rolesDB.fetchBooks().first!.translator == "译者改名")
        precondition(rolesDB.booksLinked(to: translator, role: .translator).count == 1)
        let additionalRole = AuthorWorkMap(id: nil, authorId: translator.id!, mediaType: .book, itemId: translation.id!, itemDisplayName: translation.title, role: .author)
        precondition(rolesDB.upsertMapping(additionalRole))
        precondition(rolesDB.upsertMapping(additionalRole))
        let translationMap = AuthorWorkMap(id: nil, authorId: translator.id!, mediaType: .book, itemId: translation.id!, itemDisplayName: translation.title, role: .translator)
        precondition(rolesDB.upsertMapping(translationMap))
        precondition(rolesDB.fetchMappings(authorId: translator.id).count == 2)
        precondition(rolesDB.booksLinked(to: translator, role: .author).count == 1)
        precondition(rolesDB.booksLinked(to: translator, role: .translator).count == 1)
        rolesVM.load()
        let dualEntry = rolesVM.authorEntries.first { $0.author.id == translator.id }!
        precondition(dualEntry.works.count == 1 && dualEntry.translations.count == 1 && dualEntry.books.count == 1)
        rolesVM.query = "译者改名"
        rolesVM.load()
        precondition(rolesVM.items.count == 1 && rolesVM.authorEntries.count == 1)
        let reopenedRoles = DatabaseManager(databaseURL: folder.appendingPathComponent("roles.sqlite"))
        precondition(reopenedRoles.booksLinked(to: translator, role: .translator).count == 1)
        precondition(reopenedRoles.booksLinked(to: translator, role: .author).count == 1)
        var changedTranslator = reopenedRoles.fetchBooks().first!
        changedTranslator.translator = "译者乙"
        precondition(reopenedRoles.upsertBook(changedTranslator))
        let replacement = reopenedRoles.fetchAuthors().first { $0.name == "译者乙" }!
        precondition(reopenedRoles.booksLinked(to: replacement, role: .translator).count == 1)

        let oldRolesURL = folder.appendingPathComponent("old-roles.sqlite")
        let oldRoles = DatabaseManager(databaseURL: oldRolesURL)
        precondition(oldRoles.execute(sql: "DROP TABLE author_work_map"))
        precondition(oldRoles.execute(sql: "CREATE TABLE author_work_map (id INTEGER PRIMARY KEY, author_id INTEGER, media_type TEXT, item_id INTEGER, item_display_name TEXT)"))
        precondition(oldRoles.execute(sql: "INSERT INTO authors (id, name) VALUES (1, '旧作者'), (2, '旧译者')"))
        precondition(oldRoles.execute(sql: "INSERT INTO books (id, isbn, title, author, translator) VALUES (1, 'old-role', '旧译著', '旧作者', '旧译者')"))
        precondition(oldRoles.execute(sql: "INSERT INTO author_work_map VALUES (1, 2, 'book', 1, '旧译著')"))
        let upgradedRoles = DatabaseManager(databaseURL: oldRolesURL)
        let oldTranslator = upgradedRoles.fetchAuthors().first { $0.name == "旧译者" }!
        precondition(upgradedRoles.fetchMappings().first!.role == .translator)
        precondition(upgradedRoles.booksLinked(to: oldTranslator, role: .author).isEmpty)
        precondition(upgradedRoles.booksLinked(to: oldTranslator, role: .translator).count == 1)
        print("Passed library flows, author/translator role separation, rename/search, duplicate links and legacy role migration checks")
    }
}
