import Foundation
import SQLite3

final class DatabaseManager {
    static let shared = DatabaseManager()

    private var db: OpaquePointer?
    private(set) var isFullTextSearchAvailable = false

    init(databaseURL: URL? = nil) {
        openDatabase(at: databaseURL)
        registerSearchFunctions()
        createTablesIfNeeded()
        // Startup must never perform a full rebuild on the main thread. Until an
        // import or manual rebuild completes, search falls back to stored data.
        configureSearchIndex(rebuildIfNeeded: false)
    }

    deinit {
        sqlite3_close(db)
    }

    private func openDatabase(at overrideURL: URL?) {
        do {
            let url = try overrideURL ?? databaseURL()
            if sqlite3_open(url.path, &db) != SQLITE_OK {
                throw NSError(domain: "db", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot open DB"]) 
            }
            sqlite3_busy_timeout(db, 30_000)
        } catch {
            assertionFailure("DB open failed: \(error)")
        }
    }

    private func databaseURL() throws -> URL {
        let fm = FileManager.default
        let appSupport = try fm.url(for: .applicationSupportDirectory,
                                    in: .userDomainMask,
                                    appropriateFor: nil,
                                    create: true)
        let folder = appSupport.appendingPathComponent("CollectionHub", isDirectory: true)
        if !fm.fileExists(atPath: folder.path) {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        var mutable = folder
        try mutable.setResourceValues(values)
        return folder.appendingPathComponent("collection_hub.sqlite")
    }

    private func createTablesIfNeeded() {
        let sql = """
        CREATE TABLE IF NOT EXISTS books (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            isbn TEXT UNIQUE NOT NULL,
            title TEXT NOT NULL,
            detail_url TEXT,
            cover_url TEXT,
            author TEXT,
            translator TEXT,
            publisher TEXT,
            price TEXT,
            page_count TEXT,
            publish_date TEXT,
            publication_date TEXT,
            summary TEXT,
            tags TEXT,
            normalized TEXT,
            author_id INTEGER,
            translator_id INTEGER,
            reading_status TEXT NOT NULL DEFAULT '未读'
        );
        CREATE TABLE IF NOT EXISTS magazines (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            serial_number TEXT UNIQUE NOT NULL,
            edition TEXT,
            summary TEXT,
            normalized TEXT
        );
        CREATE TABLE IF NOT EXISTS music_records (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            cover_url TEXT,
            creator TEXT,
            works TEXT,
            medium TEXT,
            unique_code TEXT UNIQUE NOT NULL,
            ispf_route TEXT,
            normalized TEXT
        );
        CREATE TABLE IF NOT EXISTS authors (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL,
            country TEXT,
            original_name TEXT,
            biography TEXT,
            representative_works TEXT,
            era TEXT,
            normalized TEXT
        );
        CREATE TABLE IF NOT EXISTS author_work_map (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            author_id INTEGER NOT NULL,
            media_type TEXT NOT NULL,
            item_id INTEGER NOT NULL,
            item_display_name TEXT,
            role TEXT NOT NULL DEFAULT 'author',
            FOREIGN KEY(author_id) REFERENCES authors(id) ON DELETE CASCADE
        );
        CREATE TABLE IF NOT EXISTS book_contributors (
            book_id INTEGER NOT NULL,
            author_id INTEGER NOT NULL,
            role TEXT NOT NULL,
            position INTEGER NOT NULL,
            PRIMARY KEY (book_id, role, position),
            UNIQUE (book_id, role, author_id)
        );
        CREATE TABLE IF NOT EXISTS book_categories (
            book_id INTEGER NOT NULL,
            major_id TEXT NOT NULL,
            secondary_id TEXT NOT NULL DEFAULT '',
            tertiary_id TEXT NOT NULL DEFAULT '',
            is_primary INTEGER NOT NULL DEFAULT 0,
            position INTEGER NOT NULL,
            PRIMARY KEY (book_id, position),
            UNIQUE (book_id, major_id, secondary_id, tertiary_id),
            FOREIGN KEY(book_id) REFERENCES books(id) ON DELETE CASCADE
        );
        CREATE TABLE IF NOT EXISTS category_dimensions (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            parent_id TEXT,
            level INTEGER NOT NULL
        );
        CREATE INDEX IF NOT EXISTS book_categories_path ON book_categories(major_id, secondary_id, tertiary_id);
        CREATE INDEX IF NOT EXISTS book_categories_book ON book_categories(book_id, is_primary);
        CREATE INDEX IF NOT EXISTS contributors_author ON book_contributors(author_id, role);
        """
        _ = execute(sql: sql)
        restoreTranslatorLinksFromBookColumns()
    }

    // Older imports kept the visible translator string on books but did not
    // populate the contributor relation. Rebuild only missing translator links
    // so existing translator data remains searchable and selectable.
    private func restoreTranslatorLinksFromBookColumns() {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id, translator FROM books WHERE TRIM(COALESCE(translator, '')) <> ''", -1, &statement, nil) == SQLITE_OK else { return }
        var rows: [(Int64, String)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            rows.append((sqlite3_column_int64(statement, 0), colString(statement, index: 1)))
        }
        sqlite3_finalize(statement)
        for (bookID, rawValue) in rows {
            var check: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT 1 FROM book_contributors WHERE book_id = ? AND role = 'translator' LIMIT 1", -1, &check, nil) == SQLITE_OK else { continue }
            bind(bookID, at: 1, check)
            let alreadyLinked = sqlite3_step(check) == SQLITE_ROW
            sqlite3_finalize(check)
            if alreadyLinked { continue }
            let names = rawValue.components(separatedBy: CharacterSet(charactersIn: "/；;、，,")).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            for (position, rawName) in names.enumerated() {
                let identity = AuthorIdentity.parse(rawName)
                guard let authorID = ensureAuthor(named: identity.name, biography: "", country: identity.country, era: identity.era) else { continue }
                var insert: OpaquePointer?
                guard sqlite3_prepare_v2(db, "INSERT OR IGNORE INTO book_contributors (book_id, author_id, role, position) VALUES (?, ?, 'translator', ?)", -1, &insert, nil) == SQLITE_OK else { continue }
                bind(bookID, at: 1, insert); bind(authorID, at: 2, insert); bind(Int64(position), at: 3, insert)
                _ = sqlite3_step(insert)
                sqlite3_finalize(insert)
            }
        }
    }

    func fetchCategoryDimensions() -> [BookCategoryDimension] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id, name, parent_id, level FROM category_dimensions ORDER BY level, id", -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        var result: [BookCategoryDimension] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(BookCategoryDimension(id: colString(statement, index: 0), name: colString(statement, index: 1), parentID: sqlite3_column_type(statement, 2) == SQLITE_NULL ? nil : colString(statement, index: 2), level: Int(sqlite3_column_int(statement, 3))))
        }
        return result
    }

    @discardableResult
    func upsertCategoryDimension(_ dimension: BookCategoryDimension) -> Bool {
        let sql = "INSERT INTO category_dimensions (id, name, parent_id, level) VALUES (?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET name=excluded.name, parent_id=excluded.parent_id, level=excluded.level"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        bind(dimension.id, at: 1, statement); bind(dimension.name, at: 2, statement)
        if let parentID = dimension.parentID { bind(parentID, at: 3, statement) } else { sqlite3_bind_null(statement, 3) }
        bind(Int64(dimension.level), at: 4, statement)
        return sqlite3_step(statement) == SQLITE_DONE
    }

    @discardableResult
    func deleteCategoryDimension(id: String) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM category_dimensions WHERE id = ?", -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        bind(id, at: 1, statement)
        return sqlite3_step(statement) == SQLITE_DONE
    }

    func replaceCategoryDimensions(_ dimensions: [BookCategoryDimension]) -> Bool {
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return false }
        let success = execute(sql: "DELETE FROM category_dimensions") && dimensions.allSatisfy { upsertCategoryDimension($0) }
        if success && execute(sql: "COMMIT") { return true }
        _ = execute(sql: "ROLLBACK")
        return false
    }

    @discardableResult
    func removeCategoryReferences(ids: Set<String>) -> Bool {
        guard !ids.isEmpty, execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return ids.isEmpty }
        var statement: OpaquePointer?
        let placeholders = Array(repeating: "?", count: ids.count).joined(separator: ",")
        let sql = "DELETE FROM book_categories WHERE major_id IN (\(placeholders)) OR secondary_id IN (\(placeholders)) OR tertiary_id IN (\(placeholders))"
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            _ = execute(sql: "ROLLBACK")
            return false
        }
        let values = Array(ids) + Array(ids) + Array(ids)
        for (index, id) in values.enumerated() { bind(id, at: Int32(index + 1), statement) }
        let deleted = sqlite3_step(statement) == SQLITE_DONE
        sqlite3_finalize(statement)
        let promoted = deleted && execute(sql: """
            UPDATE book_categories SET is_primary = CASE
                WHEN position = (SELECT MIN(other.position) FROM book_categories other WHERE other.book_id = book_categories.book_id) THEN 1
                ELSE 0
            END
            WHERE book_id IN (SELECT DISTINCT book_id FROM book_categories)
            """)
        if promoted && execute(sql: "COMMIT") {
            _ = rebuildSearchIndex()
            return true
        }
        _ = execute(sql: "ROLLBACK")
        return false
    }

    private func normalizeStoredAuthorCountries() {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id FROM authors", -1, &stmt, nil) == SQLITE_OK else { return }
        var ids: [Int64] = []
        while sqlite3_step(stmt) == SQLITE_ROW { ids.append(sqlite3_column_int64(stmt, 0)) }
        sqlite3_finalize(stmt)
        for id in ids {
            guard var author = authorRecord(id: id) else { continue }
            let identity = AuthorIdentity.parse(author.name)
            let country = AuthorIdentity.normalizeCountry(author.country.isEmpty ? identity.country : author.country)
            let era = author.era.isEmpty ? identity.era : author.era
            guard identity.name != author.name || country != author.country || era != author.era else { continue }
            author.name = identity.name
            author.country = country
            author.era = era
            if let canonicalID = fetchAuthorId(byName: identity.name), canonicalID != id,
               var canonical = authorRecord(id: canonicalID) {
                // Older versions could create both a prefixed name and a clean name.
                // Merge their profiles and redirect every link in a single transaction.
                if canonical.country.isEmpty { canonical.country = country }
                if canonical.era.isEmpty { canonical.era = era }
                func combined(_ first: String, _ second: String) -> String {
                    if first.isEmpty { return second }
                    if second.isEmpty || first == second { return first }
                    return first + "\n\n" + second
                }
                canonical.biography = combined(canonical.biography, author.biography)
                canonical.originalName = combined(canonical.originalName, author.originalName)
                canonical.representativeWorks = combined(canonical.representativeWorks, author.representativeWorks)
                guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { continue }
                let success = upsertAuthor(canonical) != nil
                    && execute(sql: "UPDATE books SET author_id = \(canonicalID) WHERE author_id = \(id)")
                    && execute(sql: "UPDATE books SET translator_id = \(canonicalID) WHERE translator_id = \(id)")
                    && execute(sql: "UPDATE author_work_map SET author_id = \(canonicalID) WHERE author_id = \(id)")
                    && execute(sql: "DELETE FROM authors WHERE id = \(id)")
                _ = execute(sql: success ? "COMMIT" : "ROLLBACK")
            } else {
                _ = upsertAuthor(author)
            }
        }
    }

    private func authorRecord(id: Int64) -> Author? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id, name, country, original_name, biography, representative_works, era FROM authors WHERE id = ?", -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(id, at: 1, stmt)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return Author(id: sqlite3_column_int64(stmt, 0), name: colString(stmt, index: 1), country: colString(stmt, index: 2), originalName: colString(stmt, index: 3), biography: colString(stmt, index: 4), representativeWorks: colString(stmt, index: 5), era: colString(stmt, index: 6))
    }

    @discardableResult
    func execute(sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    func beginBulkImport() -> Bool {
        let triggerNames = [
            "search_books_insert", "search_books_update", "search_books_delete",
            "search_magazines_insert", "search_magazines_update", "search_magazines_delete",
            "search_music_records_insert", "search_music_records_update", "search_music_records_delete",
            "search_authors_insert", "search_authors_update", "search_authors_delete"
        ]
        let success = triggerNames.allSatisfy { execute(sql: "DROP TRIGGER IF EXISTS \($0)") }
        if success { isFullTextSearchAvailable = false }
        return success
    }

    func finishBulkImport(progress: ((Int, Int) -> Void)? = nil) -> Bool {
        // The caller owns this rebuild so progress starts immediately. Running the
        // implicit version rebuild here would do the same work once at 0% first.
        configureSearchIndex(rebuildIfNeeded: false)
        let success = rebuildSearchIndex(progress: progress)
        isFullTextSearchAvailable = success
        return success
    }

    // MARK: Book CRUD
    func upsertBook(_ book: Book) -> Bool {
        var book = book
        book.tags = []
        book.categories = BookCategoryAssignment.normalized(book.categories)
        guard execute(sql: "SAVEPOINT save_book") else { return false }
        var completed = false
        defer {
            if !completed { _ = execute(sql: "ROLLBACK TO save_book") }
            _ = execute(sql: "RELEASE save_book")
        }
        let identities = book.authorNames.map(AuthorIdentity.parse)
        book.authorNames = identities.map(\.name)
        let translatorIdentities = book.translatorNames.map(AuthorIdentity.parse)
        book.translatorNames = translatorIdentities.map(\.name)
        let identity = identities.first ?? AuthorIdentity(name: "")
        let authorId = ensureAuthor(named: identity.name, biography: "", country: identity.country, era: identity.era)
        let translatorId = ensureAuthor(named: book.translatorNames.first ?? "", biography: "")
        let sql = """
        INSERT INTO books (id, isbn, title, detail_url, cover_url, author, translator, publisher, price, page_count, publish_date, publication_date, summary, tags, normalized, author_id, translator_id, reading_status)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(isbn) DO UPDATE SET
            title=excluded.title,
            detail_url=excluded.detail_url,
            cover_url=excluded.cover_url,
            author=excluded.author,
            translator=excluded.translator,
            publisher=excluded.publisher,
            price=excluded.price,
            page_count=excluded.page_count,
            publish_date=excluded.publish_date,
            publication_date=excluded.publication_date,
            summary=excluded.summary,
            tags=excluded.tags,
            normalized=excluded.normalized,
            author_id=excluded.author_id,
            translator_id=excluded.translator_id,
            reading_status=excluded.reading_status;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }

        bind(book.id, at: 1, stmt)
        bind(book.isbn, at: 2, stmt)
        bind(book.title, at: 3, stmt)
        bind(book.detailURL, at: 4, stmt)
        bind(book.coverImageURL, at: 5, stmt)
        bind(book.author, at: 6, stmt)
        bind(book.translator, at: 7, stmt)
        bind(book.publisher, at: 8, stmt)
        bind(book.price, at: 9, stmt)
        bind(book.pageCount, at: 10, stmt)
        bind(book.publishDate, at: 11, stmt)
        bind(book.publicationDate, at: 12, stmt)
        bind(book.summary, at: 13, stmt)
        bind("", at: 14, stmt)
        bind(SearchNormalizer.normalize([book.isbn, book.title, book.author, book.translator, book.publisher].joined(separator: " ")), at: 15, stmt)
        bind(authorId, at: 16, stmt)
        bind(translatorId, at: 17, stmt)
        bind(book.readingStatus.rawValue, at: 18, stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return false }
        var lookup: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT id FROM books WHERE isbn = ?", -1, &lookup, nil) == SQLITE_OK else { return false }
        bind(book.isbn, at: 1, lookup)
        let found = sqlite3_step(lookup) == SQLITE_ROW
        let bookID = sqlite3_column_int64(lookup, 0)
        sqlite3_finalize(lookup)
        guard found,
              execute(sql: "DELETE FROM book_contributors WHERE book_id = \(bookID)"),
              execute(sql: "DELETE FROM book_categories WHERE book_id = \(bookID)") else { return false }
        for (position, category) in book.categories.enumerated() {
            var categoryStatement: OpaquePointer?
            let categorySQL = "INSERT INTO book_categories (book_id, major_id, secondary_id, tertiary_id, is_primary, position) VALUES (?, ?, ?, ?, ?, ?)"
            guard sqlite3_prepare_v2(db, categorySQL, -1, &categoryStatement, nil) == SQLITE_OK else { return false }
            bind(bookID, at: 1, categoryStatement)
            bind(category.majorID, at: 2, categoryStatement)
            bind(category.secondaryID, at: 3, categoryStatement)
            bind(category.tertiaryID, at: 4, categoryStatement)
            bind(category.isPrimary ? 1 : 0, at: 5, categoryStatement)
            bind(Int64(position), at: 6, categoryStatement)
            let inserted = sqlite3_step(categoryStatement) == SQLITE_DONE
            sqlite3_finalize(categoryStatement)
            guard inserted else { return false }
        }
        for (role, names) in [(BookContributionRole.author, book.authorNames), (.translator, book.translatorNames)] {
            for (position, name) in names.enumerated() {
                let identity = (role == .author ? identities : translatorIdentities)[position]
                guard let personID = ensureAuthor(named: name, biography: "", country: identity.country, era: identity.era) else { return false }
                guard execute(sql: "INSERT INTO book_contributors (book_id, author_id, role, position) VALUES (\(bookID), \(personID), '\(role.rawValue)', \(position))") else { return false }
            }
        }
        // Refresh the search document after replacing its ordered contributor list.
        guard execute(sql: "UPDATE books SET author = author WHERE id = \(bookID)") else { return false }
        completed = true
        return true
    }

    func fetchBooks(search: String = "", matchingIDs: [Int64]? = nil) -> [Book] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = keyword.isEmpty ? nil : searchCollection(keyword, mediaType: .book)
        let ids = matchingIDs ?? hits?.map(\.itemID)
        if ids?.isEmpty == true { return [] }
        let placeholders = ids.map { Array(repeating: "?", count: $0.count).joined(separator: ",") }
        let query = "SELECT b.id, b.isbn, b.title, b.detail_url, b.cover_url, b.author, b.translator, b.publisher, b.price, b.page_count, b.publish_date, b.publication_date, b.summary, b.tags, COALESCE((SELECT group_concat(name, ' / ') FROM (SELECT ac.name FROM book_contributors bc JOIN authors ac ON ac.id = bc.author_id WHERE bc.book_id = b.id AND bc.role = 'author' ORDER BY bc.position)), a.name), COALESCE((SELECT group_concat(name, ' / ') FROM (SELECT ac.name FROM book_contributors bc JOIN authors ac ON ac.id = bc.author_id WHERE bc.book_id = b.id AND bc.role = 'translator' ORDER BY bc.position)), t.name), a.id, t.id, b.reading_status FROM books b LEFT JOIN authors a ON b.author_id = a.id LEFT JOIN authors t ON b.translator_id = t.id" + (placeholders.map { " WHERE b.id IN (\($0))" } ?? "") + " ORDER BY b.id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        for (offset, id) in (ids ?? []).enumerated() { bind(id, at: Int32(offset + 1), stmt) }

        let categoriesByBookID = fetchBookCategoriesMap(matchingIDs: ids)

        var result: [Book] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let linkedAuthorName = colString(stmt, index: 14)
            let linkedTranslatorName = colString(stmt, index: 15)
            let bookID = sqlite3_column_int64(stmt, 0)
            result.append(Book(
                id: bookID,
                isbn: colString(stmt, index: 1),
                title: colString(stmt, index: 2),
                detailURL: colString(stmt, index: 3),
                coverImageURL: colString(stmt, index: 4),
                author: linkedAuthorName.isEmpty ? colString(stmt, index: 5) : linkedAuthorName,
                translator: linkedTranslatorName.isEmpty ? colString(stmt, index: 6) : linkedTranslatorName,
                publisher: colString(stmt, index: 7),
                price: colString(stmt, index: 8),
                pageCount: colString(stmt, index: 9),
                publishDate: colString(stmt, index: 10),
                publicationDate: colString(stmt, index: 11),
                summary: colString(stmt, index: 12),
                tags: colString(stmt, index: 13).split(separator: ",").map(String.init),
                categories: categoriesByBookID[bookID] ?? [],
                authorID: sqlite3_column_type(stmt, 16) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 16),
                translatorID: sqlite3_column_type(stmt, 17) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 17),
                readingStatus: ReadingStatus(rawValue: colString(stmt, index: 18)) ?? .unread
            ))
        }
        if let ids {
            let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
            result.sort { positions[$0.id ?? -1, default: Int.max] < positions[$1.id ?? -1, default: Int.max] }
        }
        return result
    }

    private func fetchBookCategoriesMap(matchingIDs ids: [Int64]? = nil) -> [Int64: [BookCategoryAssignment]] {
        let placeholders = ids.map { Array(repeating: "?", count: $0.count).joined(separator: ",") }
        let sql = "SELECT book_id, major_id, secondary_id, tertiary_id, is_primary FROM book_categories"
            + (placeholders.map { " WHERE book_id IN (\($0))" } ?? "")
            + " ORDER BY book_id, position"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        for (offset, id) in (ids ?? []).enumerated() { bind(id, at: Int32(offset + 1), stmt) }
        var raw: [Int64: [BookCategoryAssignment]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let bookID = sqlite3_column_int64(stmt, 0)
            raw[bookID, default: []].append(BookCategoryAssignment(
                majorID: colString(stmt, index: 1),
                secondaryID: colString(stmt, index: 2),
                tertiaryID: colString(stmt, index: 3),
                isPrimary: sqlite3_column_int(stmt, 4) != 0
            ))
        }
        return raw.mapValues(BookCategoryAssignment.normalized)
    }

    func deleteBook(id: Int64) -> Bool {
        guard execute(sql: "SAVEPOINT delete_book") else { return false }
        let success = delete(table: "books", id: id) && execute(sql: "DELETE FROM book_contributors WHERE book_id = \(id)") && execute(sql: "DELETE FROM book_categories WHERE book_id = \(id)")
        if !success { _ = execute(sql: "ROLLBACK TO delete_book") }
        _ = execute(sql: "RELEASE delete_book")
        return success
    }

    // MARK: Magazine CRUD
    func upsertMagazine(_ item: Magazine) -> Bool {
        let sql = """
        INSERT INTO magazines (id, name, serial_number, edition, summary, normalized)
        VALUES (?, ?, ?, ?, ?, ?)
        ON CONFLICT(serial_number) DO UPDATE SET
            name=excluded.name,
            edition=excluded.edition,
            summary=excluded.summary,
            normalized=excluded.normalized;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }

        bind(item.id, at: 1, stmt)
        bind(item.name, at: 2, stmt)
        bind(item.serialNumber, at: 3, stmt)
        bind(item.edition, at: 4, stmt)
        bind(item.summary, at: 5, stmt)
        bind(SearchNormalizer.normalize([item.name, item.serialNumber, item.edition].joined(separator: " ")), at: 6, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchMagazines(search: String = "", matchingIDs: [Int64]? = nil) -> [Magazine] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = keyword.isEmpty ? nil : searchCollection(keyword, mediaType: .magazine)
        let ids = matchingIDs ?? hits?.map(\.itemID)
        if ids?.isEmpty == true { return [] }
        let placeholders = ids.map { Array(repeating: "?", count: $0.count).joined(separator: ",") }
        let query = "SELECT id, name, serial_number, edition, summary FROM magazines" + (placeholders.map { " WHERE id IN (\($0))" } ?? "") + " ORDER BY id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        for (offset, id) in (ids ?? []).enumerated() { bind(id, at: Int32(offset + 1), stmt) }

        var result: [Magazine] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(Magazine(
                id: sqlite3_column_int64(stmt, 0),
                name: colString(stmt, index: 1),
                serialNumber: colString(stmt, index: 2),
                edition: colString(stmt, index: 3),
                summary: colString(stmt, index: 4)
            ))
        }
        if let ids {
            let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
            result.sort { positions[$0.id ?? -1, default: Int.max] < positions[$1.id ?? -1, default: Int.max] }
        }
        return result
    }

    func deleteMagazine(id: Int64) -> Bool {
        delete(table: "magazines", id: id)
    }

    // MARK: Music CRUD
    func upsertMusic(_ item: MusicRecord) -> Bool {
        let sql = """
        INSERT INTO music_records (id, title, cover_url, creator, works, medium, unique_code, ispf_route, normalized)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(unique_code) DO UPDATE SET
            title=excluded.title,
            cover_url=excluded.cover_url,
            creator=excluded.creator,
            works=excluded.works,
            medium=excluded.medium,
            ispf_route=excluded.ispf_route,
            normalized=excluded.normalized;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }

        bind(item.id, at: 1, stmt)
        bind(item.title, at: 2, stmt)
        bind(item.coverImageURL, at: 3, stmt)
        bind(item.creator, at: 4, stmt)
        bind(item.works.joined(separator: "|"), at: 5, stmt)
        bind(item.medium, at: 6, stmt)
        bind(item.uniqueCode, at: 7, stmt)
        bind(item.ispfRoute, at: 8, stmt)
        bind(SearchNormalizer.normalize([item.title, item.creator, item.works.joined(separator: " "), item.uniqueCode].joined(separator: " ")), at: 9, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchMusic(search: String = "", matchingIDs: [Int64]? = nil) -> [MusicRecord] {
        let keyword = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let hits = keyword.isEmpty ? nil : searchCollection(keyword, mediaType: .music)
        let ids = matchingIDs ?? hits?.map(\.itemID)
        if ids?.isEmpty == true { return [] }
        let placeholders = ids.map { Array(repeating: "?", count: $0.count).joined(separator: ",") }
        let query = "SELECT id, title, cover_url, creator, works, medium, unique_code, ispf_route FROM music_records" + (placeholders.map { " WHERE id IN (\($0))" } ?? "") + " ORDER BY id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        for (offset, id) in (ids ?? []).enumerated() { bind(id, at: Int32(offset + 1), stmt) }

        var result: [MusicRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(MusicRecord(
                id: sqlite3_column_int64(stmt, 0),
                title: colString(stmt, index: 1),
                coverImageURL: colString(stmt, index: 2),
                creator: colString(stmt, index: 3),
                works: colString(stmt, index: 4).split(separator: "|").map(String.init),
                medium: colString(stmt, index: 5),
                uniqueCode: colString(stmt, index: 6),
                ispfRoute: colString(stmt, index: 7)
            ))
        }
        if let ids {
            let positions = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
            result.sort { positions[$0.id ?? -1, default: Int.max] < positions[$1.id ?? -1, default: Int.max] }
        }
        return result
    }

    func deleteMusic(id: Int64) -> Bool {
        delete(table: "music_records", id: id)
    }

    // MARK: Author CRUD + Mapping
    func upsertAuthor(_ author: Author, preserveExistingMetadata: Bool = false) -> Int64? {
        var author = author
        author.country = AuthorIdentity.normalizeCountry(author.country)
        author.name = author.canonicalName
        if author.country == AuthorCountry.china.rawValue,
           author.originalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            author.originalName = author.name
        }
        // Imported identities are stable on originalName. Reuse an existing
        // row before the name-based upsert so translated/localized names do
        // not create duplicate author records.
        if author.id == nil,
           !author.originalName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let existingID = fetchAuthorId(byOriginalName: author.originalName) {
            author.id = existingID
        }
        let sql = """
        INSERT INTO authors (id, name, country, original_name, biography, representative_works, normalized, era)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name=excluded.name,
            country=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.country, '') = '' THEN excluded.country ELSE authors.country END" : "excluded.country"),
            era=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.era, '') = '' THEN excluded.era ELSE authors.era END" : "excluded.era"),
            original_name=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.original_name, '') = '' THEN excluded.original_name ELSE authors.original_name END" : "excluded.original_name"),
            biography=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.biography, '') = '' THEN excluded.biography ELSE authors.biography END" : "excluded.biography"),
            representative_works=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.representative_works, '') = '' THEN excluded.representative_works ELSE authors.representative_works END" : "excluded.representative_works"),
            normalized=excluded.normalized
        ON CONFLICT(name) DO UPDATE SET
            country=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.country, '') = '' THEN excluded.country ELSE authors.country END" : "excluded.country"),
            era=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.era, '') = '' THEN excluded.era ELSE authors.era END" : "excluded.era"),
            original_name=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.original_name, '') = '' THEN excluded.original_name ELSE authors.original_name END" : "excluded.original_name"),
            biography=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.biography, '') = '' THEN excluded.biography ELSE authors.biography END" : "excluded.biography"),
            representative_works=\(preserveExistingMetadata ? "CASE WHEN COALESCE(authors.representative_works, '') = '' THEN excluded.representative_works ELSE authors.representative_works END" : "excluded.representative_works"),
            normalized=excluded.normalized;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        bind(author.id, at: 1, stmt)
        bind(author.name, at: 2, stmt)
        bind(author.country, at: 3, stmt)
        bind(author.originalName, at: 4, stmt)
        bind(author.biography, at: 5, stmt)
        bind(author.representativeWorks, at: 6, stmt)
        bind(SearchNormalizer.normalize([author.name, author.originalName, author.country, author.era, author.representativeWorks].joined(separator: " ")), at: 7, stmt)

        bind(author.era, at: 8, stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
        return fetchAuthorId(byName: author.name)
    }

    func fetchAuthors(search: String = "") -> [Author] {
        syncAuthorsFromBooks()
        let query = "SELECT id, name, country, original_name, biography, representative_works, era FROM authors ORDER BY id DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        var result: [Author] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(Author(
                id: sqlite3_column_int64(stmt, 0),
                name: colString(stmt, index: 1),
                country: colString(stmt, index: 2),
                originalName: colString(stmt, index: 3),
                biography: colString(stmt, index: 4),
                representativeWorks: colString(stmt, index: 5),
                era: colString(stmt, index: 6)
            ))
        }
        guard !search.isEmpty else { return result }
        return result.filter {
            SearchNormalizer.fuzzyMatch(search, candidate: [$0.name, $0.originalName, $0.country, $0.era, $0.representativeWorks].joined(separator: " "))
        }
    }

    private func ensureAuthor(named name: String, biography: String, country: String = "", era: String = "", overwriteMetadata: Bool = false) -> Int64? {
        let identity = AuthorIdentity.parse(name)
        guard !identity.name.isEmpty else { return nil }
        // Import enriches missing metadata without overwriting author edits.
        let sql = """
        INSERT INTO authors (name, country, era, biography, normalized)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(name) DO UPDATE SET
            country=CASE WHEN (\(overwriteMetadata ? 1 : 0) = 1 AND excluded.country != '') OR COALESCE(authors.country, '') = '' THEN excluded.country ELSE authors.country END,
            era=CASE WHEN (\(overwriteMetadata ? 1 : 0) = 1 AND excluded.era != '') OR COALESCE(authors.era, '') = '' THEN excluded.era ELSE authors.era END,
            biography=CASE WHEN (\(overwriteMetadata ? 1 : 0) = 1 AND excluded.biography != '') OR COALESCE(authors.biography, '') = '' THEN excluded.biography ELSE authors.biography END;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        let resolvedCountry = AuthorIdentity.normalizeCountry(country.isEmpty ? identity.country : country)
        let resolvedEra = era.isEmpty ? identity.era : era
        let originalName = resolvedCountry == AuthorCountry.china.rawValue ? identity.name : ""
        bind(identity.name, at: 1, stmt)
        bind(resolvedCountry, at: 2, stmt)
        bind(resolvedEra, at: 3, stmt)
        bind(biography, at: 4, stmt)
        bind(SearchNormalizer.normalize([identity.name, resolvedCountry, resolvedEra].joined(separator: " ")), at: 5, stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
        let authorID = fetchAuthorId(byName: identity.name)
        if !originalName.isEmpty, let authorID {
            _ = execute(sql: "UPDATE authors SET original_name = CASE WHEN COALESCE(original_name, '') = '' THEN '\(escapedSQL(originalName))' ELSE original_name END WHERE id = \(authorID)")
        }
        return authorID
    }

    private func escapedSQL(_ value: String) -> String {
        value.replacingOccurrences(of: "'", with: "''")
    }

    private func fetchAuthorId(byName name: String) -> Int64? {
        let sql = "SELECT id FROM authors WHERE name = ? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(name, at: 1, stmt)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(stmt, 0)
    }

    private func fetchAuthorId(byOriginalName name: String) -> Int64? {
        let sql = "SELECT id FROM authors WHERE original_name = ? LIMIT 1"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        bind(name, at: 1, stmt)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(stmt, 0)
    }

    private func syncAuthorsFromBooks() {
        let sql = "SELECT id, author, translator, author_id, translator_id FROM books WHERE author_id IS NULL OR translator_id IS NULL"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        var pending: [(Int64, String, String, String, Bool, Bool)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            pending.append((sqlite3_column_int64(stmt, 0), colString(stmt, index: 1), colString(stmt, index: 2), "", sqlite3_column_type(stmt, 3) == SQLITE_NULL, sqlite3_column_type(stmt, 4) == SQLITE_NULL))
        }
        sqlite3_finalize(stmt)
        for (id, name, translator, biography, needsAuthor, needsTranslator) in pending {
            for (column, value, bio, needed) in [("author_id", name, biography, needsAuthor), ("translator_id", translator, "", needsTranslator)] where needed {
                guard let authorID = ensureAuthor(named: value, biography: bio) else { continue }
                _ = execute(sql: "UPDATE books SET \(column) = \(authorID) WHERE id = \(id)")
            }
        }
    }

    func booksLinked(to author: Author, role: BookContributionRole? = nil, in books: [Book]? = nil, mappings: [AuthorWorkMap]? = nil) -> [Book] {
        let contributorIDs = contributorBookIDs(authorID: author.id, role: role)
        let linkedIDs = Set((mappings ?? fetchMappings(authorId: author.id))
            .filter { $0.authorId == author.id && $0.mediaType == .book && (role == nil || $0.role == role) }.map(\.itemId))
        return (books ?? fetchBooks()).filter { book in
            let isAuthor = (author.id != nil && book.authorID == author.id)
                || (book.authorID == nil && book.authorNames.contains { AuthorIdentity.parse($0).name == author.name })
            let isTranslator = (author.id != nil && book.translatorID == author.id)
                || (book.translatorID == nil && book.translatorNames.contains { AuthorIdentity.parse($0).name == author.name })
            return (role != .translator && isAuthor) || (role != .author && isTranslator)
                || book.id.map { linkedIDs.contains($0) || contributorIDs.contains($0) } == true
        }
    }

    func upsertMapping(_ map: AuthorWorkMap) -> Bool {
        if map.id == nil, fetchMappings(authorId: map.authorId).contains(where: {
            $0.mediaType == map.mediaType && $0.itemId == map.itemId && $0.role == map.role
        }) { return true }
        let sql = """
        INSERT INTO author_work_map (id, author_id, media_type, item_id, item_display_name, role)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }

        bind(map.id, at: 1, stmt)
        bind(map.authorId, at: 2, stmt)
        bind(map.mediaType.rawValue, at: 3, stmt)
        bind(map.itemId, at: 4, stmt)
        bind(map.itemDisplayName, at: 5, stmt)
        bind(map.role.rawValue, at: 6, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchMappings(authorId: Int64? = nil) -> [AuthorWorkMap] {
        let query = authorId == nil ?
        "SELECT id, author_id, media_type, item_id, item_display_name, role FROM author_work_map ORDER BY id DESC" :
        "SELECT id, author_id, media_type, item_id, item_display_name, role FROM author_work_map WHERE author_id = ? ORDER BY id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if let authorId {
            bind(authorId, at: 1, stmt)
        }

        var result: [AuthorWorkMap] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(AuthorWorkMap(
                id: sqlite3_column_int64(stmt, 0),
                authorId: sqlite3_column_int64(stmt, 1),
                mediaType: MediaType(rawValue: colString(stmt, index: 2)) ?? .book,
                itemId: sqlite3_column_int64(stmt, 3),
                itemDisplayName: colString(stmt, index: 4),
                role: BookContributionRole(rawValue: colString(stmt, index: 5)) ?? .author
            ))
        }
        return result
    }

    func fetchBookContributorMappings() -> [AuthorWorkMap] {
        let query = """
        SELECT bc.author_id, bc.book_id, b.title, bc.role
        FROM book_contributors bc JOIN books b ON b.id = bc.book_id
        ORDER BY bc.book_id DESC, bc.position ASC
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }

        var result: [AuthorWorkMap] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            result.append(AuthorWorkMap(
                id: nil,
                authorId: sqlite3_column_int64(statement, 0),
                mediaType: .book,
                itemId: sqlite3_column_int64(statement, 1),
                itemDisplayName: colString(statement, index: 2),
                role: BookContributionRole(rawValue: colString(statement, index: 3)) ?? .author
            ))
        }
        return result
    }

    private func delete(table: String, id: Int64) -> Bool {
        let sql = "DELETE FROM \(table) WHERE id = ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        bind(id, at: 1, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    private func bind(_ value: Int64?, at index: Int32, _ stmt: OpaquePointer?) {
        if let value {
            sqlite3_bind_int64(stmt, index, value)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func bind(_ value: Int64, at index: Int32, _ stmt: OpaquePointer?) {
        sqlite3_bind_int64(stmt, index, value)
    }

    private func bind(_ value: String, at index: Int32, _ stmt: OpaquePointer?) {
        sqlite3_bind_text(stmt, index, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }

    private func colString(_ stmt: OpaquePointer?, index: Int32) -> String {
        guard let cString = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cString)
    }

    private func ensureColumnExists(table: String, column: String, definition: String) {
        let pragma = "PRAGMA table_info(\(table));"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, pragma, -1, &stmt, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(stmt) }

        var exists = false
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = colString(stmt, index: 1)
            if name == column {
                exists = true
                break
            }
        }

        if !exists {
            _ = execute(sql: "ALTER TABLE \(table) ADD COLUMN \(column) \(definition);")
        }
    }
}


struct CollectionSearchHit: Identifiable {
    let mediaType: MediaType
    let itemID: Int64
    let title: String
    let score: Double
    var id: String { "\(mediaType.rawValue)-\(itemID)" }
}

struct AuthorSearchHit: Identifiable {
    let authorID: Int64
    let name: String
    let score: Double
    var id: Int64 { authorID }
}

extension DatabaseManager {
    private static let searchSchemaVersion: Int32 = 3

    private func registerSearchFunctions() {
        sqlite3_create_function_v2(db, "search_tokens", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, _, values in
            let raw = values?[0].flatMap { sqlite3_value_text($0) }.map { String(cString: $0) } ?? ""
            let tokens = LocalSearchTokenizer.document(raw)
            sqlite3_result_text(context, tokens, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }, nil, nil, nil)
        sqlite3_create_function_v2(db, "search_fold", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC, nil, { context, _, values in
            let raw = values?[0].flatMap { sqlite3_value_text($0) }.map { String(cString: $0) } ?? ""
            sqlite3_result_text(context, LocalSearchTokenizer.folded(raw), -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        }, nil, nil, nil)
    }

    private func configureSearchIndex(rebuildIfNeeded: Bool = true) {
        // A normal FTS table keeps the index disposable and separate from user data.
        guard execute(sql: "CREATE VIRTUAL TABLE IF NOT EXISTS collection_search USING fts5(media_type UNINDEXED, item_id UNINDEXED, raw_title UNINDEXED, exact_title UNINDEXED, title, creators, tags, body, tokenize='unicode61')") else { return }
        guard execute(sql: "CREATE VIRTUAL TABLE IF NOT EXISTS author_search USING fts5(author_id UNINDEXED, raw_name UNINDEXED, exact_name UNINDEXED, exact_original UNINDEXED, names, meta, body, tokenize='unicode61')") else { return }
        guard execute(sql: "DROP VIEW IF EXISTS collection_search_source") else { return }
        guard execute(sql: """
        CREATE VIEW collection_search_source AS
        SELECT b.id * 3 AS rowid, 'book' AS media_type, b.id AS item_id,
            b.title AS raw_title, search_fold(b.title) AS exact_title,
            search_tokens(b.title) AS title, search_tokens(COALESCE((SELECT group_concat(ac.name, ' ') FROM book_contributors bc JOIN authors ac ON ac.id = bc.author_id WHERE bc.book_id = b.id), COALESCE(NULLIF(a.name, ''), b.author, '') || ' ' || COALESCE(NULLIF(t.name, ''), b.translator, ''))) AS creators,
            search_tokens(COALESCE((SELECT group_concat(COALESCE(md.name, '') || ' ' || COALESCE(sd.name, '') || ' ' || COALESCE(td.name, ''), ' ') FROM book_categories bc LEFT JOIN category_dimensions md ON md.id = bc.major_id LEFT JOIN category_dimensions sd ON sd.id = bc.secondary_id LEFT JOIN category_dimensions td ON td.id = bc.tertiary_id WHERE bc.book_id = b.id), '')) AS tags, search_tokens(COALESCE(b.isbn, '') || ' ' || COALESCE(b.publisher, '') || ' ' || COALESCE(b.price, '') || ' ' || COALESCE(b.page_count, '') || ' ' || COALESCE(b.publish_date, '') || ' ' || COALESCE(b.publication_date, '') || ' ' || COALESCE(b.summary, '') || ' ' || COALESCE(a.biography, '') || ' ' || COALESCE(a.country, '') || ' ' || COALESCE(a.era, '') || ' ' || COALESCE(a.original_name, '') || ' ' || COALESCE(t.original_name, '') || ' ' || COALESCE(b.reading_status, '') || ' ' || COALESCE((SELECT group_concat(COALESCE(ac.country, '') || ' ' || COALESCE(ac.era, '') || ' ' || COALESCE(ac.original_name, ''), ' ') FROM book_contributors bc JOIN authors ac ON ac.id = bc.author_id WHERE bc.book_id = b.id), '')) AS body
        FROM books b LEFT JOIN authors a ON b.author_id = a.id LEFT JOIN authors t ON b.translator_id = t.id
        UNION ALL
        SELECT id * 3 + 1, 'magazine', id, name, search_fold(name), search_tokens(name), '', '',
            search_tokens(COALESCE(serial_number, '') || ' ' || COALESCE(edition, '') || ' ' || COALESCE(summary, '')) FROM magazines
        UNION ALL
        SELECT id * 3 + 2, 'music', id, title, search_fold(title), search_tokens(title), search_tokens(creator), '',
            search_tokens(COALESCE(works, '') || ' ' || COALESCE(medium, '') || ' ' || COALESCE(unique_code, '') || ' ' || COALESCE(ispf_route, '')) FROM music_records;
        """) else { return }
        guard execute(sql: "DROP VIEW IF EXISTS author_search_source") else { return }
        guard execute(sql: """
        CREATE VIEW author_search_source AS
        SELECT a.id AS rowid, a.id AS author_id,
            a.name AS raw_name,
            search_fold(a.name) AS exact_name,
            search_fold(COALESCE(a.original_name, '')) AS exact_original,
            search_tokens(COALESCE(a.name, '') || ' ' || COALESCE(a.original_name, '')) AS names,
            search_tokens(COALESCE(a.country, '') || ' ' || COALESCE(a.era, '') || ' ' || COALESCE(a.representative_works, '')) AS meta,
            search_tokens(COALESCE(a.biography, '')) AS body
        FROM authors a;
        """) else { return }
        let columns = "rowid, media_type, item_id, raw_title, exact_title, title, creators, tags, body"
        let authorColumns = "rowid, author_id, raw_name, exact_name, exact_original, names, meta, body"
        for (table, media) in [("books", "book"), ("magazines", "magazine"), ("music_records", "music")] {
            guard execute(sql: """
            CREATE TRIGGER IF NOT EXISTS search_\(table)_insert AFTER INSERT ON \(table) BEGIN
                INSERT INTO collection_search (\(columns)) SELECT \(columns) FROM collection_search_source WHERE media_type = '\(media)' AND item_id = NEW.id;
            END;
            CREATE TRIGGER IF NOT EXISTS search_\(table)_update AFTER UPDATE ON \(table) BEGIN
                DELETE FROM collection_search WHERE media_type = '\(media)' AND item_id = OLD.id;
                INSERT INTO collection_search (\(columns)) SELECT \(columns) FROM collection_search_source WHERE media_type = '\(media)' AND item_id = NEW.id;
            END;
            CREATE TRIGGER IF NOT EXISTS search_\(table)_delete AFTER DELETE ON \(table) BEGIN
                DELETE FROM collection_search WHERE media_type = '\(media)' AND item_id = OLD.id;
            END;
            """) else { return }
        }
        _ = execute(sql: "DROP TRIGGER IF EXISTS search_authors_insert")
        guard execute(sql: """
        CREATE TRIGGER IF NOT EXISTS search_authors_insert AFTER INSERT ON authors BEGIN
            INSERT INTO author_search (\(authorColumns)) SELECT \(authorColumns) FROM author_search_source WHERE author_id = NEW.id;
        END;
        """) else { return }
        // Profile edits also change searchable names, countries and biographies.
        for action in ["UPDATE", "DELETE"] {
            _ = execute(sql: "DROP TRIGGER IF EXISTS search_authors_\(action.lowercased())")
            let authorIndexUpdate = action == "UPDATE"
                ? """
                DELETE FROM author_search WHERE author_id = OLD.id;
                INSERT INTO author_search (\(authorColumns)) SELECT \(authorColumns) FROM author_search_source WHERE author_id = NEW.id;
                """
                : "DELETE FROM author_search WHERE author_id = OLD.id;"
            guard execute(sql: """
            CREATE TRIGGER IF NOT EXISTS search_authors_\(action.lowercased()) AFTER \(action) ON authors \(action == "UPDATE" ? "WHEN OLD.name IS NOT NEW.name OR OLD.country IS NOT NEW.country OR OLD.era IS NOT NEW.era OR OLD.original_name IS NOT NEW.original_name OR OLD.biography IS NOT NEW.biography OR OLD.representative_works IS NOT NEW.representative_works" : "") BEGIN
                DELETE FROM collection_search WHERE media_type = 'book' AND item_id IN (SELECT id FROM books WHERE author_id = OLD.id OR translator_id = OLD.id OR id IN (SELECT book_id FROM book_contributors WHERE author_id = OLD.id));
                INSERT INTO collection_search (\(columns)) SELECT \(columns) FROM collection_search_source WHERE media_type = 'book' AND item_id IN (SELECT id FROM books WHERE author_id = OLD.id OR translator_id = OLD.id OR id IN (SELECT book_id FROM book_contributors WHERE author_id = OLD.id));
                \(authorIndexUpdate)
            END;
            """) else { return }
        }
        guard execute(sql: "CREATE TABLE IF NOT EXISTS search_metadata (version INTEGER NOT NULL)") else { return }
        var statement: OpaquePointer?
        let prepared = sqlite3_prepare_v2(db, "SELECT version FROM search_metadata LIMIT 1", -1, &statement, nil) == SQLITE_OK
        let version = prepared && sqlite3_step(statement) == SQLITE_ROW ? sqlite3_column_int(statement, 0) : 0
        sqlite3_finalize(statement)
        if version != Self.searchSchemaVersion {
            if searchIndexSourceCount() == 0 && authorSearchSourceCount() == 0 {
                _ = execute(sql: "DELETE FROM search_metadata; INSERT INTO search_metadata VALUES (\(Self.searchSchemaVersion))")
                isFullTextSearchAvailable = true
                return
            }
            if rebuildIfNeeded {
                guard rebuildSearchIndex() else { return }
            } else {
                isFullTextSearchAvailable = false
                return
            }
        }
        isFullTextSearchAvailable = true
    }

    @discardableResult
    func rebuildSearchIndex(progress: ((Int, Int) -> Void)? = nil) -> Bool {
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return false }
        let collectionTotal = searchIndexSourceCount()
        let authorTotal = authorSearchSourceCount()
        let total = collectionTotal + authorTotal
        var completed = 0
        var success = execute(sql: "DELETE FROM collection_search") && execute(sql: "DELETE FROM author_search")
        progress?(0, total)
        let columns = "rowid, media_type, item_id, raw_title, exact_title, title, creators, tags, body"
        let chunkSize: Int64 = 40
        if success, let bounds = searchIndexSourceBounds(view: "collection_search_source") {
            var lower = bounds.min
            while lower <= bounds.max {
                let upper = lower + chunkSize
                let sql = "INSERT INTO collection_search (\(columns)) SELECT \(columns) FROM collection_search_source WHERE rowid >= \(lower) AND rowid < \(upper) ORDER BY rowid"
                guard execute(sql: sql) else {
                    success = false
                    break
                }
                completed += Int(sqlite3_changes(db))
                progress?(min(completed, total), total)
                lower = upper
            }
        }
        let authorColumns = "rowid, author_id, raw_name, exact_name, exact_original, names, meta, body"
        if success, let bounds = searchIndexSourceBounds(view: "author_search_source") {
            var lower = bounds.min
            while lower <= bounds.max {
                let upper = lower + chunkSize
                let sql = "INSERT INTO author_search (\(authorColumns)) SELECT \(authorColumns) FROM author_search_source WHERE rowid >= \(lower) AND rowid < \(upper) ORDER BY rowid"
                guard execute(sql: sql) else {
                    success = false
                    break
                }
                completed += Int(sqlite3_changes(db))
                progress?(min(completed, total), total)
                lower = upper
            }
        }
        success = success
            && completed == total
            && execute(sql: "DELETE FROM search_metadata")
            && execute(sql: "INSERT INTO search_metadata VALUES (\(Self.searchSchemaVersion))")
        if success && execute(sql: "COMMIT") {
            isFullTextSearchAvailable = true
            return true
        }
        _ = execute(sql: "ROLLBACK")
        return false
    }

    private func searchIndexSourceBounds(view: String) -> (min: Int64, max: Int64)? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT MIN(rowid), MAX(rowid) FROM \(view)", -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW,
              sqlite3_column_type(statement, 0) != SQLITE_NULL,
              sqlite3_column_type(statement, 1) != SQLITE_NULL else { return nil }
        return (sqlite3_column_int64(statement, 0), sqlite3_column_int64(statement, 1))
    }

    func orphanAuthorCount() -> Int {
        syncAuthorsFromBooks()
        let sql = """
        SELECT COUNT(*) FROM authors a
        WHERE NOT EXISTS (SELECT 1 FROM books b WHERE b.author_id = a.id OR b.translator_id = a.id)
          AND NOT EXISTS (SELECT 1 FROM book_contributors bc JOIN books b ON b.id = bc.book_id WHERE bc.author_id = a.id)
          AND NOT EXISTS (
              SELECT 1 FROM author_work_map m
              WHERE m.author_id = a.id
                AND (m.media_type != 'book' OR EXISTS (SELECT 1 FROM books b WHERE b.id = m.item_id))
          )
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    @discardableResult
    func deleteOrphanAuthors() -> Int? {
        syncAuthorsFromBooks()
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return nil }
        let cleanup = execute(sql: "DELETE FROM book_contributors WHERE book_id NOT IN (SELECT id FROM books)")
            && execute(sql: "DELETE FROM author_work_map WHERE media_type = 'book' AND item_id NOT IN (SELECT id FROM books)")
        let deleteSQL = """
        DELETE FROM authors
        WHERE NOT EXISTS (SELECT 1 FROM books b WHERE b.author_id = authors.id OR b.translator_id = authors.id)
          AND NOT EXISTS (SELECT 1 FROM book_contributors bc WHERE bc.author_id = authors.id)
          AND NOT EXISTS (SELECT 1 FROM author_work_map m WHERE m.author_id = authors.id)
        """
        guard cleanup, execute(sql: deleteSQL) else {
            _ = execute(sql: "ROLLBACK")
            return nil
        }
        let deleted = Int(sqlite3_changes(db))
        if execute(sql: "COMMIT") {
            return deleted
        }
        _ = execute(sql: "ROLLBACK")
        return nil
    }

    @discardableResult
    func clearBookData() -> Bool {
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return false }
        let statements = [
            "DELETE FROM book_contributors",
            "DELETE FROM book_categories",
            "DELETE FROM author_work_map WHERE media_type = 'book'",
            "DELETE FROM books",
            "DELETE FROM authors",
            "DELETE FROM collection_search WHERE media_type = 'book'",
            "DELETE FROM author_search",
            "DELETE FROM sqlite_sequence WHERE name IN ('books', 'authors')"
        ]
        let success = statements.allSatisfy { execute(sql: $0) }
        if success && execute(sql: "COMMIT") {
            isFullTextSearchAvailable = true
            return true
        }
        _ = execute(sql: "ROLLBACK")
        return false
    }

    @discardableResult
    func clearAllData() -> Bool {
        guard execute(sql: "BEGIN IMMEDIATE TRANSACTION") else { return false }
        let statements = [
            "DELETE FROM book_contributors",
            "DELETE FROM book_categories",
            "DELETE FROM author_work_map",
            "DELETE FROM books",
            "DELETE FROM authors",
            "DELETE FROM magazines",
            "DELETE FROM music_records",
            "DELETE FROM collection_search",
            "DELETE FROM author_search",
            "DELETE FROM search_metadata",
            "DELETE FROM sqlite_sequence WHERE name IN ('books', 'authors', 'magazines', 'music_records', 'author_work_map')"
        ]
        let success = statements.allSatisfy { execute(sql: $0) }
        if success && execute(sql: "COMMIT") {
            isFullTextSearchAvailable = true
            return true
        }
        _ = execute(sql: "ROLLBACK")
        return false
    }

    private func searchIndexSourceCount() -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM collection_search_source", -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    private func authorSearchSourceCount() -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM author_search_source", -1, &statement, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(statement) }
        return sqlite3_step(statement) == SQLITE_ROW ? Int(sqlite3_column_int64(statement, 0)) : 0
    }

    func searchAuthors(_ query: String, role: BookContributionRole? = nil) -> [AuthorSearchHit] {
        guard let expression = LocalSearchTokenizer.matchExpression(query) else { return [] }
        guard isFullTextSearchAvailable else { return fallbackAuthorSearch(query, role: role) }
        let roleFilter: String
        switch role {
        case .none:
            roleFilter = ""
        case .author:
            roleFilter = """
            AND (
                EXISTS (SELECT 1 FROM book_contributors bc WHERE bc.author_id = author_search.author_id AND bc.role = 'author')
                OR EXISTS (SELECT 1 FROM books b WHERE b.author_id = author_search.author_id)
                OR EXISTS (SELECT 1 FROM author_work_map m WHERE m.author_id = author_search.author_id AND m.media_type = 'book' AND m.role = 'author')
            )
            """
        case .translator:
            roleFilter = """
            AND (
                EXISTS (SELECT 1 FROM book_contributors bc WHERE bc.author_id = author_search.author_id AND bc.role = 'translator')
                OR EXISTS (SELECT 1 FROM books b WHERE b.translator_id = author_search.author_id)
                OR EXISTS (SELECT 1 FROM author_work_map m WHERE m.author_id = author_search.author_id AND m.media_type = 'book' AND m.role = 'translator')
            )
            """
        }
        let sql = """
        SELECT author_id, raw_name, bm25(author_search, 0, 0, 0, 0, 10, 5, 1) AS score
        FROM author_search WHERE author_search MATCH ?
        \(roleFilter)
        ORDER BY CASE WHEN exact_name = ? OR exact_original = ? THEN 0 ELSE 1 END, score, author_id DESC
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return fallbackAuthorSearch(query, role: role) }
        defer { sqlite3_finalize(statement) }
        let folded = LocalSearchTokenizer.folded(query)
        bind(expression, at: 1, statement)
        bind(folded, at: 2, statement)
        bind(folded, at: 3, statement)
        var hits: [AuthorSearchHit] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            hits.append(AuthorSearchHit(
                authorID: sqlite3_column_int64(statement, 0),
                name: colString(statement, index: 1),
                score: sqlite3_column_double(statement, 2)
            ))
            step = sqlite3_step(statement)
        }
        return step == SQLITE_DONE ? hits : fallbackAuthorSearch(query, role: role)
    }

    private func fallbackAuthorSearch(_ query: String, role: BookContributionRole?) -> [AuthorSearchHit] {
        let folded = LocalSearchTokenizer.folded(query)
        let books = role == nil ? [] : fetchBooks()
        let mappings = role == nil ? [] : fetchMappings()
        let matches = fetchAuthors().filter { author in
            let candidate = [author.name, author.originalName, author.country, author.era, author.representativeWorks, author.biography].joined(separator: " ")
            guard SearchNormalizer.fuzzyMatch(query, candidate: candidate) else { return false }
            guard let role else { return true }
            return !booksLinked(to: author, role: role, in: books, mappings: mappings).isEmpty
        }
        return matches.compactMap { author -> (AuthorSearchHit, Int)? in
            guard let id = author.id else { return nil }
            let exact = LocalSearchTokenizer.folded(author.name) == folded || LocalSearchTokenizer.folded(author.originalName) == folded ? 0 : 1
            return (AuthorSearchHit(authorID: id, name: author.name, score: 0), exact)
        }
        .sorted { $0.1 == $1.1 ? $0.0.authorID > $1.0.authorID : $0.1 < $1.1 }
        .map(\.0)
    }

    func searchCollection(_ query: String, mediaType: MediaType? = nil) -> [CollectionSearchHit] {
        guard let expression = LocalSearchTokenizer.matchExpression(query) else { return [] }
        guard isFullTextSearchAvailable else { return fallbackSearch(query, mediaType: mediaType) }
        let sql = """
        SELECT media_type, item_id, raw_title, bm25(collection_search, 0, 0, 0, 0, 10, 5, 6, 1) AS score
        FROM collection_search WHERE collection_search MATCH ?
        \(mediaType == nil ? "" : "AND media_type = ?")
        ORDER BY CASE WHEN exact_title = ? THEN 0 ELSE 1 END, score, media_type, item_id DESC
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return fallbackSearch(query, mediaType: mediaType) }
        defer { sqlite3_finalize(statement) }
        bind(expression, at: 1, statement)
        if let mediaType { bind(mediaType.rawValue, at: 2, statement) }
        bind(LocalSearchTokenizer.folded(query), at: mediaType == nil ? 2 : 3, statement)
        var hits: [CollectionSearchHit] = []
        var step = sqlite3_step(statement)
        while step == SQLITE_ROW {
            if let type = MediaType(rawValue: colString(statement, index: 0)) {
                hits.append(CollectionSearchHit(mediaType: type, itemID: sqlite3_column_int64(statement, 1), title: colString(statement, index: 2), score: sqlite3_column_double(statement, 3)))
            }
            step = sqlite3_step(statement)
        }
        return step == SQLITE_DONE ? hits : fallbackSearch(query, mediaType: mediaType)
    }

    // Keep collections searchable on SQLite builds without FTS5 support.
    private func fallbackSearch(_ query: String, mediaType: MediaType?) -> [CollectionSearchHit] {
        var hits: [CollectionSearchHit] = []
        if mediaType == nil || mediaType == .book {
            hits += fetchBooks().filter { SearchNormalizer.fuzzyMatch(query, candidate: $0.searchableText) }.compactMap { book in
                book.id.map { CollectionSearchHit(mediaType: .book, itemID: $0, title: book.title, score: 0) }
            }
        }
        if mediaType == nil || mediaType == .magazine {
            hits += fetchMagazines().filter { SearchNormalizer.fuzzyMatch(query, candidate: $0.searchableText) }.compactMap { item in
                item.id.map { CollectionSearchHit(mediaType: .magazine, itemID: $0, title: item.name, score: 0) }
            }
        }
        if mediaType == nil || mediaType == .music {
            hits += fetchMusic().filter { SearchNormalizer.fuzzyMatch(query, candidate: $0.searchableText) }.compactMap { item in
                item.id.map { CollectionSearchHit(mediaType: .music, itemID: $0, title: item.title, score: 0) }
            }
        }
        return hits
    }
}


extension DatabaseManager {
    private func contributorBookIDs(authorID: Int64?, role: BookContributionRole?) -> Set<Int64> {
        guard let authorID else { return [] }
        var statement: OpaquePointer?
        let sql = "SELECT book_id FROM book_contributors WHERE author_id = ?" + (role == nil ? "" : " AND role = ?")
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(statement) }
        bind(authorID, at: 1, statement)
        if let role { bind(role.rawValue, at: 2, statement) }
        var ids: Set<Int64> = []
        while sqlite3_step(statement) == SQLITE_ROW { ids.insert(sqlite3_column_int64(statement, 0)) }
        return ids
    }
}
