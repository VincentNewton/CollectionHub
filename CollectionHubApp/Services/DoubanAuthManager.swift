import Foundation

enum DoubanAuthManager {
    private static let cookieStorageKey = "douban.cookies.storage"

    static func persistDoubanCookies() {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        let doubanCookies = cookies.filter { cookie in
            cookie.domain.contains("douban.com")
        }
        let serialized = doubanCookies.compactMap { cookie -> [String: Any]? in
            guard let properties = cookie.properties else { return nil }
            var mapped: [String: Any] = [:]
            for (key, value) in properties {
                mapped[key.rawValue] = value
            }
            return mapped
        }
        UserDefaults.standard.set(serialized, forKey: cookieStorageKey)
    }

    static func restoreDoubanCookies() {
        guard let raw = UserDefaults.standard.array(forKey: cookieStorageKey) as? [[String: Any]] else {
            return
        }
        for item in raw {
            var properties: [HTTPCookiePropertyKey: Any] = [:]
            for (key, value) in item {
                properties[HTTPCookiePropertyKey(key)] = value
            }
            if let cookie = HTTPCookie(properties: properties) {
                HTTPCookieStorage.shared.setCookie(cookie)
            }
        }
    }

    static func hasValidDoubanSession() -> Bool {
        let cookies = HTTPCookieStorage.shared.cookies ?? []
        return cookies.contains { cookie in
            cookie.domain.contains("douban.com") && (cookie.name == "dbcl2" || cookie.name == "ck")
        }
    }
}
