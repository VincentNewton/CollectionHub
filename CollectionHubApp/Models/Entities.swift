import Foundation

enum MediaType: String, CaseIterable, Codable {
    case book
    case magazine
    case music
}

enum ReadingStatus: String, CaseIterable, Identifiable {
    case unread = "未读", reading = "在读", read = "已读"
    var id: String { rawValue }
}

enum AuthorCountry: String, CaseIterable, Identifiable {
    case china = "中国"
    case taiwan = "中国台湾"
    case hongKong = "中国香港"
    case macao = "中国澳门"
    case unitedKingdom = "英国"
    case unitedStates = "美国"
    case france = "法国"
    case germany = "德国"
    case japan = "日本"
    case northKorea = "朝鲜"
    case russia = "俄罗斯"
    case sovietUnion = "苏联"
    case italy = "意大利"
    case spain = "西班牙"
    case portugal = "葡萄牙"
    case canada = "加拿大"
    case australia = "澳大利亚"
    case austria = "奥地利"
    case sweden = "瑞典"
    case switzerland = "瑞士"
    case norway = "挪威"
    case denmark = "丹麦"
    case finland = "芬兰"
    case netherlands = "荷兰"
    case belgium = "比利时"
    case poland = "波兰"
    case czechRepublic = "捷克"
    case slovakia = "斯洛伐克"
    case ireland = "爱尔兰"
    case luxembourg = "卢森堡"
    case romania = "罗马尼亚"
    case bulgaria = "保加利亚"
    case ukraine = "乌克兰"
    case belarus = "白俄罗斯"
    case lithuania = "立陶宛"
    case latvia = "拉脱维亚"
    case estonia = "爱沙尼亚"
    case croatia = "克罗地亚"
    case serbia = "塞尔维亚"
    case slovenia = "斯洛文尼亚"
    case bosnia = "波斯尼亚和黑塞哥维那"
    case montenegro = "黑山"
    case northMacedonia = "北马其顿"
    case albania = "阿尔巴尼亚"
    case india = "印度"
    case southKorea = "韩国"
    case israel = "以色列"
    case greece = "希腊"
    case iceland = "冰岛"
    case hungary = "匈牙利"
    case brazil = "巴西"
    case argentina = "阿根廷"
    case colombia = "哥伦比亚"
    case mexico = "墨西哥"
    case chile = "智利"
    case southAfrica = "南非"
    case newZealand = "新西兰"
    case egypt = "埃及"
    case turkey = "土耳其"
    case iran = "伊朗"
    case iraq = "伊拉克"
    case saudiArabia = "沙特阿拉伯"
    case unitedArabEmirates = "阿联酋"
    case qatar = "卡塔尔"
    case kuwait = "科威特"
    case jordan = "约旦"
    case lebanon = "黎巴嫩"
    case syria = "叙利亚"
    case yemen = "也门"
    case oman = "阿曼"
    case bahrain = "巴林"
    case palestine = "巴勒斯坦"
    case afghanistan = "阿富汗"
    case pakistan = "巴基斯坦"
    case bangladesh = "孟加拉国"
    case sriLanka = "斯里兰卡"
    case nepal = "尼泊尔"
    case bhutan = "不丹"
    case mongolia = "蒙古"
    case kazakhstan = "哈萨克斯坦"
    case uzbekistan = "乌兹别克斯坦"
    case turkmenistan = "土库曼斯坦"
    case kyrgyzstan = "吉尔吉斯斯坦"
    case tajikistan = "塔吉克斯坦"
    case georgia = "格鲁吉亚"
    case armenia = "亚美尼亚"
    case azerbaijan = "阿塞拜疆"
    case indonesia = "印度尼西亚"
    case malaysia = "马来西亚"
    case singapore = "新加坡"
    case thailand = "泰国"
    case vietnam = "越南"
    case philippines = "菲律宾"
    case myanmar = "缅甸"
    case cambodia = "柬埔寨"
    case laos = "老挝"
    case brunei = "文莱"
    case timorLeste = "东帝汶"
    case cuba = "古巴"
    case jamaica = "牙买加"
    case costaRica = "哥斯达黎加"
    case panama = "巴拿马"
    case guatemala = "危地马拉"
    case dominicanRepublic = "多米尼加"
    case peru = "秘鲁"
    case venezuela = "委内瑞拉"
    case ecuador = "厄瓜多尔"
    case bolivia = "玻利维亚"
    case uruguay = "乌拉圭"
    case paraguay = "巴拉圭"
    case nigeria = "尼日利亚"
    case ethiopia = "埃塞俄比亚"
    case kenya = "肯尼亚"
    case tanzania = "坦桑尼亚"
    case ghana = "加纳"
    case morocco = "摩洛哥"
    case algeria = "阿尔及利亚"
    case tunisia = "突尼斯"
    case libya = "利比亚"
    case sudan = "苏丹"
    case congo = "刚果（金）"
    case senegal = "塞内加尔"
    case uganda = "乌干达"
    case zimbabwe = "津巴布韦"
    case other = "其他"

    var id: String { rawValue }
}

enum AuthorEra: String, CaseIterable, Identifiable {
    case preQin = "先秦"
    case springAutumn = "春秋"
    case warringStates = "战国"
    case qin = "秦"
    case han = "汉"
    case threeKingdoms = "三国"
    case jin = "晋"
    case southernNorthern = "南北朝"
    case sui = "隋"
    case tang = "唐"
    case fiveDynasties = "五代十国"
    case song = "宋"
    case northernSong = "北宋"
    case southernSong = "南宋"
    case liao = "辽"
    case jinDynasty = "金"
    case yuan = "元"
    case ming = "明"
    case qing = "清"
    case republic = "民国"
    case earlyModern = "近代"
    case modern = "现代"
    case contemporary = "当代"
    case classical = "古典时代"
    case medieval = "中古时代"
    case renaissance = "文艺复兴"
    case ancient = "古代"
    case modernContemporary = "近现代"
    case other = "其他"

    var id: String { rawValue }

    static func options(for country: String) -> [AuthorEra] {
        if [AuthorCountry.china.rawValue, AuthorCountry.taiwan.rawValue, AuthorCountry.hongKong.rawValue, AuthorCountry.macao.rawValue].contains(country) {
            return [.preQin, .springAutumn, .warringStates, .qin, .han, .threeKingdoms, .jin, .southernNorthern, .sui, .tang, .fiveDynasties, .song, .northernSong, .southernSong, .liao, .jinDynasty, .yuan, .ming, .qing, .republic, .earlyModern, .modern, .contemporary]
        }
        if [AuthorCountry.japan.rawValue, AuthorCountry.southKorea.rawValue, AuthorCountry.northKorea.rawValue].contains(country) {
            return [.ancient, .modernContemporary]
        }
        let historicalRegions: Set<String> = [
            "英国", "法国", "德国", "意大利", "西班牙", "葡萄牙", "奥地利", "瑞典", "瑞士", "挪威", "丹麦", "芬兰", "荷兰", "比利时", "波兰", "捷克", "斯洛伐克", "爱尔兰", "卢森堡", "罗马尼亚", "保加利亚", "乌克兰", "白俄罗斯", "立陶宛", "拉脱维亚", "爱沙尼亚", "克罗地亚", "塞尔维亚", "斯洛文尼亚", "波斯尼亚和黑塞哥维那", "黑山", "北马其顿", "阿尔巴尼亚", "希腊", "冰岛", "匈牙利", "俄罗斯", "苏联", "埃及", "土耳其", "伊朗", "伊拉克", "以色列", "巴勒斯坦", "叙利亚", "黎巴嫩", "约旦", "沙特阿拉伯", "也门", "阿曼", "格鲁吉亚", "亚美尼亚", "阿塞拜疆"
        ]
        return historicalRegions.contains(country) ? [.classical, .medieval, .renaissance, .earlyModern, .modern, .contemporary] : []
    }
}

struct BookCategoryDimension: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var parentID: String?
    var level: Int
}

struct BookCategoryAssignment: Codable, Hashable, Identifiable, Sendable {
    var majorID: String
    var secondaryID: String
    var tertiaryID: String
    var isPrimary: Bool = false

    var id: String { [majorID, secondaryID, tertiaryID].joined(separator: "\u{1F}") }

    init(majorID: String, secondaryID: String = "", tertiaryID: String = "", isPrimary: Bool = false) {
        self.majorID = majorID
        self.secondaryID = secondaryID
        self.tertiaryID = tertiaryID
        self.isPrimary = isPrimary
    }

    func displayName(using dimensions: [String: BookCategoryDimension]) -> String {
        [majorID, secondaryID, tertiaryID]
            .compactMap { id in id.isEmpty ? nil : dimensions[id]?.name ?? id }
            .joined(separator: " > ")
    }

    static func normalized(_ values: [BookCategoryAssignment]) -> [BookCategoryAssignment] {
        var seen = Set<String>()
        var result = values.compactMap { value -> BookCategoryAssignment? in
            let item = BookCategoryAssignment(
                majorID: value.majorID.trimmingCharacters(in: .whitespacesAndNewlines),
                secondaryID: value.secondaryID.trimmingCharacters(in: .whitespacesAndNewlines),
                tertiaryID: value.tertiaryID.trimmingCharacters(in: .whitespacesAndNewlines),
                isPrimary: value.isPrimary
            )
            guard !item.majorID.isEmpty, seen.insert(item.id).inserted else { return nil }
            return item
        }
        guard !result.isEmpty else { return [] }
        let primaryIndex = result.firstIndex(where: { $0.isPrimary }) ?? 0
        for index in result.indices { result[index].isPrimary = index == primaryIndex }
        return result
    }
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
    var tags: [String]
    var categories: [BookCategoryAssignment] = []

    var primaryCategory: BookCategoryAssignment? { categories.first(where: \.isPrimary) ?? categories.first }

    var authorID: Int64? = nil
    var translatorID: Int64? = nil
    var readingStatus: ReadingStatus = .unread

    var identifier: String { isbn }

    init(id: Int64? = nil, isbn: String, title: String, detailURL: String, coverImageURL: String,
         author: String, translator: String, publisher: String, price: String, pageCount: String,
         publishDate: String, publicationDate: String, summary: String, tags: [String] = [],
         categories: [BookCategoryAssignment] = [], authorID: Int64? = nil,
         translatorID: Int64? = nil, readingStatus: ReadingStatus = .unread) {
        self.id = id; self.isbn = isbn; self.title = title; self.detailURL = detailURL
        self.coverImageURL = coverImageURL; self.author = author; self.translator = translator
        self.publisher = publisher; self.price = price; self.pageCount = pageCount
        self.publishDate = publishDate; self.publicationDate = publicationDate; self.summary = summary
        self.tags = tags; self.authorID = authorID; self.translatorID = translatorID; self.readingStatus = readingStatus
        self.categories = BookCategoryAssignment.normalized(categories)
    }
}

enum BookSearchSource: String, Codable {
    case douban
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

    /// Canonical identity key. Chinese display name is unique in local storage.
    var canonicalName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var searchableNames: String {
        [name, originalName].filter { !$0.isEmpty }.joined(separator: " ")
    }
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
        Book(id: nil, isbn: isbn, title: "", detailURL: "", coverImageURL: "", author: "", translator: "", publisher: "", price: "", pageCount: "", publishDate: "", publicationDate: "", summary: "")
    }
}

enum BookContributionRole: String, CaseIterable, Identifiable {
    case author, translator
    var id: String { rawValue }
    var title: String { self == .author ? "作品" : "译著" }
    var personTitle: String { self == .author ? "作者" : "译者" }
}

enum AlphabeticalSortKey {
    private static let lock = NSLock()
    private static var cache: [String: String] = [:]

    static func key(for value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        lock.lock()
        if let cached = cache[trimmed] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let result: String
        if trimmed.utf8.allSatisfy({ $0 < 128 }) {
            result = trimmed.lowercased()
        } else {
            let latin = trimmed.applyingTransform(.toLatin, reverse: false) ?? trimmed
            result = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        }

        lock.lock()
        if cache.count > 10_000 { cache.removeAll(keepingCapacity: true) }
        cache[trimmed] = result
        lock.unlock()
        return result
    }
}

struct AuthorLibraryEntry: Identifiable {
    var author: Author
    var works: [Book]
    var translations: [Book]
    let books: [Book]
    let sortKey: String
    let initial: String

    init(author: Author, works: [Book], translations: [Book]) {
        self.author = author
        self.works = works
        self.translations = translations
        if translations.isEmpty {
            self.books = works.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        } else if works.isEmpty {
            self.books = translations.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        } else {
            var seen: Set<String> = []
            self.books = (works + translations)
                .filter { seen.insert($0.id.map(String.init) ?? $0.isbn).inserted }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        let source = author.originalName.isEmpty ? author.name : author.originalName
        let key = AlphabeticalSortKey.key(for: source)
        self.sortKey = key
        self.initial = key.first.map { String($0).uppercased() } ?? ""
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
    func searchBooksPage(query: String, cursor: BookSearchCursor?) async throws -> BookSearchPage
    func fetchBookDetail(for candidate: BookSearchCandidate) async throws -> Book
}

// Search stored textual content, including summaries and personal organization metadata.
extension Book {
    var searchableText: String {
        [title, isbn, author, translator, publisher, price, pageCount, publishDate,
         publicationDate, summary,
         readingStatus.rawValue].joined(separator: " ")
    }
}
extension Magazine {
    var searchableText: String { [name, serialNumber, edition, summary].joined(separator: " ") }
}
extension MusicRecord {
    var searchableText: String { [title, creator, works.joined(separator: " "), medium, uniqueCode, ispfRoute].joined(separator: " ") }
}

struct BookSearchCursor: Equatable {
    let start: Int
    let usesFallback: Bool
}

struct BookSearchPage {
    var candidates: [BookSearchCandidate]
    var nextCursor: BookSearchCursor?
}

/// Slash/semicolon-separated imports become ordered names; middle dots and spaces
/// remain part of a person's name.
enum ContributorNames {
    static func parse(_ text: String) -> [String] {
        var seen: Set<String> = []
        return text.components(separatedBy: CharacterSet(charactersIn: "/／、;；\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

extension Book {
    var authorNames: [String] {
        get { ContributorNames.parse(author) }
        set { author = newValue.joined(separator: " / ") }
    }
    var translatorNames: [String] {
        get { ContributorNames.parse(translator) }
        set { translator = newValue.joined(separator: " / ") }
    }
}
