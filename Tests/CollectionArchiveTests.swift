import Foundation

@main
struct CollectionArchiveTests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("CollectionArchiveTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let source = DatabaseManager(databaseURL: folder.appendingPathComponent("source.sqlite"))
        precondition(source.upsertBook(Book(
            id: nil,
            isbn: "9787111128069",
            title: "测试书",
            detailURL: "https://example.com/book",
            coverImageURL: "",
            author: "作者甲 / 作者乙",
            translator: "译者甲",
            publisher: "测试出版社",
            price: "42.00",
            pageCount: "320",
            publishDate: "2026",
            publicationDate: "2026-11-09",
            summary: "用于测试 JSON 往返。",
            tags: ["测试", "收藏"],
            readingStatus: .reading
        )))
        precondition(source.upsertBook(Book(
            id: nil,
            isbn: "",
            title: "无 ISBN 手动书籍",
            detailURL: "",
            coverImageURL: "",
            author: "",
            translator: "",
            publisher: "",
            price: "",
            pageCount: "",
            publishDate: "",
            publicationDate: "",
            summary: "",
            tags: []
        )))
        precondition(source.upsertMagazine(Magazine(
            id: nil, name: "测试杂志", serialNumber: "ISSN-TEST", edition: "创刊号", summary: "摘要"
        )))
        precondition(source.upsertMusic(MusicRecord(
            id: nil, title: "测试唱片", coverImageURL: "", creator: "演奏者",
            works: ["作品一"], medium: "CD", uniqueCode: "MUSIC-TEST", ispfRoute: ""
        )))

        let data = try CollectionArchiveService.encode(CollectionArchiveService.makeArchive(database: source))
        let encodedObject = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        precondition(encodedObject["magazines"] == nil && encodedObject["music"] == nil)
        let decoded = try CollectionArchiveService.decode(data)
        precondition(decoded.schemaVersion == 1)
        precondition(decoded.books.contains { $0.title == "测试书" && $0.authors == ["作者甲", "作者乙"] })

        var legacyObject = encodedObject
        legacyObject["magazines"] = [["name": "旧杂志", "serialNumber": "OLD-MAG", "edition": "1", "summary": ""]]
        legacyObject["music"] = [["title": "旧唱片", "coverImageURL": "", "creator": "A", "works": [], "medium": "CD", "uniqueCode": "OLD-MUS", "ispfRoute": ""]]
        let legacyData = try JSONSerialization.data(withJSONObject: legacyObject)
        let legacyDecoded = try CollectionArchiveService.decode(legacyData)
        precondition(legacyDecoded.books.count == decoded.books.count)

        var nullMetadataObject = encodedObject
        nullMetadataObject["authors"] = [[
            "name": "缺省作者",
            "country": NSNull(),
            "originalName": "",
            "biography": "",
            "representativeWorks": "",
            "era": NSNull()
        ]]
        let nullMetadataData = try JSONSerialization.data(withJSONObject: nullMetadataObject)
        let nullMetadataArchive = try CollectionArchiveService.decode(nullMetadataData)
        precondition(nullMetadataArchive.authors.first?.name == "缺省作者")
        precondition(nullMetadataArchive.authors.first?.country == nil)
        precondition(nullMetadataArchive.authors.first?.era == nil)

        let destination = DatabaseManager(databaseURL: folder.appendingPathComponent("destination.sqlite"))
        var progressEvents: [CollectionImportProgress] = []
        let summary = try CollectionArchiveService.importArchive(decoded, into: destination) {
            progressEvents.append($0)
        }
        precondition(summary.books == 2 && summary.authors == 3)
        let importedBooks = destination.fetchBooks()
        precondition(importedBooks.contains { $0.title == "测试书" && $0.readingStatus == .reading })
        precondition(importedBooks.contains { $0.title == "测试书" && $0.translatorNames == ["译者甲"] })
        precondition(importedBooks.contains { $0.title == "无 ISBN 手动书籍" && $0.isbn.isEmpty })
        precondition(progressEvents.first?.phase == .preparing)
        precondition(progressEvents.last?.phase == .indexing)
        precondition(destination.isFullTextSearchAvailable)
        precondition(destination.searchCollection("测试书").contains { $0.mediaType == .book })
        precondition(destination.fetchMagazines().isEmpty)
        precondition(destination.fetchMusic().isEmpty)

        var changedArchive = decoded
        let changedIndex = changedArchive.books.firstIndex { $0.isbn == "9787111128069" }!
        changedArchive.books[changedIndex].title = "导入标题"
        changedArchive.books[changedIndex].coverImageURL = "https://example.com/new-cover.jpg"
        var plan = CollectionArchiveService.prepareImport(changedArchive, database: destination)
        precondition(plan.newBookCount == 0)
        precondition(plan.conflicts.count == 1)
        precondition(plan.conflicts[0].differingFields.contains(.title))
        precondition(plan.conflicts[0].differingFields.contains(.coverImageURL))
        precondition(plan.conflicts[0].choices[.title] == .local)
        precondition(plan.conflicts[0].choices[.coverImageURL] == .imported)
        plan.conflicts[0].choices[.title] = .imported
        let merged = plan.resolvedArchive.books.first { $0.isbn == "9787111128069" }!
        precondition(merged.title == "导入标题")
        precondition(merged.coverImageURL == "https://example.com/new-cover.jpg")

        print("CollectionArchiveTests passed")
    }
}
