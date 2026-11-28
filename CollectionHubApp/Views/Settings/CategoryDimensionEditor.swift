import SwiftUI

struct CategoryDimensionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var dimensions: [BookCategoryDimension] = DatabaseManager.shared.fetchCategoryDimensions()
    @State private var editing: BookCategoryDimension?
    @State private var showingAdd = false
    @State private var parentForNew: BookCategoryDimension?

    private var majors: [BookCategoryDimension] { dimensions.filter { $0.level == 1 } }
    private func children(of parent: String) -> [BookCategoryDimension] {
        dimensions.filter { $0.parentID == parent }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        List {
            ForEach(majors) { major in
                Section {
                    dimensionRow(major)
                    ForEach(children(of: major.id)) { secondary in
                        dimensionRow(secondary, indent: 16)
                        ForEach(children(of: secondary.id)) { tertiary in
                            dimensionRow(tertiary, indent: 32)
                        }
                    }
                } header: {
                    Text(major.name)
                }
            }
        }
        .navigationTitle("类目管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("新增一级类目") { parentForNew = nil; showingAdd = true }
                    ForEach(majors) { major in
                        Button("在 \(major.name) 下新增二级类目") { parentForNew = major; showingAdd = true }
                    }
                } label: { Label("新增", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $showingAdd) {
            CategoryDimensionForm(parent: parentForNew, level: parentForNew == nil ? 1 : 2) { name, id in
                let level = parentForNew == nil ? 1 : 2
                let dimension = BookCategoryDimension(id: id, name: name, parentID: parentForNew?.id, level: level)
                guard !dimensions.contains(where: { $0.id == id }) else { return }
                dimensions.append(dimension)
                _ = DatabaseManager.shared.upsertCategoryDimension(dimension)
                showingAdd = false
            }
        }
        .sheet(item: $editing) { item in
            CategoryDimensionForm(existing: item, parent: item.parentID.flatMap { id in dimensions.first { $0.id == id } }, level: item.level) { name, _ in
                guard let index = dimensions.firstIndex(where: { $0.id == item.id }) else { return }
                var updated = item
                updated.name = name
                dimensions[index] = updated
                _ = DatabaseManager.shared.upsertCategoryDimension(updated)
                editing = nil
            }
        }
        .onAppear {
            if dimensions.isEmpty { dimensions = DatabaseManager.shared.fetchCategoryDimensions() }
        }
    }

    @ViewBuilder
    private func dimensionRow(_ item: BookCategoryDimension, indent: CGFloat = 0) -> some View {
        HStack {
            Image(systemName: item.level == 1 ? "folder" : item.level == 2 ? "folder.badge.gearshape" : "doc.text")
                .foregroundStyle(item.level == 1 ? LibraryStyle.accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                Text(item.id).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Button("编辑名称") { editing = item }
                if item.level < 3 {
                    Button("新增下级类目") { parentForNew = item; showingAdd = true }
                }
                Button("删除类目", role: .destructive) {
                    delete(item)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .imageScale(.large)
                    .accessibilityLabel("类目操作")
            }
        }
        .padding(.leading, indent)
    }

    private func delete(_ item: BookCategoryDimension) {
        let descendants = dimensions.filter { descendant(of: $0, root: item.id) }
        let ids = Set([item.id] + descendants.map(\.id))
        dimensions.removeAll { ids.contains($0.id) }
        for id in ids { _ = DatabaseManager.shared.deleteCategoryDimension(id: id) }
        _ = DatabaseManager.shared.removeCategoryReferences(ids: ids)
    }

    private func descendant(of item: BookCategoryDimension, root: String) -> Bool {
        var parent = item.parentID
        while let value = parent {
            if value == root { return true }
            parent = dimensions.first(where: { $0.id == value })?.parentID
        }
        return false
    }
}

private struct CategoryDimensionForm: View {
    @Environment(\.dismiss) private var dismiss
    let parent: BookCategoryDimension?
    let level: Int
    let existing: BookCategoryDimension?
    let onSave: (String, String) -> Void
    @State private var name: String
    @State private var id: String

    init(existing: BookCategoryDimension? = nil, parent: BookCategoryDimension?, level: Int, onSave: @escaping (String, String) -> Void) {
        self.existing = existing; self.parent = parent; self.level = level; self.onSave = onSave
        _name = State(initialValue: existing?.name ?? "")
        _id = State(initialValue: existing?.id ?? "custom." + UUID().uuidString.lowercased())
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("类目名称", text: $name)
                if existing == nil { TextField("英文 ID", text: $id).textInputAutocapitalization(.never) }
                LabeledContent("层级", value: "\(level) 级")
                if let parent { LabeledContent("父类目", value: parent.name) }
            }
            .navigationTitle(existing == nil ? "新增类目" : "编辑类目")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanID = id.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanName.isEmpty, !cleanID.isEmpty else { return }
                        onSave(cleanName, cleanID)
                        dismiss()
                    }
                }
            }
        }
    }
}
