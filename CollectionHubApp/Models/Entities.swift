import Foundation

enum MediaType: String, CaseIterable, Codable {
    case book
    case magazine
    case music
}

struct Book: Identifiable, Hashable {
    var id: Int64?
    var isbn: String
    var title: String
    var detailURL: String
    var coverImageURL: String
    var author: String
    var translator: String
    var publisher: String
    var price: String
    var pageCount: String
    var publishDate: String
    var publicationDate: String
    var summary: String
    var authorBio: String
    var tags: [String]

    var identifier: String { isbn }
}

enum BookSearchSource: String, Codable {
    case douban
    case openLiberary
}

struct BookSearchCandidate: Identifiable, Hashable {
    let id = UUID()
    var book: Book
    var source: BookSearchSource
}

struct Magazine: Identifiable, Hashable {
    var id: Int64?
    var name: String
    var serialNumber: String
    var edition: String
    var summary: String

    var identifier: String { serialNumber }
}

struct MusicRecord: Identifiable, Hashable {
    var id: Int64?
    var title: String
    var coverImageURL: String
    var creator: String
    var works: [String]
    var medium: String
    var uniqueCode: String
    var ispfRoute: String

    var identifier: String { uniqueCode }
}

struct Author: Identifiable, Hashable {
    var id: Int64?
    var name: String
    var profile: String
    var aliases: [String]
}

struct AuthorWorkMap: Identifiable, Hashable {
    var id: Int64?
    var authorId: Int64
    var mediaType: MediaType
    var itemId: Int64
    var itemDisplayName: String
}

protocol CollectionItem {
    var id: Int64? { get set }
    var identifier: String { get }
}

extension Book: CollectionItem {}
extension Magazine: CollectionItem {}
extension MusicRecord: CollectionItem {}
