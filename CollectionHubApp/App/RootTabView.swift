import SwiftUI

struct RootTabView: View {
    var body: some View {
        TabView {
            BooksView()
                .tabItem { Label("书籍", systemImage: "books.vertical") }
            MagazinesView()
                .tabItem { Label("杂志", systemImage: "newspaper") }
            MusicView()
                .tabItem { Label("音乐", systemImage: "music.note.list") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .tint(LibraryStyle.accent)
    }
}


private struct SettingsView: View {
    @State private var showDoubanLogin = false
    @State private var hasDoubanSession = DoubanAuthManager.hasValidDoubanSession()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CollectionHeading(title: "收藏，是生活的另一种记录。", subtitle: "你的书籍、杂志与音乐，都安放在这里。", symbol: "square.stack.3d.up")
                        .listRowBackground(Color.clear)
                }
                Section("豆瓣账号") {
                    LabeledContent("登录状态", value: hasDoubanSession ? "已登录" : "未登录")
                    Button("豆瓣登录") { showDoubanLogin = true }
                }
                Section("关于") {
                    LabeledContent("应用", value: "CollectionHub")
                    Text("管理书籍、杂志与音乐收藏")
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(LibraryStyle.background)
            .navigationTitle("设置")
            .sheet(isPresented: $showDoubanLogin, onDismiss: {
                DoubanAuthManager.persistDoubanCookies()
                hasDoubanSession = DoubanAuthManager.hasValidDoubanSession()
            }) {
                DoubanLoginView()
            }
        }
    }
}


enum LibraryStyle {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.52, green: 0.76, blue: 0.66, alpha: 1) : UIColor(red: 0.17, green: 0.36, blue: 0.30, alpha: 1)
    })
    static let background = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGroupedBackground : UIColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1)
    })
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

struct CollectionHeading: View {
    let title: String
    let subtitle: String
    let symbol: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.system(.title2, design: .serif, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: symbol).font(.system(size: 26, weight: .light))
                .foregroundStyle(LibraryStyle.accent)
                .frame(width: 54, height: 54)
                .background(LibraryStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        }
        .padding(.vertical, 12)
    }
}

struct LibraryEmptyState: View {
    let title: String
    let message: String
    let symbol: String

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 38, weight: .light))
                .foregroundStyle(LibraryStyle.accent)
                .padding(22)
                .background(LibraryStyle.accent.opacity(0.07), in: Circle())
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 44).padding(.horizontal, 24)
    }
}
