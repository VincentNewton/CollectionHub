import SwiftUI

struct AuthorsView: View {
    @StateObject private var vm = AuthorsViewModel()
    @State private var showAuthorEditor = false
    @State private var showMappingEditor = false
    @State private var author = Author(id: nil, name: "", profile: "", aliases: [])
    @State private var mapAuthorId: Int64 = 0
    @State private var mapMediaType: MediaType = .book
    @State private var mapItemId = ""
    @State private var mapDisplayName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("作者") {
                    ForEach(vm.authors) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline)
                            if !item.aliases.isEmpty {
                                Text(item.aliases.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                        .onTapGesture {
                            author = item
                            showAuthorEditor = true
                        }
                    }
                }

                Section("作者-作品映射") {
                    ForEach(vm.mappings) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.itemDisplayName).font(.headline)
                            Text("作者ID: \(item.authorId) | 类型: \(item.mediaType.rawValue) | ItemID: \(item.itemId)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .searchable(text: $vm.query, prompt: "作者名 / 别名")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .navigationTitle("作者管理")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("映射+") { showMappingEditor = true }
                    Button {
                        author = Author(id: nil, name: "", profile: "", aliases: [])
                        showAuthorEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .onAppear { vm.load() }
            .sheet(isPresented: $showAuthorEditor) {
                NavigationStack {
                    AuthorEditorView(author: $author) { value in
                        vm.saveAuthor(value)
                        showAuthorEditor = false
                    }
                }
            }
            .sheet(isPresented: $showMappingEditor) {
                NavigationStack {
                    Form {
                        Picker("作者", selection: $mapAuthorId) {
                            ForEach(vm.authors) { value in
                                Text("\(value.name) (\(value.id ?? 0))").tag(value.id ?? 0)
                            }
                        }
                        Picker("媒体类型", selection: $mapMediaType) {
                            ForEach(MediaType.allCases, id: \.self) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        TextField("作品记录ID", text: $mapItemId)
                        TextField("显示名称", text: $mapDisplayName)
                    }
                    .navigationTitle("新增映射")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("保存") {
                                vm.addMapping(authorId: mapAuthorId, mediaType: mapMediaType, itemId: Int64(mapItemId) ?? 0, displayName: mapDisplayName)
                                showMappingEditor = false
                            }
                            .disabled(mapAuthorId == 0 || mapDisplayName.isEmpty)
                        }
                    }
                }
            }
        }
    }
}

private struct AuthorEditorView: View {
    @Binding var author: Author
    let onSave: (Author) -> Void

    var body: some View {
        Form {
            TextField("作者名", text: $author.name)
            TextField("作者简介", text: $author.profile, axis: .vertical)
            TextField("别名（逗号分隔）", text: Binding(
                get: { author.aliases.joined(separator: ",") },
                set: { author.aliases = $0.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) } }
            ))
        }
        .navigationTitle("编辑作者")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { onSave(author) }
                    .disabled(author.name.isEmpty)
            }
        }
    }
}
