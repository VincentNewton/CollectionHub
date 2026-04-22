import Foundation
import SQLite3

final class DatabaseManager {
    static let shared = DatabaseManager()

    private var db: OpaquePointer?

    private init() {
        openDatabase()
        createTablesIfNeeded()
        migrateSchemaIfNeeded()
    }

    deinit {
        sqlite3_close(db)
    }

    private func openDatabase() {
        do {
            let url = try databaseURL()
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
            profile TEXT,
            aliases TEXT,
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
        ensureColumnExists(table: "music_records", column: "cover_url", definition: "TEXT")
    }

    @discardableResult
    func execute(sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    // MARK: Book CRUD
    func upsertBook(_ book: Book) -> Bool {
        let sql = """
        INSERT INTO books (id, isbn, title, detail_url, cover_url, author, translator, publisher, price, page_count, publish_date, publication_date, summary, author_bio, tags, normalized)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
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
            normalized=excluded.normalized;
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
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchBooks(search: String = "") -> [Book] {
        let query = search.isEmpty ? "SELECT id, isbn, title, detail_url, cover_url, author, translator, publisher, price, page_count, publish_date, publication_date, summary, author_bio, tags FROM books ORDER BY id DESC" :
        "SELECT id, isbn, title, detail_url, cover_url, author, translator, publisher, price, page_count, publish_date, publication_date, summary, author_bio, tags FROM books WHERE normalized LIKE ? ORDER BY id DESC"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if !search.isEmpty {
            bind("%\(SearchNormalizer.normalize(search))%", at: 1, stmt)
        }

        var result: [Book] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(Book(
                id: sqlite3_column_int64(stmt, 0),
                isbn: colString(stmt, index: 1),
                title: colString(stmt, index: 2),
                detailURL: colString(stmt, index: 3),
                coverImageURL: colString(stmt, index: 4),
                author: colString(stmt, index: 5),
                translator: colString(stmt, index: 6),
                publisher: colString(stmt, index: 7),
                price: colString(stmt, index: 8),
                pageCount: colString(stmt, index: 9),
                publishDate: colString(stmt, index: 10),
                publicationDate: colString(stmt, index: 11),
                summary: colString(stmt, index: 12),
                authorBio: colString(stmt, index: 13),
                tags: colString(stmt, index: 14).split(separator: ",").map(String.init)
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
        let sql = """
        INSERT INTO authors (id, name, profile, aliases, normalized)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(name) DO UPDATE SET
            profile=excluded.profile,
            aliases=excluded.aliases,
            normalized=excluded.normalized;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        bind(author.id, at: 1, stmt)
        bind(author.name, at: 2, stmt)
        bind(author.profile, at: 3, stmt)
        bind(author.aliases.joined(separator: ","), at: 4, stmt)
        bind(SearchNormalizer.normalize([author.name, author.aliases.joined(separator: " ")].joined(separator: " ")), at: 5, stmt)

        guard sqlite3_step(stmt) == SQLITE_DONE else { return nil }
        if let id = author.id { return id }
        return sqlite3_last_insert_rowid(db)
    }

    func fetchAuthors(search: String = "") -> [Author] {
        let query = search.isEmpty ? "SELECT id, name, profile, aliases FROM authors ORDER BY id DESC" :
        "SELECT id, name, profile, aliases FROM authors WHERE normalized LIKE ? ORDER BY id DESC"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        if !search.isEmpty {
            bind("%\(SearchNormalizer.normalize(search))%", at: 1, stmt)
        }

        var result: [Author] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            result.append(Author(
                id: sqlite3_column_int64(stmt, 0),
                name: colString(stmt, index: 1),
                profile: colString(stmt, index: 2),
                aliases: colString(stmt, index: 3).split(separator: ",").map(String.init)
            ))
        }
        return result
    }

    func upsertMapping(_ map: AuthorWorkMap) -> Bool {
        let sql = """
        INSERT INTO author_work_map (id, author_id, media_type, item_id, item_display_name)
        VALUES (?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(stmt) }

        bind(map.id, at: 1, stmt)
        bind(map.authorId, at: 2, stmt)
        bind(map.mediaType.rawValue, at: 3, stmt)
        bind(map.itemId, at: 4, stmt)
        bind(map.itemDisplayName, at: 5, stmt)
        return sqlite3_step(stmt) == SQLITE_DONE
    }

    func fetchMappings(authorId: Int64? = nil) -> [AuthorWorkMap] {
        let query = authorId == nil ?
        "SELECT id, author_id, media_type, item_id, item_display_name FROM author_work_map ORDER BY id DESC" :
        "SELECT id, author_id, media_type, item_id, item_display_name FROM author_work_map WHERE author_id = ? ORDER BY id DESC"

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
                itemDisplayName: colString(stmt, index: 4)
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
        sqlite3_bind_text(stmt, index, NSString(string: value).utf8String, -1, nil)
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
