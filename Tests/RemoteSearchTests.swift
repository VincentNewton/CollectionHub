import Foundation

final class SearchURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (Int, String))!
    static var requests: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            Self.requests.append(request)
            let (status, html) = try Self.handler(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(html.utf8))
            client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}

final class PagedSearchStub: BookSearching {
    var failNext = false
    var starts: [Int] = []
    func searchBook(byISBN isbn: String) async throws -> Book? { nil }
    func fetchBookDetail(for candidate: BookSearchCandidate) async throws -> Book { candidate.book }
    func searchBooksPage(query: String, cursor: BookSearchCursor?) async throws -> BookSearchPage {
        let start = cursor?.start ?? 0
        starts.append(start)
        if failNext { failNext = false; throw URLError(.timedOut) }
        if query == "slow" { try await Task.sleep(nanoseconds: 50_000_000) }
        let range = start == 0 ? 0..<15 : start == 15 ? 14..<30 : 14..<30
        return BookSearchPage(candidates: range.map { index in
            var book = Book.empty()
            book.title = "\(query)-\(index)"
            book.detailURL = "https://book.douban.com/subject/\(index)/"
            return BookSearchCandidate(book: book, source: .douban)
        }, nextCursor: BookSearchCursor(start: start + 15, usesFallback: false))
    }
}

@main struct RemoteSearchTests {
    static func html(_ ids: Range<Int>, next: Int? = nil) -> String {
        let items = ids.map { ["tpl_name": "search_subject", "url": "https://book.douban.com/subject/\($0)/", "title": "图书\($0)", "abstract": "作者 / 出版社 / 2026 / 30元"] }
        let data = try! JSONSerialization.data(withJSONObject: ["items": items])
        let nextHTML = next.map { "<span class='next'><a href='?start=\($0)&amp;cat=1001'>后页</a></span>" } ?? ""
        return "<script>window.__DATA__ = \(String(data: data, encoding: .utf8)!);</script>" + nextHTML
    }

    @MainActor static func main() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SearchURLProtocol.self]
        let service = RemoteSearchService(session: URLSession(configuration: config))
        SearchURLProtocol.handler = { request in
            precondition(request.url!.host == "search.douban.com")
            let items = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)!.queryItems!
            precondition(items.first { $0.name == "search_text" }!.value == "书名 & 作者")
            let start = Int(items.first { $0.name == "start" }!.value!)!
            switch start {
            case 0: return (200, html(0..<15, next: 15))
            case 15: return (200, html(15..<18))
            default: preconditionFailure("Unexpected offset")
            }
        }
        let first = try await service.searchBooksPage(query: "书名 & 作者", cursor: nil)
        precondition(first.candidates.count == 15 && first.nextCursor?.start == 15)
        let second = try await service.searchBooksPage(query: "书名 & 作者", cursor: first.nextCursor)
        precondition(second.candidates.count == 3 && second.nextCursor == nil)
        SearchURLProtocol.handler = { _ in (200, html(0..<15)) }
        let noAnchor = try await service.searchBooksPage(query: "书名", cursor: nil)
        precondition(noAnchor.nextCursor?.start == 15)
        SearchURLProtocol.handler = { request in
            if request.url!.host == "search.douban.com" { return (200, "<html></html>") }
            precondition(request.url!.host == "www.douban.com")
            return (200, html(0..<20))
        }
        let fallback = try await service.searchBooksPage(query: "书名", cursor: nil)
        precondition(fallback.nextCursor == BookSearchCursor(start: 20, usesFallback: true))
        _ = try await service.searchBooksPage(query: "书名", cursor: fallback.nextCursor)
        for (status, content) in [(403, "Forbidden"), (200, "检测到有异常请求 captcha_image")] {
            SearchURLProtocol.handler = { _ in (status, content) }
            do {
                _ = try await service.searchBooksPage(query: "书名", cursor: nil)
                preconditionFailure("Expected request/verification error")
            } catch { }
        }
        SearchURLProtocol.handler = { request in
            if request.url!.host == "book.douban.com" {
                return (200, "<span property=\"v:itemreviewed\">ISBN测试</span><div id=\"info\"><span class=\"pl\">ISBN:</span>9780141036144<br/></div>")
            }
            return (200, html(0..<1))
        }
        let isbnBook = try await service.searchBook(byISBN: "9780141036144")
        precondition(isbnBook?.title == "ISBN测试")
        SearchURLProtocol.handler = { _ in
            (200, "<span property='v:itemreviewed'>合译</span><div id='info'><span class='pl'>作者:</span><a>作者甲</a><a>作者乙</a><br/><span class='pl'>译者:</span><a>沈国华</a> / <a>钱培鑫</a> / <a>曹德明</a><br/></div>")
        }
        var multiple = Book.empty()
        multiple.detailURL = "https://book.douban.com/subject/123/"
        let detail = try await service.fetchBookDetail(for: BookSearchCandidate(book: multiple, source: .douban))
        precondition(detail.authorNames == ["作者甲", "作者乙"])
        precondition(detail.translatorNames == ["沈国华", "钱培鑫", "曹德明"])
        precondition(SearchURLProtocol.requests.allSatisfy { ($0.url!.host ?? "").hasSuffix(".douban.com") })

        let stub = PagedSearchStub()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let vm = BooksViewModel(db: DatabaseManager(databaseURL: folder.appendingPathComponent("test.sqlite")), remote: stub)
        await vm.searchFuzzyImport("books")
        precondition(vm.importCandidates.count == 15 && vm.hasMoreImportResults)
        stub.failNext = true
        await vm.loadMoreImportResults()
        precondition(vm.importCandidates.count == 15 && vm.hasMoreImportResults && !vm.lastError.isEmpty)
        await vm.loadMoreImportResults()
        precondition(vm.importCandidates.count == 30 && vm.hasMoreImportResults && vm.lastError.isEmpty)
        precondition(stub.starts == [0, 15, 15])
        await vm.loadMoreImportResults()
        precondition(vm.importCandidates.count == 30 && !vm.hasMoreImportResults)
        let slow = Task { await vm.searchFuzzyImport("slow") }
        await Task.yield()
        await vm.searchFuzzyImport("new")
        await slow.value
        precondition(vm.importCandidates.allSatisfy { $0.book.title.hasPrefix("new-") })
        vm.resetImportSearch()
        precondition(vm.importCandidates.isEmpty && !vm.hasMoreImportResults)
        print("Passed Douban-only requests, paging URLs, fallback cursors, encoding, verification/errors, ISBN, deduplication, retry and stale-search checks")
    }
}
