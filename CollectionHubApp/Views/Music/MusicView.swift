import SwiftUI

struct MusicView: View {
    @StateObject private var vm = MusicViewModel()
    @State private var showEditor = false
    @State private var showImport = false
    @State private var editing = MusicRecord(id: nil, title: "", coverImageURL: "", creator: "", works: [], medium: "", uniqueCode: "", ispfRoute: "")

    var body: some View {
        NavigationStack {
            List {
                ForEach(vm.items) { item in
                    Button {
                        editing = item
                        showEditor = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.headline)
                            Text(item.creator).font(.subheadline)
                            Text("编码: \(item.uniqueCode) | 介质: \(item.medium)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete(perform: vm.delete)
            }
            .searchable(text: $vm.query, prompt: "标题 / 创作者 / 作品编号")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .navigationTitle("音乐管理")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("导入") { showImport = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = MusicRecord(id: nil, title: "", coverImageURL: "", creator: "", works: [], medium: "", uniqueCode: "", ispfRoute: "")
                        showEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .onAppear { vm.load() }
            .sheet(isPresented: $showEditor) {
                NavigationStack {
                    MusicEditorView(value: $editing) { value in
                        vm.save(value)
                        showEditor = false
                    }
                }
            }
            .sheet(isPresented: $showImport) {
                NavigationStack {
                    MusicImportView { code in
                        Task { await vm.importByCode(code) }
                    }
                }
            }
        }
    }
}

private struct MusicEditorView: View {
    @Binding var value: MusicRecord
    let onSave: (MusicRecord) -> Void

    var body: some View {
        Form {
            TextField("音乐标题", text: $value.title)
            TextField("封面图片 URL", text: $value.coverImageURL)
            TextField("创作者", text: $value.creator)
            TextField("包含作曲者和作品（| 分隔）", text: Binding(
                get: { value.works.joined(separator: "|") },
                set: { value.works = $0.split(separator: "|").map { String($0).trimmingCharacters(in: .whitespaces) } }
            ))
            TextField("介质（CD/黑胶）", text: $value.medium)
            TextField("唯一编码", text: $value.uniqueCode)
            TextField("ISPF 路由", text: $value.ispfRoute)
        }
        .navigationTitle("编辑音乐")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { onSave(value) }
                    .disabled(value.title.isEmpty || value.uniqueCode.isEmpty)
            }
        }
    }
}

private struct MusicImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var showScanner = false
    let onImport: (String) -> Void

    var body: some View {
        Form {
            TextField("输入条码/唯一编码", text: $code)
            Button("导入") {
                onImport(code)
                dismiss()
            }
            Button("扫码识别") {
                showScanner = true
            }
        }
        .navigationTitle("导入音乐")
        .sheet(isPresented: $showScanner) {
            CodeScannerView { value in
                code = value
                showScanner = false
            }
            .ignoresSafeArea()
        }
    }
}
