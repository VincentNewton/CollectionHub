import SwiftUI
import UIKit
import CryptoKit

struct CachedCoverImageView: View {
    let urlString: String
    let width: CGFloat
    let height: CGFloat

    @StateObject private var loader = CachedCoverImageLoader()

    var body: some View {
        Group {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if loader.isLoading {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.15))
                    .overlay(ProgressView())
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.15))
                    .overlay(Text("无封面").font(.caption2).foregroundStyle(.secondary))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: urlString) {
            await loader.load(urlString: urlString)
        }
    }
}

@MainActor
final class CachedCoverImageLoader: ObservableObject {
    @Published var image: UIImage?
    @Published var isLoading = false

    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    func load(urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let remoteURL = URL(string: trimmed) else {
            image = nil
            isLoading = false
            return
        }

        if let local = cachedFileURL(for: trimmed),
           FileManager.default.fileExists(atPath: local.path),
           let data = try? Data(contentsOf: local),
           let image = UIImage(data: data) {
            self.image = image
            self.isLoading = false
            return
        }

        isLoading = true
        defer { isLoading = false }

        var request = URLRequest(url: remoteURL)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://book.douban.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 20

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let image = UIImage(data: data) else {
            return
        }

        self.image = image
        if let local = cachedFileURL(for: trimmed) {
            try? FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: local, options: .atomic)
        }
    }

    private func cachedFileURL(for urlString: String) -> URL? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = cacheDir.appendingPathComponent("CollectionHubCoverCache", isDirectory: true)
        let hash = SHA256.hash(data: Data(urlString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(hash).img")
    }
}
