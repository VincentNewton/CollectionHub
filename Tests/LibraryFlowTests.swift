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
    func searchBooksPage(query: String, cursor: BookSearchCursor?) async throws -> BookSearchPage { BookSearchPage(candidates: [], nextCursor: nil) }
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
        let vm = BooksViewModel(db: db, remote: RemoteSearchService(result: imported))
        let firstImport = await vm.importByISBN(valid)
        precondition(firstImport && vm.items.count == 1)
        precondition(vm.items[0].author == "乔治·奥威尔")
        precondition(db.fetchAuthors().first { $0.name == "乔治·奥威尔" }?.country == "英国")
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

        let organize = BooksViewModel(db: rolesDB, remote: RemoteSearchService())
        organize.load()
        let selected = Set(organize.items.compactMap(\.id))
        organize.updateSelection(selected, tags: ["科幻", "书单"], status: .reading)
        organize.updateSelection(selected, tags: ["科幻"])
        let persisted = DatabaseManager(databaseURL: folder.appendingPathComponent("roles.sqlite")).fetchBooks().first!
        precondition(persisted.readingStatus == .reading && persisted.tags.isEmpty)
        var fullText = persisted
        fullText.summary = "仅出现在内容简介中的关键词"
        precondition(organize.save(fullText))
        organize.query = "内容简介"
        organize.load()
        precondition(organize.items.count == 1)
        precondition(SearchNormalizer.fuzzyMatch("独有摘要", candidate: Magazine(id: nil, name: "刊物", serialNumber: "", edition: "", summary: "独有摘要").searchableText))
        precondition(SearchNormalizer.fuzzyMatch("交响曲", candidate: MusicRecord(id: nil, title: "唱片", coverImageURL: "", creator: "", works: ["交响曲"], medium: "", uniqueCode: "", ispfRoute: "").searchableText))
        precondition(SearchNormalizer.fuzzyMatch("皮埃爾·布爾迪厄", candidate: "皮埃尔·布尔迪厄"))
        organize.updateSelection(selected, remove: true)
        precondition(rolesDB.fetchBooks().isEmpty)
        let searchURL = folder.appendingPathComponent("search.sqlite")
        let searchDB = DatabaseManager(databaseURL: searchURL)
        precondition(searchDB.isFullTextSearchAvailable, "FTS5 must be available on the test platform")
        let literature = BookCategoryDimension(id: "literature", name: "语言文学类", parentID: nil, level: 1)
        let scienceFiction = BookCategoryDimension(id: "science-fiction", name: "科幻小说", parentID: literature.id, level: 2)
        let universe = BookCategoryDimension(id: "universe-literature", name: "宇宙文学", parentID: scienceFiction.id, level: 3)
        let updated = BookCategoryDimension(id: "updated-tag", name: "更新标签", parentID: scienceFiction.id, level: 3)
        for dimension in [literature, scienceFiction, universe, updated] { precondition(searchDB.upsertCategoryDimension(dimension)) }
        let dimensionMap = Dictionary(uniqueKeysWithValues: [literature, scienceFiction, universe, updated].map { ($0.id, $0) })
        let sampleCategory = BookCategoryAssignment(majorID: literature.id, secondaryID: scienceFiction.id, tertiaryID: universe.id, isPrimary: true)
        precondition(sampleCategory.displayName(using: dimensionMap) == "语言文学类 > 科幻小说 > 宇宙文学")
        var exact = Book.empty(isbn: "fts-exact")
        exact.title = "三体"
        exact.author = "旧名检索"
        exact.categories = [BookCategoryAssignment(majorID: literature.id, secondaryID: scienceFiction.id, tertiaryID: universe.id, isPrimary: true)]
        precondition(searchDB.upsertBook(exact))
        var description = Book.empty(isbn: "fts-description")
        description.title = "阅读笔记"
        description.summary = "三体讲述宇宙文明"
        precondition(searchDB.upsertBook(description))
        var titled = Book.empty(isbn: "fts-title")
        titled.title = "三体故事"
        precondition(searchDB.upsertBook(titled))
        precondition(searchDB.upsertMagazine(Magazine(id: nil, name: "科学世界", serialNumber: "fts-magazine", edition: "月刊", summary: "三体与宇宙文明")))
        precondition(searchDB.upsertMusic(MusicRecord(id: nil, title: "三体配乐", coverImageURL: "", creator: "乐团", works: ["星际回响"], medium: "黑胶", uniqueCode: "fts-music", ispfRoute: "")))
        let ranked = searchDB.searchCollection("三体")
        precondition(ranked.count == 5 && ranked.first!.title == "三体")
        precondition(Set(ranked.map(\.mediaType)).count == 3)
        let bookHits = searchDB.fetchBooks(search: "三体")
        precondition(bookHits.map(\.title) == ["三体", "三体故事", "阅读笔记"], "Title matches should outrank summary matches")
        precondition(searchDB.searchCollection("三體").map(\.id) == ranked.map(\.id))
        precondition(searchDB.searchCollection("santi").contains { $0.title == "三体" })
        precondition(searchDB.searchCollection("宇宙 文学").contains { $0.title == "三体" })
        precondition(searchDB.searchCollection("体").count == 5)
        precondition(searchDB.fetchMagazines(search: "宇宙").count == 1)
        precondition(searchDB.fetchMusic(search: "星际").count == 1)
        for query in ["", "   ", "\"() : -*", "\" OR *", "' ; DROP TABLE books --"] {
            _ = searchDB.searchCollection(query)
        }
        precondition(searchDB.fetchBooks().count == 3)
        var renamed = searchDB.fetchAuthors().first { $0.name == "旧名检索" }!
        renamed.name = "新名检索"
        renamed.country = "冰岛"
        precondition(searchDB.upsertAuthor(renamed) != nil)
        precondition(searchDB.searchCollection("旧名检索").isEmpty)
        precondition(searchDB.searchCollection("新名检索").count == 1)
        precondition(searchDB.searchCollection("冰岛").count == 1)
        var edit = searchDB.fetchBooks().first { $0.isbn == "fts-exact" }!
        edit.categories = [BookCategoryAssignment(majorID: literature.id, secondaryID: scienceFiction.id, tertiaryID: updated.id, isPrimary: true)]
        edit.readingStatus = .read
        precondition(searchDB.upsertBook(edit))
        precondition(searchDB.searchCollection("宇宙文学").isEmpty)
        precondition(searchDB.searchCollection("更新标签 已读").count == 1)
        precondition(searchDB.execute(sql: "BEGIN IMMEDIATE TRANSACTION"))
        edit.summary = "事务回滚关键词"
        precondition(searchDB.upsertBook(edit))
        precondition(searchDB.searchCollection("事务回滚关键词").count == 1)
        precondition(searchDB.execute(sql: "ROLLBACK"))
        precondition(searchDB.searchCollection("事务回滚关键词").isEmpty)
        let magazine = searchDB.fetchMagazines().first!
        precondition(searchDB.deleteMagazine(id: magazine.id!))
        precondition(searchDB.searchCollection("科学世界").isEmpty)
        precondition(searchDB.deleteMusic(id: searchDB.fetchMusic().first!.id!))
        precondition(searchDB.searchCollection("星际回响").isEmpty)
        let reopenedSearch = DatabaseManager(databaseURL: searchURL)
        precondition(reopenedSearch.isFullTextSearchAvailable && reopenedSearch.searchCollection("三体").count == 3)
        precondition(reopenedSearch.rebuildSearchIndex())
        precondition(reopenedSearch.searchCollection("三体").count == 3)
        // Simulate upgrading a library that has no search schema yet.
        for table in ["books", "magazines", "music_records"] {
            for action in ["insert", "update", "delete"] {
                precondition(searchDB.execute(sql: "DROP TRIGGER search_\(table)_\(action)"))
            }
        }
        for action in ["update", "delete"] { precondition(searchDB.execute(sql: "DROP TRIGGER search_authors_\(action)")) }
        precondition(searchDB.execute(sql: "DROP TABLE collection_search; DROP TABLE search_metadata; DROP VIEW collection_search_source"))
        let backfilled = DatabaseManager(databaseURL: searchURL)
        precondition(backfilled.rebuildSearchIndex())
        precondition(backfilled.isFullTextSearchAvailable && backfilled.searchCollection("三体").count == 3)
        precondition(backfilled.searchCollection("更新标签 已读").count == 1)
        precondition(backfilled.removeCategoryReferences(ids: [updated.id]))
        let categoryCleaned = backfilled.fetchBooks().first { $0.isbn == "fts-exact" }!
        precondition(categoryCleaned.categories.isEmpty)
        precondition(backfilled.searchCollection("更新标签").isEmpty)
        precondition(backfilled.deleteBook(id: edit.id!))
        precondition(backfilled.searchCollection("更新标签").isEmpty)
        let peopleURL = folder.appendingPathComponent("people.sqlite")
        let peopleDB = DatabaseManager(databaseURL: peopleURL)
        var coauthored = Book.empty(isbn: "people")
        coauthored.title = "合著与合译"
        coauthored.author = "[英] 作者甲 / 作者乙"
        coauthored.translator = "沈国华 / 钱培鑫 / 曹德明"
        precondition(peopleDB.upsertBook(coauthored))
        let people = peopleDB.fetchBooks().first!
        precondition(people.authorNames == ["作者甲", "作者乙"])
        precondition(people.translatorNames == ["沈国华", "钱培鑫", "曹德明"])
        for name in people.authorNames + people.translatorNames {
            let person = peopleDB.fetchAuthors().first { $0.name == name }!
            let role: BookContributionRole = people.authorNames.contains(name) ? .author : .translator
            precondition(peopleDB.booksLinked(to: person, role: role).count == 1)
            precondition(peopleDB.booksLinked(to: person, role: role == .author ? .translator : .author).isEmpty)
        }
        var secondTranslator = peopleDB.fetchAuthors().first { $0.name == "钱培鑫" }!
        secondTranslator.name = "译者改名测试"
        precondition(peopleDB.upsertAuthor(secondTranslator) != nil)
        precondition(peopleDB.fetchBooks().first!.translatorNames == ["沈国华", "译者改名测试", "曹德明"])
        precondition(peopleDB.searchCollection("译者改名测试").count == 1)
        precondition(peopleDB.searchCollection("钱培鑫").isEmpty)
        var revised = peopleDB.fetchBooks().first!
        revised.translatorNames = ["曹德明", "沈国华"]
        precondition(peopleDB.upsertBook(revised))
        precondition(peopleDB.booksLinked(to: secondTranslator, role: .translator).isEmpty)
        let reopenedPeople = DatabaseManager(databaseURL: peopleURL)
        precondition(reopenedPeople.fetchBooks().first!.translatorNames == ["曹德明", "沈国华"])
        precondition(reopenedPeople.fetchBooks().first!.authorNames == ["作者甲", "作者乙"])
        // Author & translator FTS search checks
        precondition(reopenedPeople.searchAuthors("作者甲").count == 1)
        precondition(reopenedPeople.searchAuthors("作者甲", role: .author).count == 1)
        precondition(reopenedPeople.searchAuthors("作者甲", role: .translator).isEmpty)
        precondition(reopenedPeople.searchAuthors("曹德明", role: .translator).count == 1)
        precondition(reopenedPeople.searchAuthors("caodeming", role: .translator).count == 1)
        precondition(reopenedPeople.searchAuthors("曹德明", role: .author).isEmpty)
        precondition(reopenedPeople.searchAuthors("英國", role: .author).count == 1)
        // Orphan author cleanup: preserve linked authors/translators, remove unlinked ones
        let orphanID = reopenedPeople.upsertAuthor(Author(id: nil, name: "无作品孤立作者", country: "中国", originalName: "", biography: "", representativeWorks: ""))
        precondition(orphanID != nil)
        precondition(reopenedPeople.orphanAuthorCount() == 2) // secondTranslator (unlinked after revise) + 无作品孤立作者
        let deletedOrphans = reopenedPeople.deleteOrphanAuthors()
        precondition(deletedOrphans == 2)
        precondition(reopenedPeople.orphanAuthorCount() == 0)
        precondition(!reopenedPeople.fetchAuthors().contains { $0.name == "无作品孤立作者" })
        precondition(reopenedPeople.searchAuthors("无作品孤立作者").isEmpty)
        precondition(reopenedPeople.fetchAuthors().contains { $0.name == "作者甲" })
        precondition(reopenedPeople.fetchAuthors().contains { $0.name == "曹德明" })
        precondition(reopenedPeople.deleteBook(id: people.id!))
        precondition(reopenedPeople.orphanAuthorCount() == 4) // 作者甲, 作者乙, 曹德明, 沈国华
        precondition(reopenedPeople.deleteOrphanAuthors() == 4)
        precondition(reopenedPeople.fetchAuthors().isEmpty)
        precondition(reopenedPeople.clearBookData())
        precondition(reopenedPeople.fetchBooks().isEmpty && reopenedPeople.fetchAuthors().isEmpty)
        precondition(reopenedPeople.searchAuthors("曹德明").isEmpty)
        print("Passed ordered coauthor/translator lists, role links, secondary rename/search, removal and persistence")
        print("Passed FTS5 ranking, Chinese/simplified/traditional/pinyin search, cross-media results, index sync, rollback, rebuild and legacy backfill checks")
        print("Passed library flows, author/translator role separation, rename/search and duplicate links")
    }
}
