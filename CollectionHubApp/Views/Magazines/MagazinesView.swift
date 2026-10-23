import SwiftUI

struct MagazinesView: View {
    @StateObject private var vm = MagazinesViewModel()
    @State private var showEditor = false
    @State private var showImport = false
    @State private var editing = Magazine(id: nil, name: "", serialNumber: "", edition: "", summary: "")

    var body: some View {
        NavigationStack {
            List {
                Section {
                    CollectionHeading(title: "收藏每一期灵感", subtitle: "\(vm.items.count) 期收藏 · 从创刊号到新一期，留下值得翻阅的故事。", symbol: "newspaper")
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 12, trailing: 4))
                }
                if vm.items.isEmpty {
                    LibraryEmptyState(title: "杂志架还是空的", message: "点击右上角 +，添加你的收藏。", symbol: "newspaper")
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                ForEach(vm.items) { item in
                    Button {
                        editing = item
                        showEditor = true
                    } label: {
                        HStack(spacing: 16) {
                            Image(systemName: "newspaper").font(.system(size: 28, weight: .light))
                                .foregroundStyle(LibraryStyle.accent)
                                .frame(width: 62, height: 82)
                                .background(LibraryStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.name).font(.system(.headline, design: .serif))
                                Text(item.edition.isEmpty ? "版别待补充" : item.edition).font(.subheadline).foregroundStyle(.secondary)
                                Text(item.serialNumber).font(.caption).foregroundStyle(.tertiary)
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
            .searchable(text: $vm.query, prompt: "杂志名称 / 编号 / 版别")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(LibraryStyle.background)
            .navigationTitle("杂志架")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            editing = Magazine(id: nil, name: "", serialNumber: "", edition: "", summary: "")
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
                    MagazineEditorView(value: $editing) { value in
                        vm.save(value)
                        showEditor = false
                    }
                }
            }
            .sheet(isPresented: $showImport) {
                NavigationStack {
                    MagazineImportView { code in
                        Task { await vm.importByCode(code) }
                    }
                }
            }
        }
    }
}

private struct MagazineEditorView: View {
    @Binding var value: Magazine
    let onSave: (Magazine) -> Void

    var body: some View {
        Form {
            TextField("杂志名称", text: $value.name)
            TextField("杂志编号", text: $value.serialNumber)
            TextField("版别", text: $value.edition)
            TextField("内容简介", text: $value.summary, axis: .vertical)
        }
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle("杂志资料")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { onSave(value) }
                    .disabled(value.name.isEmpty || value.serialNumber.isEmpty)
            }
        }
    }
}

private struct MagazineImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var showScanner = false
    let onImport: (String) -> Void

    var body: some View {
        Form {
            TextField("输入杂志编号", text: $code)
            Button("导入") {
                onImport(code)
                dismiss()
            }
            Button("扫码识别") {
                showScanner = true
            }
        }
        .navigationTitle("导入杂志")
        .sheet(isPresented: $showScanner) {
            CodeScannerView { value in
                code = value
                showScanner = false
            }
            .ignoresSafeArea()
        }
    }
}
