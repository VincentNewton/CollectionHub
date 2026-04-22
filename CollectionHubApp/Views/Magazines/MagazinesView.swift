import SwiftUI

struct MagazinesView: View {
    @StateObject private var vm = MagazinesViewModel()
    @State private var showEditor = false
    @State private var showImport = false
    @State private var editing = Magazine(id: nil, name: "", serialNumber: "", edition: "", summary: "")

    var body: some View {
        NavigationStack {
            List {
                ForEach(vm.items) { item in
                    Button {
                        editing = item
                        showEditor = true
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline)
                            Text("编号: \(item.serialNumber)").font(.caption).foregroundStyle(.secondary)
                            Text(item.edition).font(.subheadline)
                        }
                    }
                }
                .onDelete(perform: vm.delete)
            }
            .searchable(text: $vm.query, prompt: "杂志名称 / 编号 / 版别")
            .onChange(of: vm.query) { _, _ in vm.load() }
            .navigationTitle("杂志管理")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("导入") { showImport = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editing = Magazine(id: nil, name: "", serialNumber: "", edition: "", summary: "")
                        showEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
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
        .navigationTitle("编辑杂志")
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
