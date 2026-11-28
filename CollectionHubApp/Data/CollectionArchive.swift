import Foundation

struct CollectionArchive: Codable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var exportedAt: Date
    var books: [BookRecord]
    var authors: [AuthorRecord]
    var categoryDimensions: [BookCategoryDimension]

    enum CodingKeys: String, CodingKey {
        case schemaVersion, exportedAt, books, authors, categoryDimensions
    }

    init(
        schemaVersion: Int = CollectionArchive.currentSchemaVersion,
        exportedAt: Date = Date(),
        books: [BookRecord],
        authors: [AuthorRecord] = [],
        categoryDimensions: [BookCategoryDimension] = []
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.books = books
        self.authors = authors
        self.categoryDimensions = categoryDimensions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        exportedAt = try c.decode(Date.self, forKey: .exportedAt)
        books = try c.decodeIfPresent([BookRecord].self, forKey: .books) ?? []
        authors = try c.decodeIfPresent([AuthorRecord].self, forKey: .authors) ?? []
        categoryDimensions = try c.decodeIfPresent([BookCategoryDimension].self, forKey: .categoryDimensions) ?? []
    }

    struct BookRecord: Codable, Sendable {
        var isbn: String
        var title: String
        var detailURL: String
        var coverImageURL: String
        var authors: [String]
        var translators: [String]
        var publisher: String
        var price: String
        var pageCount: String
        var publishDate: String
        var publicationDate: String
        var summary: String
        var tags: [String]
        var categories: [BookCategoryAssignment]
        var readingStatus: String

        init(isbn: String, title: String, detailURL: String, coverImageURL: String, authors: [String], translators: [String], publisher: String, price: String, pageCount: String, publishDate: String, publicationDate: String, summary: String, tags: [String], categories: [BookCategoryAssignment] = [], readingStatus: String) {
            self.isbn = isbn; self.title = title; self.detailURL = detailURL; self.coverImageURL = coverImageURL
            self.authors = authors; self.translators = translators; self.publisher = publisher; self.price = price
            self.pageCount = pageCount; self.publishDate = publishDate; self.publicationDate = publicationDate
            self.summary = summary; self.tags = tags; self.categories = BookCategoryAssignment.normalized(categories)
            self.readingStatus = readingStatus
        }

        init(book: Book) {
            self.init(
                isbn: book.isbn,
                title: book.title,
                detailURL: book.detailURL,
                coverImageURL: book.coverImageURL,
                authors: book.authorNames,
                translators: book.translatorNames,
                publisher: book.publisher,
                price: book.price,
                pageCount: book.pageCount,
                publishDate: book.publishDate,
                publicationDate: book.publicationDate,
                summary: book.summary,
                tags: [],
                categories: book.categories,
                readingStatus: book.readingStatus.rawValue
            )
        }

        mutating func copy(_ field: BookMergeField, from source: BookRecord) {
            switch field {
            case .title: title = source.title
            case .detailURL: detailURL = source.detailURL
            case .coverImageURL: coverImageURL = source.coverImageURL
            case .authors: authors = source.authors
            case .translators: translators = source.translators
            case .publisher: publisher = source.publisher
            case .price: price = source.price
            case .pageCount: pageCount = source.pageCount
            case .publishDate: publishDate = source.publishDate
            case .publicationDate: publicationDate = source.publicationDate
            case .summary: summary = source.summary
            case .tags: tags = source.tags
            case .categories: categories = source.categories
            case .readingStatus: readingStatus = source.readingStatus
            }
        }

        enum CodingKeys: String, CodingKey {
            case isbn, title, detailURL, coverImageURL, authors, translators, publisher, price, pageCount, publishDate, publicationDate, summary, tags, categories, readingStatus
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            isbn = try c.decode(String.self, forKey: .isbn)
            title = try c.decode(String.self, forKey: .title)
            detailURL = try c.decode(String.self, forKey: .detailURL)
            coverImageURL = try c.decode(String.self, forKey: .coverImageURL)
            authors = try c.decode([String].self, forKey: .authors)
            translators = try c.decode([String].self, forKey: .translators)
            publisher = try c.decode(String.self, forKey: .publisher)
            price = try c.decode(String.self, forKey: .price)
            pageCount = try c.decode(String.self, forKey: .pageCount)
            publishDate = try c.decode(String.self, forKey: .publishDate)
            publicationDate = try c.decode(String.self, forKey: .publicationDate)
            summary = try c.decode(String.self, forKey: .summary)
            tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
            categories = BookCategoryAssignment.normalized(try c.decodeIfPresent([BookCategoryAssignment].self, forKey: .categories) ?? [])
            readingStatus = try c.decode(String.self, forKey: .readingStatus)
        }
    }

    struct AuthorRecord: Codable, Sendable {
        var name: String
        var country: String?
        var originalName: String
        var biography: String
        var representativeWorks: String
        var era: String?
    }
}

struct CollectionImportSummary {
    var books = 0
    var authors = 0

    var description: String {
        "已导入 \(books) 本书和 \(authors) 位作者"
    }
}

struct CollectionImportProgress: Sendable {
    enum Phase: String, Sendable {
        case preparing = "正在准备"
        case authors = "正在导入作者"
        case books = "正在导入书籍"
        case indexing = "正在建立搜索索引"
    }

    var phase: Phase
    var completed: Int
    var total: Int

    var fraction: Double {
        guard total > 0 else { return 0 }
        return min(1, max(0, Double(completed) / Double(total)))
    }
}

enum CollectionMergeSource: String, CaseIterable, Identifiable, Sendable {
    case local = "本地"
    case imported = "导入"

    var id: String { rawValue }
}

enum CollectionMergeStrategy: String, CaseIterable, Identifiable, Sendable {
    case fillMissing = "仅补全空字段"
    case keepLocal = "全部保留本地"
    case useImported = "全部使用导入"
    case custom = "自定义"

    var id: String { rawValue }
}

enum BookMergeField: String, CaseIterable, Identifiable, Sendable {
    case title = "书名"
    case detailURL = "详情链接"
    case coverImageURL = "封面"
    case authors = "作者"
    case translators = "译者"
    case publisher = "出版社"
    case price = "价格"
    case pageCount = "页数"
    case publishDate = "出版时间"
    case publicationDate = "出版日期"
    case summary = "内容简介"
    case tags = "标签"
    case categories = "类目"
    case readingStatus = "阅读状态"

    var id: String { rawValue }
}

struct BookImportConflict: Identifiable, Sendable {
    var id: String { imported.isbn }
    let local: CollectionArchive.BookRecord
    let imported: CollectionArchive.BookRecord
    var choices: [BookMergeField: CollectionMergeSource]

    var differingFields: [BookMergeField] {
        BookMergeField.allCases.filter { value(for: $0, in: local) != value(for: $0, in: imported) }
    }

    func value(for field: BookMergeField, source: CollectionMergeSource) -> String {
        value(for: field, in: source == .local ? local : imported)
    }

    mutating func apply(_ strategy: CollectionMergeStrategy) {
        for field in differingFields {
            switch strategy {
            case .keepLocal:
                choices[field] = .local
            case .useImported:
                choices[field] = .imported
            case .fillMissing:
                choices[field] = value(for: field, in: local).isEmpty ? .imported : .local
            case .custom:
                break
            }
        }
    }

    func resolved() -> CollectionArchive.BookRecord {
        var result = imported
        for field in differingFields where choices[field] == .local {
            result.copy(field, from: local)
        }
        return result
    }

    private func value(for field: BookMergeField, in record: CollectionArchive.BookRecord) -> String {
        switch field {
        case .title: return record.title
        case .detailURL: return record.detailURL
        case .coverImageURL: return record.coverImageURL
        case .authors: return record.authors.joined(separator: " / ")
        case .translators: return record.translators.joined(separator: " / ")
        case .publisher: return record.publisher
        case .price: return record.price
        case .pageCount: return record.pageCount
        case .publishDate: return record.publishDate
        case .publicationDate: return record.publicationDate
        case .summary: return record.summary
        case .tags: return record.tags.joined(separator: " / ")
        case .categories: return record.categories.map { ($0.isPrimary ? "主类目：" : "") + [$0.majorID, $0.secondaryID, $0.tertiaryID].filter { !$0.isEmpty }.joined(separator: " > ") }.joined(separator: "；")
        case .readingStatus: return record.readingStatus
        }
    }
}

struct CollectionImportPlan: Identifiable, Sendable {
    let id = UUID()
    let archive: CollectionArchive
    var conflicts: [BookImportConflict]
    let newBookCount: Int
    let unchangedBookCount: Int

    var resolvedArchive: CollectionArchive {
        var result = archive
        let resolved = Dictionary(uniqueKeysWithValues: conflicts.map { ($0.id, $0.resolved()) })
        result.books = archive.books.map { resolved[$0.isbn] ?? $0 }
        return result
    }
}

enum CollectionArchiveError: LocalizedError {
    case unsupportedSchema(Int)
    case invalidBook(String)
    case invalidCategory(String)
    case databaseWriteFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedSchema(let version):
            return "不支持 schemaVersion \(version)，当前仅支持 \(CollectionArchive.currentSchemaVersion)。"
        case .invalidBook(let title):
            return title.isEmpty ? "存在缺少书名的书籍记录。" : "书籍“\(title)”的数据无效。"
        case .invalidCategory(let id):
            return "书籍类目引用了不存在或层级不正确的类目 ID：\(id)。"
        case .databaseWriteFailed(let item):
            return "写入“\(item)”时失败，导入已取消。"
        }
    }
}

enum CollectionArchiveService {
    static func prepareImport(
        _ archive: CollectionArchive,
        database: DatabaseManager = .shared
    ) -> CollectionImportPlan {
        let existing = Dictionary(uniqueKeysWithValues: database.fetchBooks().map {
            ($0.isbn, CollectionArchive.BookRecord(book: $0))
        })
        var conflictsByISBN: [String: BookImportConflict] = [:]
        var newISBNs = Set<String>()
        var unchangedISBNs = Set<String>()

        for imported in archive.books {
            guard let local = existing[imported.isbn] else {
                newISBNs.insert(imported.isbn)
                continue
            }
            var conflict = BookImportConflict(local: local, imported: imported, choices: [:])
            if conflict.differingFields.isEmpty {
                unchangedISBNs.insert(imported.isbn)
            } else {
                conflict.apply(.fillMissing)
                conflictsByISBN[imported.isbn] = conflict
            }
        }
        var order: [String: Int] = [:]
        for (index, book) in archive.books.enumerated() where order[book.isbn] == nil {
            order[book.isbn] = index
        }
        let conflicts = conflictsByISBN.values.sorted {
            order[$0.id, default: .max] < order[$1.id, default: .max]
        }
        return CollectionImportPlan(
            archive: archive,
            conflicts: conflicts,
            newBookCount: newISBNs.count,
            unchangedBookCount: unchangedISBNs.count
        )
    }

    static func makeArchive(database: DatabaseManager = .shared) -> CollectionArchive {
        CollectionArchive(
            schemaVersion: CollectionArchive.currentSchemaVersion,
            exportedAt: Date(),
            books: database.fetchBooks().map {
                CollectionArchive.BookRecord(
                    isbn: $0.isbn,
                    title: $0.title,
                    detailURL: $0.detailURL,
                    coverImageURL: $0.coverImageURL,
                    authors: $0.authorNames,
                    translators: $0.translatorNames,
                    publisher: $0.publisher,
                    price: $0.price,
                    pageCount: $0.pageCount,
                    publishDate: $0.publishDate,
                    publicationDate: $0.publicationDate,
                    summary: $0.summary,
                    tags: [],
                    categories: $0.categories,
                    readingStatus: $0.readingStatus.rawValue
                )
            },
            authors: database.fetchAuthors().map {
                CollectionArchive.AuthorRecord(
                    name: $0.name,
                    country: $0.country.isEmpty ? nil : $0.country,
                    originalName: $0.originalName,
                    biography: $0.biography,
                    representativeWorks: $0.representativeWorks,
                    era: $0.era.isEmpty ? nil : $0.era
                )
            },
            categoryDimensions: database.fetchCategoryDimensions()
        )
    }

    static func encode(_ archive: CollectionArchive) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(archive)
    }

    static func decode(_ data: Data) throws -> CollectionArchive {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(CollectionArchive.self, from: data)
        guard archive.schemaVersion == CollectionArchive.currentSchemaVersion else {
            throw CollectionArchiveError.unsupportedSchema(archive.schemaVersion)
        }
        let dimensions = Dictionary(uniqueKeysWithValues: archive.categoryDimensions.map { ($0.id, $0) })
        for book in archive.books {
            for category in book.categories {
                guard dimensions[category.majorID]?.level == 1 else { throw CollectionArchiveError.invalidCategory(category.majorID) }
                if !category.secondaryID.isEmpty {
                    guard let secondary = dimensions[category.secondaryID], secondary.level == 2,
                          secondary.parentID == category.majorID else { throw CollectionArchiveError.invalidCategory(category.secondaryID) }
                }
                if !category.tertiaryID.isEmpty {
                    guard let tertiary = dimensions[category.tertiaryID], tertiary.level == 3,
                          tertiary.parentID == category.secondaryID else { throw CollectionArchiveError.invalidCategory(category.tertiaryID) }
                }
            }
        }
        return archive
    }

    static func importArchive(
        _ archive: CollectionArchive,
        into database: DatabaseManager = .shared,
        progress: ((CollectionImportProgress) -> Void)? = nil
    ) throws -> CollectionImportSummary {
        guard archive.schemaVersion == CollectionArchive.currentSchemaVersion else {
            throw CollectionArchiveError.unsupportedSchema(archive.schemaVersion)
        }
        let itemTotal = archive.authors.count + archive.books.count
        var completed = 0
        progress?(CollectionImportProgress(phase: .preparing, completed: 0, total: itemTotal))
        guard database.beginBulkImport() else {
            throw CollectionArchiveError.databaseWriteFailed("准备批量导入")
        }
        if !archive.categoryDimensions.isEmpty && !database.replaceCategoryDimensions(archive.categoryDimensions) {
            _ = database.finishBulkImport()
            throw CollectionArchiveError.databaseWriteFailed("类目维度")
        }
        guard database.execute(sql: "BEGIN IMMEDIATE TRANSACTION") else {
            _ = database.finishBulkImport()
            throw CollectionArchiveError.databaseWriteFailed("数据库事务")
        }

        do {
            var summary = CollectionImportSummary()
            for (index, item) in archive.authors.enumerated() {
                guard !item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
                let author = Author(
                    id: nil,
                    name: item.name,
                    country: item.country ?? "",
                    originalName: item.originalName,
                    biography: item.biography,
                    representativeWorks: item.representativeWorks,
                    era: item.era ?? ""
                )
                guard database.upsertAuthor(author, preserveExistingMetadata: true) != nil else {
                    throw CollectionArchiveError.databaseWriteFailed(item.name)
                }
                summary.authors += 1
                completed += 1
                if index.isMultiple(of: 10) || index == archive.authors.count - 1 {
                    progress?(CollectionImportProgress(phase: .authors, completed: completed, total: itemTotal))
                }
            }

            for (index, item) in archive.books.enumerated() {
                guard !item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw CollectionArchiveError.invalidBook(item.title)
                }
                let book = Book(
                    id: nil,
                    isbn: item.isbn,
                    title: item.title,
                    detailURL: item.detailURL,
                    coverImageURL: item.coverImageURL,
                    author: item.authors.joined(separator: " / "),
                    translator: item.translators.joined(separator: " / "),
                    publisher: item.publisher,
                    price: item.price,
                    pageCount: item.pageCount,
                    publishDate: item.publishDate,
                    publicationDate: item.publicationDate,
                    summary: item.summary,
                    tags: [],
                    categories: item.categories,
                    readingStatus: ReadingStatus(rawValue: item.readingStatus) ?? .unread
                )
                guard database.upsertBook(book) else {
                    throw CollectionArchiveError.databaseWriteFailed(item.title)
                }
                summary.books += 1
                completed += 1
                if index.isMultiple(of: 10) || index == archive.books.count - 1 {
                    progress?(CollectionImportProgress(phase: .books, completed: completed, total: itemTotal))
                }
            }

            guard database.execute(sql: "COMMIT") else {
                throw CollectionArchiveError.databaseWriteFailed("提交事务")
            }
            progress?(CollectionImportProgress(phase: .indexing, completed: 0, total: max(1, itemTotal)))
            guard database.finishBulkImport(progress: { indexed, indexTotal in
                progress?(CollectionImportProgress(
                    phase: .indexing,
                    completed: indexed,
                    total: max(1, indexTotal)
                ))
            }) else {
                throw CollectionArchiveError.databaseWriteFailed("搜索索引")
            }
            return summary
        } catch {
            _ = database.execute(sql: "ROLLBACK")
            _ = database.finishBulkImport()
            throw error
        }
    }
}
