import Foundation
import OSLog

struct RemoteSearchService: BookSearching {
    private let logger = Logger(subsystem: "CollectionHub", category: "DoubanCrawler")
    private let doubanDesktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        return URLSession(configuration: config)
    }()

    init() {
        DoubanAuthManager.restoreDoubanCookies()
    }

    func searchBook(byISBN rawISBN: String) async throws -> Book? {
        let isbn = normalizeISBN(rawISBN)
        guard !isbn.isEmpty else { return nil }

        if let douban = try? await searchBookByDoubanISBN(isbn) {
            return douban
        }
        if let openLibrary = try? await searchBookByOpenLibraryISBN(isbn) {
            return openLibrary
        }
        return nil
    }

    // 模糊导入：豆瓣优先，OpenLibrary 作为补充
    func searchBooksFuzzy(query: String, limit: Int = 20) async throws -> [BookSearchCandidate] {
        let keyword = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !keyword.isEmpty else { return [] }

        var merged: [BookSearchCandidate] = []
        let douban = (try? await searchBooksByDouban(keyword: keyword, limit: limit)) ?? []
        let openLibrary = (try? await searchBooksByOpenLibrary(keyword: keyword, limit: limit)) ?? []

        merged.append(contentsOf: douban.map { BookSearchCandidate(book: $0, source: .douban) })
        merged.append(contentsOf: openLibrary.map { BookSearchCandidate(book: $0, source: .openLiberary) })
        return deduplicateCandidates(merged, maxCount: limit)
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
        case .openLiberary:
            return candidate.book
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

    private func searchBookByOpenLibraryISBN(_ isbn: String) async throws -> Book? {
        guard let url = URL(string: "https://openlibrary.org/isbn/\(isbn).json") else { return nil }
        let (data, _) = try await session.data(from: url)
        let dto = try JSONDecoder().decode(OpenLibraryBookDTO.self, from: data)
        return Book(
            id: nil,
            isbn: isbn,
            title: dto.title,
            detailURL: "",
            coverImageURL: dto.coverImageURL,
            author: dto.authors?.compactMap { $0.name }.joined(separator: ", ") ?? "",
            translator: "",
            publisher: dto.publishers?.joined(separator: ", ") ?? "",
            price: "",
            pageCount: "",
            publishDate: dto.publishDate ?? "",
            publicationDate: dto.publishDate ?? "",
            summary: dto.descriptionText,
            authorBio: "",
            tags: dto.subjects ?? []
        )
    }

    private func searchBookByDoubanISBN(_ isbn: String) async throws -> Book? {
        let candidates = try await crawlDoubanSearchSummaries(keyword: isbn, limit: 8)
        for candidate in candidates {
            let fallback = fallbackBook(from: candidate)
            guard !candidate.url.isEmpty else { continue }
            do {
                if let detail = try await fetchDoubanBookDetail(urlString: candidate.url, fallbackTitle: candidate.title) {
                    let merged = mergeDoubanBook(detail: detail, fallback: fallback)
                    if normalizeISBN(merged.isbn) == isbn {
                        return merged
                    }
                }
            } catch {
                logger.error("Douban ISBN detail fetch failed. subject=\(candidate.url, privacy: .public), error=\(error.localizedDescription, privacy: .public)")
            }
        }
        if let first = candidates.first {
            let fallback = fallbackBook(from: first)
            if let detail = try? await fetchDoubanBookDetail(urlString: first.url, fallbackTitle: first.title) {
                return mergeDoubanBook(detail: detail, fallback: fallback)
            }
            return fallback
        }
        return nil
    }

    private func searchBooksByDouban(keyword: String, limit: Int) async throws -> [Book] {
        let subjects = try await crawlDoubanSearchSummaries(keyword: keyword, limit: limit)
        return subjects.map(fallbackBook(from:))
    }

    private func searchBooksByOpenLibrary(keyword: String, limit: Int) async throws -> [Book] {
        let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        guard let url = URL(string: "https://openlibrary.org/search.json?q=\(q)&limit=\(limit)") else { return [] }
        let (data, _) = try await session.data(from: url)
        let dto = try JSONDecoder().decode(OpenLibrarySearchResponse.self, from: data)
        return dto.docs.map {
            Book(
                id: nil,
                isbn: $0.isbn?.first ?? "",
                title: $0.title ?? "",
                detailURL: "",
                coverImageURL: $0.coverImageURL,
                author: $0.authorName?.joined(separator: ", ") ?? "",
                translator: "",
                publisher: $0.publisher?.first ?? "",
                price: "",
                pageCount: "",
                publishDate: $0.firstPublishYear.map(String.init) ?? "",
                publicationDate: "",
                summary: "",
                authorBio: "",
                tags: $0.subject?.prefix(8).map { $0 } ?? []
            )
        }.filter { !$0.title.isEmpty }
    }

    // subject_search 列表抓取（不请求 subject 详情）
    private func crawlDoubanSearchSummaries(keyword: String, limit: Int) async throws -> [DoubanSearchSubject] {
        let q = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        guard let primaryURL = URL(string: "https://search.douban.com/book/subject_search?search_text=\(q)&cat=1001") else {
            return []
        }

        let doubanCookies = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.domain.contains("douban.com") }
        let cookieNames = doubanCookies.map { $0.name }.sorted().joined(separator: ",")
        logger.info("Douban cookie count=\(doubanCookies.count), names=\(cookieNames, privacy: .public)")

        var subjects = try await fetchDoubanSubjects(url: primaryURL, cookies: doubanCookies, limit: limit)
        if subjects.isEmpty, let backupURL = URL(string: "https://www.douban.com/search?cat=1001&q=\(q)") {
            logger.error("Primary douban search empty. Fallback URL=\(backupURL.absoluteString, privacy: .public)")
            subjects = try await fetchDoubanSubjects(url: backupURL, cookies: doubanCookies, limit: limit)
        }

        if subjects.isEmpty {
            logger.error("Douban crawl empty result. keyword=\(keyword, privacy: .public), primary=\(primaryURL.absoluteString, privacy: .public)")
            return []
        }

        return Array(subjects.prefix(limit))
    }

    private func fetchDoubanSubjects(url: URL, cookies: [HTTPCookie], limit: Int) async throws -> [DoubanSearchSubject] {
        var request = URLRequest(url: url)
        request.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
        request.httpShouldHandleCookies = true
        if let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, _) = try await session.data(for: request)
        let html = String(data: data, encoding: .utf8) ?? ""
        let subjects = parseDoubanSearchSubjects(html, limit: limit)
        if subjects.isEmpty {
            logger.error("Douban subject parse empty. url=\(url.absoluteString, privacy: .public)")
            logger.error("Douban subject parse html snippet=\(String(html.prefix(600)), privacy: .public)")
        }
        return subjects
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
            authorBio: "",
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
            authorBio: pick(detail.authorBio, fallback.authorBio),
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
        let cookies = (HTTPCookieStorage.shared.cookies ?? []).filter { $0.domain.contains("douban.com") }

        var request = URLRequest(url: url)
        request.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
        request.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
        request.httpShouldHandleCookies = true
        if let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        }

        let (data, _) = try await session.data(for: request)
        var html = String(data: data, encoding: .utf8) ?? ""
        if html.contains("m.douban.com/book/subject/") && !html.contains("id=\"info\"") {
            logger.error("Douban detail returned mobile page, retry desktop. subject=\(urlString, privacy: .public)")
            var desktopRetry = URLRequest(url: url)
            desktopRetry.setValue(doubanDesktopUA, forHTTPHeaderField: "User-Agent")
            desktopRetry.setValue("https://www.douban.com/", forHTTPHeaderField: "Referer")
            desktopRetry.httpShouldHandleCookies = true
            if let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"], !cookieHeader.isEmpty {
                desktopRetry.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            }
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
            authorBio: "",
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

    private func deduplicateBooks(_ books: [Book], maxCount: Int) -> [Book] {
        var seen: Set<String> = []
        var result: [Book] = []
        for book in books {
            let key = uniqueBookKey(book)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(book)
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    private func deduplicateCandidates(_ candidates: [BookSearchCandidate], maxCount: Int) -> [BookSearchCandidate] {
        var seen: Set<String> = []
        var result: [BookSearchCandidate] = []
        for candidate in candidates {
            let key = uniqueBookKey(candidate.book)
            guard !key.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            result.append(candidate)
            if result.count >= maxCount {
                break
            }
        }
        return result
    }

    private func uniqueBookKey(_ book: Book) -> String {
        let isbn = normalizeISBN(book.isbn)
        if !isbn.isEmpty {
            return "isbn:\(isbn)"
        }
        let text = "\(book.title)|\(book.author)|\(book.publisher)"
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return text.isEmpty ? "" : "meta:\(text)"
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

private struct OpenLibraryBookDTO: Decodable {
    struct AuthorRef: Decodable {
        let key: String?
        let name: String?
    }

    enum Description: Decodable {
        case text(String)
        case object(Value)

        struct Value: Decodable {
            let value: String?
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let text = try? container.decode(String.self) {
                self = .text(text)
                return
            }
            self = .object(try container.decode(Value.self))
        }
    }

    let title: String
    let authors: [AuthorRef]?
    let publishers: [String]?
    let publishDate: String?
    let subjects: [String]?
    let description: Description?
    let covers: [Int]?

    var descriptionText: String {
        switch description {
        case .text(let value): return value
        case .object(let value): return value.value ?? ""
        case .none: return ""
        }
    }

    var coverImageURL: String {
        guard let id = covers?.first else { return "" }
        return "https://covers.openlibrary.org/b/id/\(id)-L.jpg"
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case authors
        case publishers
        case publishDate = "publish_date"
        case subjects
        case description
        case covers
    }
}

private struct OpenLibrarySearchResponse: Decodable {
    struct Doc: Decodable {
        let title: String?
        let authorName: [String]?
        let publisher: [String]?
        let firstPublishYear: Int?
        let subject: [String]?
        let isbn: [String]?
        let coverI: Int?

        var coverImageURL: String {
            guard let coverI else { return "" }
            return "https://covers.openlibrary.org/b/id/\(coverI)-L.jpg"
        }

        private enum CodingKeys: String, CodingKey {
            case title
            case authorName = "author_name"
            case publisher
            case firstPublishYear = "first_publish_year"
            case subject
            case isbn
            case coverI = "cover_i"
        }
    }

    let docs: [Doc]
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
