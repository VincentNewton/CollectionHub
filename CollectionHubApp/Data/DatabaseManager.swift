import Foundation
import SQLite3

final class DatabaseManager {
    static let shared = DatabaseManager()

    private var db: OpaquePointer?

    init(databaseURL: URL? = nil) {
        openDatabase(at: databaseURL)
        createTablesIfNeeded()
        migrateSchemaIfNeeded()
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
            author_bio TEXT,
            tags TEXT,
            normalized TEXT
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
            normalized TEXT
        );
        CREATE TABLE IF NOT EXISTS author_work_map (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            author_id INTEGER NOT NULL,
            media_type TEXT NOT NULL,
            item_id INTEGER NOT NULL,
            item_display_name TEXT,
            FOREIGN KEY(author_id) REFERENCES authors(id) ON DELETE CASCADE
        );
        """
        _ = execute(sql: sql)
    }

    private func migrateSchemaIfNeeded() {
        ensureColumnExists(table: "books", column: "detail_url", definition: "TEXT")
        ensureColumnExists(table: "books", column: "cover_url", definition: "TEXT")
        ensureColumnExists(table: "books", column: "page_count", definition: "TEXT")
        ensureColumnExists(table: "books", column: "publication_date", definition: "TEXT")
        ensureColumnExists(table: "books", column: "author_id", definition: "INTEGER")
        ensureColumnExists(table: "books", column: "translator_id", definition: "INTEGER")
        ensureColumnExists(table: "music_records", column: "cover_url", definition: "TEXT")
        ensureColumnExists(table: "authors", column: "era", definition: "TEXT")
        ensureColumnExists(table: "authors", column: "country", definition: "TEXT")
        ensureColumnExists(table: "authors", column: "original_name", definition: "TEXT")
        ensureColumnExists(table: "authors", column: "biography", definition: "TEXT")
        ensureColumnExists(table: "authors", column: "representative_works", definition: "TEXT")
        let needsRoleMigration = !hasColumn(table: "author_work_map", column: "role")
        ensureColumnExists(table: "author_work_map", column: "role", definition: "TEXT NOT NULL DEFAULT 'author'")
        if needsRoleMigration {
            syncAuthorsFromBooks()
            _ = execute(sql: """
            UPDATE author_work_map SET role = 'translator'
            WHERE media_type = 'book' AND EXISTS (
                SELECT 1 FROM books b WHERE b.id = author_work_map.item_id
                AND b.translator_id = author_work_map.author_id
                AND (b.author_id IS NULL OR b.author_id != author_work_map.author_id)
            )
            """)
        }
        normalizeStoredAuthorCountries()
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

    // MARK: Book CRUD
    func upsertBook(_ book: Book, updateAuthorMetadata: Bool = false) -> Bool {
        var book = book
        let identity = AuthorIdentity.parse(book.author)
        book.author = identity.name
        let authorId = ensureAuthor(named: identity.name, biography: book.authorBio, country: book.authorCountry.isEmpty ? identity.country : book.authorCountry, era: book.authorEra.isEmpty ? identity.era : book.authorEra, overwriteMetadata: updateAuthorMetadata)
        let translatorId = ensureAuthor(named: book.translator, biography: "")
        let sql = """
        INSERT INTO books (id, isbn, title, detail_url, cover_url, author, translator, publisher, price, page_count, publish_date, publication_date, summary, author_bio, tags, normalized, author_id, translator_id)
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
            author_bio=excluded.author_bio,
            tags=excluded.tags,
            normalized=excluded.normalized,
            author_id=excluded.author_id,
            translator_id=excluded.translator_id;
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
        bind(book.authorBio, at: 14, stmt)
        bind(book.tags.joined(separator: ","), at: 15, stmt)
        bind(SearchNormalizer.normalize([book.isbn, book.title, book.author, book.translator, book.publisher, book.tags.joined(separator: " ")].joined(separator: " ")), at: 16, stmt)
        bind(authorId, at: 17, stmt)
        bind(translatorId, at: 18, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchBooks(search: String = "") -> [Book] {
        let query = search.isEmpty ?
        "SELECT b.id, b.isbn, b.title, b.detail_url, b.cover_url, b.author, b.translator, b.publisher, b.price, b.page_count, b.publish_date, b.publication_date, b.summary, b.author_bio, b.tags, a.name, a.biography, t.name, a.country, a.era, a.id, t.id FROM books b LEFT JOIN authors a ON b.author_id = a.id LEFT JOIN authors t ON b.translator_id = t.id ORDER BY b.id DESC" :
        "SELECT b.id, b.isbn, b.title, b.detail_url, b.cover_url, b.author, b.translator, b.publisher, b.price, b.page_count, b.publish_date, b.publication_date, b.summary, b.author_bio, b.tags, a.name, a.biography, t.name, a.country, a.era, a.id, t.id FROM books b LEFT JOIN authors a ON b.author_id = a.id LEFT JOIN authors t ON b.translator_id = t.id WHERE b.normalized LIKE ? ORDER BY b.id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if !search.isEmpty {
            bind("%\(SearchNormalizer.normalize(search))%", at: 1, stmt)
        }

        var result: [Book] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let linkedAuthorName = colString(stmt, index: 15)
            let linkedAuthorBio = colString(stmt, index: 16)
            let linkedTranslatorName = colString(stmt, index: 17)
            result.append(Book(
                id: sqlite3_column_int64(stmt, 0),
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
                authorBio: linkedAuthorBio.isEmpty ? colString(stmt, index: 13) : linkedAuthorBio,
                tags: colString(stmt, index: 14).split(separator: ",").map(String.init),
                authorID: sqlite3_column_type(stmt, 20) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 20),
                translatorID: sqlite3_column_type(stmt, 21) == SQLITE_NULL ? nil : sqlite3_column_int64(stmt, 21),
                authorCountry: colString(stmt, index: 18),
                authorEra: colString(stmt, index: 19)
            ))
        }
        return result
    }

    func deleteBook(id: Int64) -> Bool {
        delete(table: "books", id: id)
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

    func fetchMagazines(search: String = "") -> [Magazine] {
        let query = search.isEmpty ? "SELECT id, name, serial_number, edition, summary FROM magazines ORDER BY id DESC" :
        "SELECT id, name, serial_number, edition, summary FROM magazines WHERE normalized LIKE ? ORDER BY id DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if !search.isEmpty {
            bind("%\(SearchNormalizer.normalize(search))%", at: 1, stmt)
        }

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

    func fetchMusic(search: String = "") -> [MusicRecord] {
        let query = search.isEmpty ? "SELECT id, title, cover_url, creator, works, medium, unique_code, ispf_route FROM music_records ORDER BY id DESC" :
        "SELECT id, title, cover_url, creator, works, medium, unique_code, ispf_route FROM music_records WHERE normalized LIKE ? ORDER BY id DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if !search.isEmpty {
            bind("%\(SearchNormalizer.normalize(search))%", at: 1, stmt)
        }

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
        return result
    }

    func deleteMusic(id: Int64) -> Bool {
        delete(table: "music_records", id: id)
    }

    // MARK: Author CRUD + Mapping
    func upsertAuthor(_ author: Author) -> Int64? {
        var author = author
        author.country = AuthorIdentity.normalizeCountry(author.country)
        let sql = """
        INSERT INTO authors (id, name, country, original_name, biography, representative_works, normalized, era)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name=excluded.name,
            country=excluded.country,
            era=excluded.era,
            original_name=excluded.original_name,
            biography=excluded.biography,
            representative_works=excluded.representative_works,
            normalized=excluded.normalized
        ON CONFLICT(name) DO UPDATE SET
            country=excluded.country,
            era=excluded.era,
            original_name=excluded.original_name,
            biography=excluded.biography,
            representative_works=excluded.representative_works,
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
            country=CASE WHEN \(overwriteMetadata ? 1 : 0) = 1 OR COALESCE(authors.country, '') = '' THEN excluded.country ELSE authors.country END,
            era=CASE WHEN \(overwriteMetadata ? 1 : 0) = 1 OR COALESCE(authors.era, '') = '' THEN excluded.era ELSE authors.era END,
            biography=CASE WHEN COALESCE(authors.biography, '') = '' THEN excluded.biography ELSE authors.biography END;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        let resolvedCountry = AuthorIdentity.normalizeCountry(country.isEmpty ? identity.country : country)
        let resolvedEra = era.isEmpty ? identity.era : era
        bind(identity.name, at: 1, stmt)
        bind(resolvedCountry, at: 2, stmt)
        bind(resolvedEra, at: 3, stmt)
        bind(biography, at: 4, stmt)
        bind(SearchNormalizer.normalize([identity.name, resolvedCountry, resolvedEra].joined(separator: " ")), at: 5, stmt)
        guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
        return fetchAuthorId(byName: identity.name)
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

    private func syncAuthorsFromBooks() {
        let sql = "SELECT id, author, translator, author_bio, author_id, translator_id FROM books WHERE author_id IS NULL OR translator_id IS NULL"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return }
        var pending: [(Int64, String, String, String, Bool, Bool)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            pending.append((sqlite3_column_int64(stmt, 0), colString(stmt, index: 1), colString(stmt, index: 2), colString(stmt, index: 3), sqlite3_column_type(stmt, 4) == SQLITE_NULL, sqlite3_column_type(stmt, 5) == SQLITE_NULL))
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
        let linkedIDs = Set((mappings ?? fetchMappings(authorId: author.id))
            .filter { $0.authorId == author.id && $0.mediaType == .book && (role == nil || $0.role == role) }.map(\.itemId))
        return (books ?? fetchBooks()).filter { book in
            let isAuthor = (author.id != nil && book.authorID == author.id)
                || (book.authorID == nil && AuthorIdentity.parse(book.author).name == author.name)
            let isTranslator = (author.id != nil && book.translatorID == author.id)
                || (book.translatorID == nil && AuthorIdentity.parse(book.translator).name == author.name)
            return (role != .translator && isAuthor) || (role != .author && isTranslator)
                || book.id.map { linkedIDs.contains($0) } == true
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

    private func hasColumn(table: String, column: String) -> Bool {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "PRAGMA table_info(\(table))", -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }
        while sqlite3_step(stmt) == SQLITE_ROW {
            if colString(stmt, index: 1) == column { return true }
        }
        return false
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
