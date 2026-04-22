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
            AuthorsView()
                .tabItem { Label("作者", systemImage: "person.2") }
        }
    }
}
