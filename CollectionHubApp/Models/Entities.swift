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

    var authorID: Int64? = nil
    var translatorID: Int64? = nil
    var authorCountry: String = ""
    var authorEra: String = ""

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
    var country: String
    var originalName: String
    var biography: String
    var representativeWorks: String
    var era: String = ""
}

struct AuthorWorkMap: Identifiable, Hashable {
    var id: Int64?
    var authorId: Int64
    var mediaType: MediaType
    var itemId: Int64
    var itemDisplayName: String
    var role: BookContributionRole = .author
}

protocol CollectionItem {
    var id: Int64? { get set }
    var identifier: String { get }
}

extension Book: CollectionItem {}
extension Magazine: CollectionItem {}
extension MusicRecord: CollectionItem {}

/// Parse only known metadata at the beginning, preserving middle dots inside personal names.
struct AuthorIdentity {
    var name: String
    var country: String = ""
    var era: String = ""

    private static let countries = [
        "英": "英国", "美": "美国", "法": "法国", "德": "德国", "日": "日本",
        "俄": "俄罗斯", "苏": "苏联", "苏俄": "苏联", "意": "意大利", "西": "西班牙",
        "葡": "葡萄牙", "加": "加拿大", "澳": "澳大利亚", "奥": "奥地利",
        "瑞典": "瑞典", "瑞士": "瑞士", "挪": "挪威", "丹": "丹麦", "芬": "芬兰",
        "荷": "荷兰", "比": "比利时", "波": "波兰", "捷": "捷克", "印": "印度",
        "韩": "韩国", "以": "以色列", "希": "希腊", "冰": "冰岛", "匈": "匈牙利",
        "巴西": "巴西", "阿根廷": "阿根廷", "哥伦比亚": "哥伦比亚", "墨西哥": "墨西哥",
        "智利": "智利", "南非": "南非", "新西兰": "新西兰", "中": "中国"
    ]
    private static let eras: Set<String> = [
        "先秦", "春秋", "战国", "秦", "汉", "西汉", "东汉", "三国", "魏", "曹魏", "蜀", "蜀汉", "吴", "孙吴",
        "晋", "西晋", "东晋", "魏晋", "南北朝", "南朝", "北朝", "隋", "唐", "隋唐",
        "五代", "五代十国", "宋", "北宋", "南宋", "辽", "金", "元", "明", "清", "明清",
        "民国", "近代", "现代", "当代"
    ]
    private static let separators = "·•・‧/／,，、:：;；—–-"
    private static let brackets = "【】[]［］（）()〔〕〖〗"

    /// Use the same canonical country names for imports and manual edits.
    static func normalizeCountry(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = trimmed.trimmingCharacters(in: CharacterSet(charactersIn: brackets).union(.whitespacesAndNewlines))
        let simplified = token.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? token
        return countries[simplified] ?? countries.values.first(where: { $0 == simplified }) ?? trimmed
    }

    private static func metadata(_ text: String) -> (country: String, era: String)? {
        let simplified = text.applyingTransform(StringTransform("Traditional-Simplified"), reverse: false) ?? text
        let delimiters = CharacterSet(charactersIn: separators + brackets).union(.whitespacesAndNewlines)
        let tokens = simplified.components(separatedBy: delimiters).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }
        var country = ""
        var era = ""
        for token in tokens {
            let dynasty = token.hasSuffix("朝") || token.hasSuffix("代") ? String(token.dropLast()) : token
            if eras.contains(token) || eras.contains(dynasty) {
                let value = eras.contains(token) ? token : dynasty
                let isChineseDynasty = !["近代", "现代", "当代"].contains(value)
                guard (!isChineseDynasty || country.isEmpty || country == "中国"), (era.isEmpty || era == value) else { return nil }
                if isChineseDynasty { country = "中国" }
                era = value
            } else if let value = countries[token] ?? countries.values.first(where: { $0 == token }) {
                guard country.isEmpty || country == value else { return nil }
                country = value
            } else {
                return nil
            }
        }
        return (country, era)
    }

    static func parse(_ raw: String) -> AuthorIdentity {
        var result = AuthorIdentity(name: raw.trimmingCharacters(in: .whitespacesAndNewlines))
        let pattern = #"^(?:【(.+?)】|\[(.+?)\]|［(.+?)］|（(.+?)）|\((.+?)\)|〔(.+?)〕|〖(.+?)〗|([^·•・‧/／,，、:：;；—–\-\s]+)[·•・‧/／,，、:：;；—–\-\s]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let delimiters = CharacterSet(charactersIn: separators).union(.whitespacesAndNewlines)
        while let match = regex.firstMatch(in: result.name, range: NSRange(result.name.startIndex..., in: result.name)) {
            let token = (1..<match.numberOfRanges).compactMap { Range(match.range(at: $0), in: result.name).map { String(result.name[$0]) } }.first ?? ""
            guard let values = metadata(token), let range = Range(match.range, in: result.name) else { break }
            let name = String(result.name[range.upperBound...]).trimmingCharacters(in: delimiters)
            guard !name.isEmpty,
                  result.country.isEmpty || values.country.isEmpty || result.country == values.country,
                  result.era.isEmpty || values.era.isEmpty || result.era == values.era else { break }
            result.name = name
            if !values.country.isEmpty { result.country = values.country }
            if !values.era.isEmpty { result.era = values.era }
        }
        return result
    }
}


extension Book {
    static func empty(isbn: String = "") -> Book {
        Book(id: nil, isbn: isbn, title: "", detailURL: "", coverImageURL: "", author: "", translator: "", publisher: "", price: "", pageCount: "", publishDate: "", publicationDate: "", summary: "", authorBio: "", tags: [])
    }
}

enum BookContributionRole: String, CaseIterable, Identifiable {
    case author, translator
    var id: String { rawValue }
    var title: String { self == .author ? "作品" : "译著" }
    var personTitle: String { self == .author ? "作者" : "译者" }
}

struct AuthorLibraryEntry: Identifiable {
    var author: Author
    var works: [Book]
    var translations: [Book]
    var books: [Book] {
        var seen: Set<String> = []
        return (works + translations).filter { seen.insert($0.id.map(String.init) ?? $0.isbn).inserted }
    }
    var id: String { author.id.map(String.init) ?? author.name }
}

enum BookISBN {
    /// Accept ISBN-10/13, printed separators, and ISBN-13 embedded in scanned URLs.
    static func normalize(_ raw: String) -> String? {
        let compact = raw.uppercased().replacingOccurrences(of: "ISBN", with: "")
            .filter { !$0.isWhitespace && $0 != "-" && $0 != ":" && $0 != "：" }
        if isValid(compact) { return compact }
        guard let regex = try? NSRegularExpression(pattern: #"(?<![0-9])97[89][0-9]{10}(?![0-9])"#) else { return nil }
        for match in regex.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)) {
            if let range = Range(match.range, in: raw) {
                let value = String(raw[range])
                if isValid(value) { return value }
            }
        }
        return nil
    }

    private static func isValid(_ value: String) -> Bool {
        let chars = Array(value)
        if chars.count == 13, value.hasPrefix("978") || value.hasPrefix("979") {
            guard chars.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
            return chars.enumerated().reduce(0) { $0 + $1.element.wholeNumberValue! * ($1.offset.isMultiple(of: 2) ? 1 : 3) }.isMultiple(of: 10)
        }
        if chars.count == 10 {
            var sum = 0
            for (index, char) in chars.enumerated() {
                if index == 9 && char == "X" { sum += 10 }
                else if char.isASCII, let digit = char.wholeNumberValue { sum += digit * (10 - index) }
                else { return false }
            }
            return sum.isMultiple(of: 11)
        }
        return false
    }
}


protocol BookSearching {
    func searchBook(byISBN isbn: String) async throws -> Book?
    func searchBooksFuzzy(query: String, limit: Int) async throws -> [BookSearchCandidate]
    func fetchBookDetail(for candidate: BookSearchCandidate) async throws -> Book
}
