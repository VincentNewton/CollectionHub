import SwiftUI

struct MusicView: View {
    @StateObject private var vm = MusicViewModel()
    @State private var showEditor = false
    @State private var showImport = false
    @State private var editing = MusicRecord(id: nil, title: "", coverImageURL: "", creator: "", works: [], medium: "", uniqueCode: "", ispfRoute: "")

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CollectionHeading(title: "把喜欢的声音，留在身边。", subtitle: "\(vm.items.count) 张唱片 · 一张唱片，一段属于你的旋律。", symbol: "opticaldisc")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 12, trailing: 4))
                }
                if vm.items.isEmpty {
                    LibraryEmptyState(title: "等待第一张唱片", message: "点击右上角 +，添加你的收藏。", symbol: "opticaldisc")
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(vm.items) { item in
                    Button {
                        editing = item
                        showEditor = true
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: "opticaldisc").font(.system(size: 38, weight: .ultraLight))
                                .foregroundStyle(LibraryStyle.accent)
                                .frame(width: 72, height: 72)
                                .background(LibraryStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.title).font(.system(.headline, design: .serif)).lineLimit(2)
                                Text(item.creator.isEmpty ? "创作者待补充" : item.creator).font(.subheadline).foregroundStyle(.secondary)
                                Text(item.medium.isEmpty ? "音乐收藏" : item.medium).font(.caption).foregroundStyle(LibraryStyle.accent)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                        .foregroundStyle(.primary).padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
                .onDelete(perform: vm.delete)
            }
            .searchable(text: $vm.query, prompt: "标题 / 创作者 / 作品编号")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(LibraryStyle.background)
            .navigationTitle("音乐馆")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editing = MusicRecord(id: nil, title: "", coverImageURL: "", creator: "", works: [], medium: "", uniqueCode: "", ispfRoute: "")
                            showEditor = true
                        } label: { Label("手动添加", systemImage: "square.and.pencil") }
                        Button { showImport = true } label: { Label("编号／扫码导入", systemImage: "barcode.viewfinder") }
                    } label: {
                        Image(systemName: "plus").font(.headline).frame(width: 38, height: 38)
                            .background(LibraryStyle.accent.opacity(0.10), in: Circle())
                    }
                    .accessibilityLabel("添加收藏")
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
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("唱片资料")
        .navigationBarTitleDisplayMode(.inline)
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
