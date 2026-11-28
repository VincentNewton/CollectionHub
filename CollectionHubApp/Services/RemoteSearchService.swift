import Foundation
import OSLog

struct RemoteSearchService: BookSearching {
    private let logger = Logger(subsystem: "CollectionHub", category: "DoubanCrawler")
    private let doubanDesktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private let session: URLSession

    init(session: URLSession? = nil) {
        if let session { self.session = session }
        else {
            let config = URLSessionConfiguration.default
            config.timeoutIntervalForRequest = 15
            config.httpShouldSetCookies = false
            self.session = URLSession(configuration: config)
        }
    }

    func searchBook(byISBN rawISBN: String) async throws -> Book? {
        let isbn = normalizeISBN(rawISBN)
        guard !isbn.isEmpty else { return nil }
        return try await searchBookByDoubanISBN(isbn)
    }

    func searchBooksPage(query: String, cursor: BookSearchCursor?) async throws -> BookSearchPage {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return BookSearchPage(candidates: [], nextCursor: nil) }
        let start = max(0, cursor?.start ?? 0)
        var fallback = cursor?.usesFallback ?? false
        var page = try await fetchDoubanPage(keyword: keyword, start: start, fallback: fallback)
        if cursor == nil && page.subjects.isEmpty {
            fallback = true
            page = try await fetchDoubanPage(keyword: keyword, start: 0, fallback: true)
        }
        let candidates = page.subjects.map { BookSearchCandidate(book: fallbackBook(from: $0), source: .douban) }
        return BookSearchPage(candidates: candidates, nextCursor: page.nextStart.map { BookSearchCursor(start: $0, usesFallback: fallback) })
    }

    func fetchBookDetail(for candidate: BookSearchCandidate) async throws -> Book {
        switch candidate.source {
        case .douban:
            let fallback = candidate.book
            guard !fallback.detailURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fallback
            }
            let detail = try await fetchDoubanBookDetail(
                urlString: fallback.detailURL,
                fallbackTitle: fallback.title
            )
            guard let detail else { return fallback }
            return mergeDoubanBook(detail: detail, fallback: fallback)
        }
    }

    func searchMagazine(byCode code: String) async throws -> Magazine? {
        let q = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code
        guard let url = URL(string: "https://api.crossref.org/journals?query=\(q)") else { return nil }
        let (data, _) = try await session.data(from: url)
        let dto = try JSONDecoder().decode(CrossrefJournalResponse.self, from: data)
        guard let first = dto.message.items.first else { return nil }
        return Magazine(
            id: nil,
            name: first.title ?? "",
            serialNumber: first.issn?.first ?? code,
            edition: first.publisher ?? "",
            summary: first.subjects?.joined(separator: " / ") ?? ""
        )
    }

    func searchMusic(byCode code: String) async throws -> MusicRecord? {
        let q = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code
        guard let url = URL(string: "https://musicbrainz.org/ws/2/release/?query=barcode:\(q)&fmt=json") else { return nil }
        var request = URLRequest(url: url)
        request.setValue("CollectionHub/1.0 (contact: example@example.com)", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await session.data(for: request)
        let dto = try JSONDecoder().decode(MusicBrainzReleaseResponse.self, from: data)
        guard let first = dto.releases.first else { return nil }
        return MusicRecord(
            id: nil,
            title: first.title,
            coverImageURL: "https://coverartarchive.org/release/\(first.id)/front-500",
            creator: first.artistCredit.map { $0.name }.joined(separator: ", "),
            works: first.media.flatMap { $0.tracks.map { "\($0.number). \($0.title)" } },
            medium: first.media.first?.format ?? "",
            uniqueCode: code,
            ispfRoute: "ispf://work/\(first.id)"
        )
    }

    private func searchBookByDoubanISBN(_ isbn: String) async throws -> Book? {
        let candidates = try await searchBooksPage(query: isbn, cursor: nil).candidates
        for candidate in candidates {
            try Task.checkCancellation()
            let fallback = candidate.book
            guard !fallback.detailURL.isEmpty else { continue }
            do {
                if let detail = try await fetchDoubanBookDetail(urlString: fallback.detailURL, fallbackTitle: fallback.title) {
                    let merged = mergeDoubanBook(detail: detail, fallback: fallback)
                    if normalizeISBN(merged.isbn) == isbn { return merged }
                }
            } catch is CancellationError { throw CancellationError() }
            catch {
                logger.error("Douban ISBN detail fetch failed. subject=\(fallback.detailURL, privacy: .public), error=\(error.localizedDescription, privacy: .public)")
            }
        }
        if let first = candidates.first {
            let fallback = first.book
            if let detail = try? await fetchDoubanBookDetail(urlString: fallback.detailURL, fallbackTitle: fallback.title) {
                return mergeDoubanBook(detail: detail, fallback: fallback)
            }
            return fallback
        }
        return nil
    }

    private func fetchDoubanPage(keyword: String, start: Int, fallback: Bool) async throws -> (subjects: [DoubanSearchSubject], nextStart: Int?) {
        var components = URLComponents(string: fallback ? "https://www.douban.com/search" : "https://search.douban.com/book/subject_search")!
        components.queryItems = [URLQueryItem(name: fallback ? "q" : "search_text", value: keyword), URLQueryItem(name: "cat", value: "1001"), URLQueryItem(name: "start", value: String(start))]
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
        request.httpShouldHandleCookies = false
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw DoubanSearchError.requestFailed
        }
        let html = String(data: data, encoding: .utf8) ?? ""
        if http.url?.host == "sec.douban.com" || html.contains("异常请求") || html.contains("检测到有异常请求") || html.contains("captcha_image") {
            throw DoubanSearchError.verificationRequired
        }
        let subjects = parseDoubanSearchSubjects(html, limit: Int.max)
        guard !subjects.isEmpty else { return ([], nil) }
        // Follow the server's next offset when available. Some rendered search
        // pages omit pagination anchors; in that case probe the next full page.
        let nextBlock = firstMatch(in: html, pattern: #"(?is)<(?:span|div)[^>]*class=['"][^'"]*\bnext\b[^'"]*['"][^>]*>(.*?)</(?:span|div)>"#)
        let nextHref = firstMatch(in: nextBlock, pattern: #"(?is)href=['"]([^'"]+)['"]"#)
        let nextURL = URL(string: decodeHTML(nextHref), relativeTo: url)?.absoluteURL
        let explicitStart = nextURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: true)?.queryItems?.first { $0.name == "start" }?.value }.flatMap(Int.init)
        if let explicitStart, explicitStart > start { return (subjects, explicitStart) }
        let pageSize = fallback ? 20 : 15
        return (subjects, subjects.count >= pageSize ? start + pageSize : nil)
    }

    private func parseDoubanSearchSubjects(_ html: String, limit: Int) -> [DoubanSearchSubject] {
        let subjectsFromData = parseDoubanSearchSubjectsFromDataScript(html, limit: limit)
        if !subjectsFromData.isEmpty {
            return subjectsFromData
        }

        // 兜底：旧版页面结构中从 h3 解析
        let itemPattern = "<h3[^>]*>[\\s\\S]*?<a[^>]*href=\"([^\"]+)\"[^>]*>([\\s\\S]*?)</a>[\\s\\S]*?</h3>"
        let pairs = capturePairs(in: html, pattern: itemPattern)
        var unique: Set<String> = []
        var result: [DoubanSearchSubject] = []
        for pair in pairs {
            let href = decodeHTML(pair.0)
            let url = normalizeDoubanSubjectURL(fromHref: href)
            let title = decodeHTML(pair.1).replacingOccurrences(of: "[书籍]", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty, url.contains("book.douban.com/subject/"), !unique.contains(url) else { continue }
            unique.insert(url)
            result.append(DoubanSearchSubject(url: url, title: title, coverImageURL: "", abstract: ""))
            if result.count >= limit {
                break
            }
        }
        return result
    }

    private func parseDoubanSearchSubjectsFromDataScript(_ html: String, limit: Int) -> [DoubanSearchSubject] {
        let dataJSON = extractDoubanDataJSON(from: html)
        guard !dataJSON.isEmpty, let data = dataJSON.data(using: .utf8) else { return [] }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["items"] as? [[String: Any]] else {
            return []
        }

        var unique: Set<String> = []
        var result: [DoubanSearchSubject] = []
        for item in items {
            guard (item["tpl_name"] as? String) == "search_subject" else { continue }
            let url = (item["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let title = (item["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let coverImageURL = (item["cover_url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let abstract = (item["abstract"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !url.isEmpty, !title.isEmpty, url.contains("book.douban.com/subject/"), !unique.contains(url) else { continue }
            unique.insert(url)
            result.append(DoubanSearchSubject(url: url, title: title, coverImageURL: coverImageURL, abstract: abstract))
            if result.count >= limit {
                break
            }
        }
        return result
    }

    private func extractDoubanDataJSON(from html: String) -> String {
        guard let markerRange = html.range(of: "window.__DATA__") else { return "" }
        guard let equalIndex = html[markerRange.upperBound...].firstIndex(of: "=") else { return "" }

        let tail = html[html.index(after: equalIndex)...]
        guard let objectStart = tail.firstIndex(of: "{") else { return "" }

        var depth = 0
        var inString = false
        var escaping = false
        var current = objectStart

        while current < html.endIndex {
            let ch = html[current]
            if inString {
                if escaping {
                    escaping = false
                } else if ch == "\\" {
                    escaping = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    depth += 1
                } else if ch == "}" {
                    depth -= 1
                    if depth == 0 {
                        return String(html[objectStart...current])
                    }
                }
            }
            current = html.index(after: current)
        }

        return ""
    }

    private func normalizeDoubanSubjectURL(fromHref href: String) -> String {
        if href.contains("book.douban.com/subject/") {
            return href
        }
        let absoluteHref: String
        if href.hasPrefix("/") {
            absoluteHref = "https://www.douban.com\(href)"
        } else {
            absoluteHref = href
        }
        guard let linkURL = URL(string: absoluteHref),
              let components = URLComponents(url: linkURL, resolvingAgainstBaseURL: false),
              let encoded = components.queryItems?.first(where: { $0.name == "url" })?.value else {
            return ""
        }
        let decoded = encoded.removingPercentEncoding ?? encoded
        return decoded.contains("book.douban.com/subject/") ? decoded : ""
    }

    private func fallbackBook(from subject: DoubanSearchSubject) -> Book {
        let parsed = parseDoubanAbstract(subject.abstract)
        return Book(
            id: nil,
            isbn: "",
            title: subject.title,
            detailURL: subject.url,
            coverImageURL: subject.coverImageURL,
            author: parsed.author,
            translator: "",
            publisher: parsed.publisher,
            price: parsed.price,
            pageCount: "",
            publishDate: parsed.publishDate,
            publicationDate: parsed.publicationDate,
            summary: subject.abstract,
            tags: []
        )
    }

    private func mergeDoubanBook(detail: Book, fallback: Book) -> Book {
        func pick(_ primary: String, _ secondary: String) -> String {
            primary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? secondary : primary
        }
        return Book(
            id: detail.id,
            isbn: pick(detail.isbn, fallback.isbn),
            title: pick(detail.title, fallback.title),
            detailURL: pick(detail.detailURL, fallback.detailURL),
            coverImageURL: pick(detail.coverImageURL, fallback.coverImageURL),
            author: pick(detail.author, fallback.author),
            translator: pick(detail.translator, fallback.translator),
            publisher: pick(detail.publisher, fallback.publisher),
            price: pick(detail.price, fallback.price),
            pageCount: pick(detail.pageCount, fallback.pageCount),
            publishDate: pick(detail.publishDate, fallback.publishDate),
            publicationDate: pick(detail.publicationDate, fallback.publicationDate),
            summary: pick(detail.summary, fallback.summary),
            tags: detail.tags.isEmpty ? fallback.tags : detail.tags
        )
    }

    private func parseDoubanAbstract(_ abstract: String) -> (author: String, publisher: String, publishDate: String, publicationDate: String, price: String) {
        let segments = abstract
            .split(separator: "/")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else { return ("", "", "", "", "") }
        if segments.count >= 4 {
            return (
                author: segments.dropLast(3).joined(separator: " / "),
                publisher: segments[segments.count - 3],
                publishDate: segments[segments.count - 2],
                publicationDate: segments[segments.count - 2],
                price: segments[segments.count - 1]
            )
        }
        if segments.count == 3 {
            return (author: segments[0], publisher: segments[1], publishDate: segments[2], publicationDate: segments[2], price: "")
        }
        if segments.count == 2 {
            return (author: segments[0], publisher: segments[1], publishDate: "", publicationDate: "", price: "")
        }
        return (author: segments[0], publisher: "", publishDate: "", publicationDate: "", price: "")
    }

    private func fetchDoubanBookDetail(urlString: String, fallbackTitle: String) async throws -> Book? {
        guard let url = URL(string: urlString) else { return nil }

        var request = URLRequest(url: url)
        request.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
        request.httpShouldHandleCookies = false

        let (data, _) = try await session.data(for: request)
        var html = String(data: data, encoding: .utf8) ?? ""
        if html.contains("m.douban.com/book/subject/") && !html.contains("id=\"info\"") {
            logger.error("Douban detail returned mobile page, retry desktop. subject=\(urlString, privacy: .public)")
            var desktopRetry = URLRequest(url: url)
            desktopRetry.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
            desktopRetry.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
            desktopRetry.httpShouldHandleCookies = false
            let (retryData, _) = try await session.data(for: desktopRetry)
            html = String(data: retryData, encoding: .utf8) ?? html
        }

        let title = decodeHTML(firstMatch(in: html, pattern: "<span[^>]*property=\"v:itemreviewed\"[^>]*>([\\s\\S]*?)</span>"))
        let summary = parseDoubanSummary(html)
        let coverImageURL = parseDoubanCoverURL(html)
        let author = parseDoubanInfoField(in: html, labels: ["作者"])
        let translator = parseDoubanInfoField(in: html, labels: ["译者"])
        let publisher = parseDoubanInfoField(in: html, labels: ["出版社"])
        let publishDate = parseDoubanInfoField(in: html, labels: ["出版年"])
        let publicationDate = parseDoubanInfoField(in: html, labels: ["出版日期", "出版时间"])
        let price = parseDoubanInfoField(in: html, labels: ["定价"])
        let pageCount = parseDoubanInfoField(in: html, labels: ["页数"])
        let isbn = normalizeISBN(parseDoubanInfoField(in: html, labels: ["ISBN", "isbn"]))

        return Book(
            id: nil,
            isbn: isbn,
            title: title.isEmpty ? fallbackTitle : title,
            detailURL: urlString,
            coverImageURL: coverImageURL,
            author: author,
            translator: translator,
            publisher: publisher,
            price: price,
            pageCount: pageCount,
            publishDate: publishDate,
            publicationDate: publicationDate.isEmpty ? publishDate : publicationDate,
            summary: summary,
            tags: []
        )
    }

    private func matches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }

    private func firstMatch(in text: String, pattern: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, options: [], range: NSRange(text.startIndex..<text.endIndex, in: text)),
              match.numberOfRanges > 1,
              let range = Range(match.range(at: 1), in: text) else {
            return ""
        }
        return String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func capturePairs(in text: String, pattern: String) -> [(String, String)] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, options: [], range: nsRange).compactMap { match in
            guard match.numberOfRanges >= 3,
                  let r1 = Range(match.range(at: 1), in: text),
                  let r2 = Range(match.range(at: 2), in: text) else { return nil }
            return (String(text[r1]), String(text[r2]))
        }
    }

    private func parseDoubanSummary(_ html: String) -> String {
        let longSummary = decodeHTML(firstMatch(in: html, pattern: "<span[^>]*class=\"all hidden\"[^>]*>([\\s\\S]*?)</span>"))
        if !longSummary.isEmpty {
            return longSummary
        }
        return decodeHTML(firstMatch(in: html, pattern: "<span[^>]*property=\"v:summary\"[^>]*>([\\s\\S]*?)</span>"))
    }

    private func parseDoubanInfoField(in html: String, labels: [String]) -> String {
        let infoBlock = extractDoubanInfoBlock(from: html)
        if !infoBlock.isEmpty {
            if labels.contains("作者") || labels.contains("译者") {
                for label in labels {
                    let escaped = NSRegularExpression.escapedPattern(for: label)
                    let block = firstMatch(in: infoBlock, pattern: "<span[^>]*>\\s*\(escaped)\\s*[:：]?\\s*</span>([\\s\\S]*?)(?:<br\\s*/?>|$)")
                    let names = matches(in: block, pattern: "<a\\b[^>]*>[\\s\\S]*?</a>").map(decodeHTML).filter { !$0.isEmpty }
                    if names.count > 1 { return names.joined(separator: " / ") }
                }
            }
            for label in labels {
                if let lineValue = parseDoubanInfoFieldByLine(in: infoBlock, label: label), !lineValue.isEmpty {
                    return lineValue
                }
                if let value = parseDoubanInfoFieldInInfoBlock(infoBlock, label: label), !value.isEmpty {
                    return value
                }
            }
        }

        for label in labels {
            let escapedLabel = NSRegularExpression.escapedPattern(for: label)
            let blockPattern = "<span[^>]*class\\s*=\\s*['\\\"]pl['\\\"][^>]*>\\s*\(escapedLabel)\\s*[:：]?\\s*</span>\\s*([\\s\\S]*?)(?:<br\\s*/?>|</div>)"
            let blockValue = decodeHTML(firstMatch(in: html, pattern: blockPattern))
            if !blockValue.isEmpty {
                return blockValue
            }

            let genericSpanPattern = "<span[^>]*>\\s*\(escapedLabel)\\s*[:：]?\\s*</span>\\s*([\\s\\S]*?)(?:<br\\s*/?>|</div>)"
            let genericSpanValue = decodeHTML(firstMatch(in: html, pattern: genericSpanPattern))
            if !genericSpanValue.isEmpty {
                return genericSpanValue
            }

            let linePattern = "\(escapedLabel)\\s*[:：]\\s*([^<\\n]+)"
            let lineValue = decodeHTML(firstMatch(in: html, pattern: linePattern))
            if !lineValue.isEmpty {
                return lineValue
            }
        }
        return ""
    }

    private func parseDoubanCoverURL(_ html: String) -> String {
        let patterns = [
            "<a[^>]*class\\s*=\\s*['\\\"]nbg['\\\"][^>]*href\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]",
            "<div[^>]*id\\s*=\\s*['\\\"]mainpic['\\\"][\\s\\S]*?<img[^>]*src\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]",
            "<img[^>]*rel\\s*=\\s*['\\\"]v:photo['\\\"][^>]*src\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]",
            "<meta[^>]*property\\s*=\\s*['\\\"]og:image['\\\"][^>]*content\\s*=\\s*['\\\"]([^'\\\"]+)['\\\"]"
        ]
        for pattern in patterns {
            let value = firstMatch(in: html, pattern: pattern)
            if !value.isEmpty {
                return decodeHTML(value)
            }
        }
        return ""
    }

    private func parseDoubanInfoFieldByLine(in infoBlock: String, label: String) -> String? {
        let block = infoBlock.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)
        let lines = block.split(separator: "\n").map { decodeHTML(String($0)) }
        for line in lines {
            let value = parseLabeledLineValue(line, label: label)
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }

    private func extractDoubanInfoBlock(from html: String) -> String {
        let singleLineHTML = html.replacingOccurrences(of: "\n", with: " ")
        let patterns = [
            "<div[^>]*id\\s*=\\s*['\\\"]info['\\\"][^>]*>([\\s\\S]*?)<div[^>]*id\\s*=\\s*['\\\"]interest_sectl['\\\"]",
            "<div[^>]*id\\s*=\\s*['\\\"]info['\\\"][^>]*>([\\s\\S]*?)</div>"
        ]
        for pattern in patterns {
            let value = firstMatch(in: singleLineHTML, pattern: pattern)
            if !value.isEmpty {
                return value
            }
        }
        return ""
    }

    private func parseDoubanInfoFieldInInfoBlock(_ infoBlock: String, label: String) -> String? {
        let escapedLabel = NSRegularExpression.escapedPattern(for: label)
        let block = infoBlock.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: .regularExpression)

        let spanPattern = "<span[^>]*class\\s*=\\s*['\\\"]pl['\\\"][^>]*>\\s*\(escapedLabel)\\s*[:：]?\\s*</span>\\s*([^\\n<]+)"
        let spanValue = decodeHTML(firstMatch(in: block, pattern: spanPattern))
        if !spanValue.isEmpty {
            return spanValue
        }

        let lines = block.split(separator: "\n").map { decodeHTML(String($0)) }
        for line in lines {
            let value = parseLabeledLineValue(line, label: label)
            if !value.isEmpty {
                return value
            }
        }

        let fallbackPattern = "\(escapedLabel)\\s*[:：]?\\s*([^\\n<]+)"
        let fallbackValue = decodeHTML(firstMatch(in: block, pattern: fallbackPattern))
        return fallbackValue.isEmpty ? nil : fallbackValue
    }

    private func parseLabeledLineValue(_ rawLine: String, label: String) -> String {
        let cleaned = rawLine
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            return ""
        }
        let patterns = [
            "^\(NSRegularExpression.escapedPattern(for: label))\\s*[:：]\\s*(.+)$",
            "^\(NSRegularExpression.escapedPattern(for: label))\\s+(.+)$"
        ]
        for pattern in patterns {
            let value = firstMatch(in: cleaned, pattern: pattern)
            if !value.isEmpty {
                return value.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return ""
    }

    private func decodeHTML(_ value: String) -> String {
        let content = value.replacingOccurrences(of: #"(?is)<(style|script)\b[^>]*>.*?</\1\s*>"#, with: " ", options: .regularExpression)
        let stripped = content.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return stripped
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func normalizeISBN(_ raw: String) -> String {
        raw.replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: " ", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct DoubanSearchSubject {
    let url: String
    let title: String
    let coverImageURL: String
    let abstract: String
}

private struct CrossrefJournalResponse: Decodable {
    struct Message: Decodable {
        let items: [Item]
    }

    struct Item: Decodable {
        let title: String?
        let publisher: String?
        let issn: [String]?
        let subjects: [String]?

        private enum CodingKeys: String, CodingKey {
            case title
            case publisher
            case issn = "ISSN"
            case subjects = "subjects"
        }
    }

    let message: Message
}

private struct MusicBrainzReleaseResponse: Decodable {
    struct Release: Decodable {
        struct ArtistCredit: Decodable {
            let name: String
        }

        struct Media: Decodable {
            struct Track: Decodable {
                let number: String
                let title: String
            }
            let format: String?
            let tracks: [Track]
        }

        let id: String
        let title: String
        let artistCredit: [ArtistCredit]
        let media: [Media]

        private enum CodingKeys: String, CodingKey {
            case id
            case title
            case artistCredit = "artist-credit"
            case media
        }
    }

    let releases: [Release]
}

private enum DoubanSearchError: LocalizedError {
    case requestFailed, verificationRequired
    var errorDescription: String? {
        switch self {
        case .requestFailed: return "豆瓣请求失败，请稍后重试。"
        case .verificationRequired: return "豆瓣触发了访问验证，请稍后重试。"
        }
    }
}
