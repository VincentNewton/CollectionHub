import SwiftUI
import WebKit

struct DoubanLoginView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isLoggedIn = DoubanAuthManager.hasValidDoubanSession()

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Text(isLoggedIn ? "已检测到豆瓣登录态" : "请在网页中完成豆瓣登录")
                    .font(.subheadline)
                    .foregroundStyle(isLoggedIn ? .green : .secondary)

                DoubanLoginWebView {
                    DoubanAuthManager.persistDoubanCookies()
                    isLoggedIn = DoubanAuthManager.hasValidDoubanSession()
                }
            }
            .navigationTitle("豆瓣登录")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}

private struct DoubanLoginWebView: UIViewRepresentable {
    let onCookieUpdated: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCookieUpdated: onCookieUpdated)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        if let url = URL(string: "https://accounts.douban.com/passport/login?source=main") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onCookieUpdated: () -> Void

        init(onCookieUpdated: @escaping () -> Void) {
            self.onCookieUpdated = onCookieUpdated
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
                for cookie in cookies where cookie.domain.contains("douban.com") {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
                self.onCookieUpdated()
            }
        }
    }
}
