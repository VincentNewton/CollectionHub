import SwiftUI
import UIKit
import CryptoKit
import PhotosUI
import Network

private enum BookSheet: Identifiable {
    case detail(Book), editor(Book), search, scan
    var id: String {
        switch self {
        case .detail(let book): return "detail-\(book.id.map(String.init) ?? book.isbn)"
        case .editor(let book): return "editor-\(book.id.map(String.init) ?? "new")"
        case .search: return "search"
        case .scan: return "scan"
        }
    }
}

private enum LibrarySearchScope: String, CaseIterable, Identifiable {
    case all, books, authors, translators
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "全部"
        case .books: return "书籍"
        case .authors: return "作者"
        case .translators: return "译者"
        }
    }
}

struct BooksView: View {
    @StateObject private var vm = BooksViewModel()
    @State private var sheet: BookSheet?
    @State private var selectedAuthor: Author?
    @State private var selecting = false
    @State private var selection: Set<Int64> = []
    @State private var showTags = false
    @State private var tagInput = ""
    @State private var confirmRemoval = false
    @State private var sortOption: BookSortOption = .titleAsc
    @State private var groupOption: BookGroupOption = .none
    @State private var searchScope: LibrarySearchScope = .all
    @State private var searchTask: Task<Void, Never>?
    @State private var selectedMajorCategoryID = ""
    @State private var selectedSecondaryCategoryID = ""
    @State private var selectedTertiaryCategoryID = ""
    @State private var selectedCountry = ""
    @State private var selectedPublisher = ""
    @State private var selectedReadingStatus: ReadingStatus? = nil
    @State private var selectedAuthorCountry = ""
    @State private var selectedAuthorEra = ""
    @State private var selectedAuthorInitial = ""
    @State private var missingFilter: MissingBookField = .none

    private var trimmedQuery: String {
        vm.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    private var isShowingAuthorDirectory: Bool {
        groupOption == .author && missingFilter != .author
    }

    var body: some View {
        NavigationStack {
            List {
                if isSearching {
                    searchResultRows
                } else if isShowingAuthorDirectory {
                    authorRows
                } else {
                    let sections = groupedBooks
                    if sections.allSatisfy({ $0.items.isEmpty }) {
                        Section {
                            LibraryEmptyState(
                                title: vm.totalBookCount == 0 ? "书房，等你添上第一本书" : "没有符合筛选条件的藏书",
                                message: vm.totalBookCount == 0 ? "点击右上角 +，搜索、扫码或手动录入。" : "试试调整筛选条件，或点击清除查看全部藏书。",
                                symbol: "book.closed"
                            )
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        } header: {
                            libraryHeaderControls
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                        }
                    } else {
                        ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                            Section {
                                ForEach(section.items) { item in
                                    bookRowButton(item)
                                }
                            } header: {
                                VStack(alignment: .leading, spacing: 12) {
                                    if index == 0 {
                                        libraryHeaderControls
                                    }
                                    HStack {
                                        Text(section.title)
                                        Spacer()
                                        Text("\(section.items.count) 本").monospacedDigit()
                                    }
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                }
                                .textCase(nil)
                                .listRowInsets(EdgeInsets(top: index == 0 ? 0 : 8, leading: 0, bottom: 6, trailing: 0))
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .contentMargins(.top, 4, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(LibraryStyle.background)
            .onChange(of: vm.query) { _, newValue in
                selection.removeAll()
                if !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    selecting = false
                }
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(for: .milliseconds(200))
                    guard !Task.isCancelled else { return }
                    await vm.applySearchAsync(includeAuthors: true)
                }
            }
            .onChange(of: groupOption) { _, _ in
                syncSortOption()
            }
            .onChange(of: missingFilter) { _, _ in
                syncSortOption()
            }
            .navigationTitle("我的书房")
            .navigationDestination(item: $selectedAuthor) { author in
                AuthorDetailView(author: author, onChanged: { vm.load() })
            }
            .safeAreaInset(edge: .bottom) {
                if selecting { selectionActions }
            }
            .alert("添加标签", isPresented: $showTags) {
                TextField("多个标签用逗号分隔", text: $tagInput)
                Button("取消", role: .cancel) {}
                Button("添加") {
                    let tags = tagInput.components(separatedBy: CharacterSet(charactersIn: ",，、\n"))
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    vm.updateSelection(selection, tags: tags)
                }
            }
            .alert("操作失败", isPresented: Binding(get: { !vm.lastError.isEmpty && sheet == nil }, set: { if !$0 { vm.lastError = "" } })) {
                Button("好") { vm.lastError = "" }
            } message: { Text(vm.lastError) }
            .confirmationDialog("取消收藏选中的 \(selection.count) 本书？", isPresented: $confirmRemoval, titleVisibility: .visible) {
                Button("取消收藏", role: .destructive) {
                    vm.updateSelection(selection, remove: true); selection.removeAll()
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(selecting ? "完成" : "选择") {
                        selecting.toggle(); selection.removeAll()
                    }
                    .disabled(isSearching)
                }
                ToolbarSearchBarItem(text: $vm.query, prompt: "搜索书籍、作者或译者", hasLeadingItem: true) {
                    searchScope = .all
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { sheet = .editor(.empty()) } label: { Label("手动导入", systemImage: "square.and.pencil") }
                        Button { sheet = .search } label: { Label("搜索导入", systemImage: "magnifyingglass") }
                        Button { sheet = .scan } label: { Label("扫码导入", systemImage: "barcode.viewfinder") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("添加书籍")
                }
            }
            .onAppear { vm.load() }
            .onDisappear { searchTask?.cancel() }
            .sheet(item: $sheet, onDismiss: { vm.load() }) { destination in
                switch destination {
                case .detail(let book): BookDetailView(book: book) { sheet = .editor(book) }
                case .editor(let book): BookEditorSheet(initialBook: book, vm: vm)
                case .search: NavigationStack { BookImportView(vm: vm) }
                case .scan: BookScanImportView(vm: vm)
                }
            }
        }
    }

    private func bookRowButton(_ item: Book) -> some View {
        Button {
            if selecting, let id = item.id {
                if !selection.insert(id).inserted { selection.remove(id) }
            } else { sheet = .detail(item) }
        } label: {
            HStack {
                if selecting {
                    Image(systemName: item.id.map(selection.contains) == true ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(LibraryStyle.accent)
                }
                BookLibraryRow(book: item, categoryDimensionMap: vm.categoryDimensionMap)
            }
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button("取消收藏", role: .destructive) {
                if let id = item.id { vm.deleteBook(id: id); selection.remove(id) }
            }
        }
    }

    private var matchedSearchAuthors: [AuthorLibraryEntry] {
        vm.authorEntries.filter { !$0.works.isEmpty || $0.translations.isEmpty }
    }

    private var matchedSearchTranslators: [AuthorLibraryEntry] {
        vm.authorEntries.filter { !$0.translations.isEmpty }
    }

    private var searchScopeBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LibrarySearchScope.allCases) { scope in
                    let selected = searchScope == scope
                    let count = searchResultCount(for: scope)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            searchScope = scope
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(scope.title)
                            Text("\(count)")
                                .font(.caption2.monospacedDigit())
                                .opacity(selected ? 0.88 : 0.65)
                        }
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 12)
                        .frame(height: 32)
                        .foregroundStyle(selected ? Color(uiColor: .systemBackground) : .primary)
                        .background(selected ? LibraryStyle.accent : LibraryStyle.card, in: Capsule())
                        .overlay {
                            if !selected {
                                Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func searchResultCount(for scope: LibrarySearchScope) -> Int {
        switch scope {
        case .all: return vm.items.count + vm.authorEntries.count
        case .books: return vm.items.count
        case .authors: return matchedSearchAuthors.count
        case .translators: return matchedSearchTranslators.count
        }
    }

    private var libraryHeaderControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(vm.totalBookCount) 本藏书")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if isSearching {
                searchScopeBar
            } else {
                libraryControlBar
            }
        }
        .textCase(nil)
        .padding(.bottom, 2)
    }

    @ViewBuilder
    private var searchResultRows: some View {
        switch searchScope {
        case .all:
            if vm.authorEntries.isEmpty && vm.items.isEmpty {
                Section {
                    LibraryEmptyState(
                        title: "没有找到相关结果",
                        message: "试试其他书名、作者、译者或 ISBN。",
                        symbol: "magnifyingglass"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    libraryHeaderControls
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                }
            } else {
                if !vm.authorEntries.isEmpty {
                    Section {
                        ForEach(vm.authorEntries) { entry in
                            NavigationLink {
                                AuthorDetailView(author: entry.author, onChanged: { vm.load() })
                            } label: {
                                AuthorLibraryRow(entry: entry)
                            }
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 12) {
                            libraryHeaderControls
                            HStack {
                                Text("作者 / 译者")
                                Spacer()
                                Text("\(vm.authorEntries.count) 位").monospacedDigit()
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                    }
                }
                if !vm.items.isEmpty {
                    Section {
                        ForEach(vm.items) { item in
                            bookRowButton(item)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 12) {
                            if vm.authorEntries.isEmpty {
                                libraryHeaderControls
                            }
                            HStack {
                                Text("书籍")
                                Spacer()
                                Text("\(vm.items.count) 本").monospacedDigit()
                            }
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        }
                        .textCase(nil)
                        .listRowInsets(EdgeInsets(top: vm.authorEntries.isEmpty ? 0 : 8, leading: 0, bottom: 6, trailing: 0))
                    }
                }
            }
        case .books:
            if vm.items.isEmpty {
                Section {
                    LibraryEmptyState(
                        title: "没有找到相关藏书",
                        message: "试试其他书名、作者、出版社或 ISBN。",
                        symbol: "book.closed"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    libraryHeaderControls
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                }
            } else {
                Section {
                    ForEach(vm.items) { item in
                        bookRowButton(item)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 12) {
                        libraryHeaderControls
                        HStack {
                            Text("书籍搜索结果")
                            Spacer()
                            Text("\(vm.items.count) 本").monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                }
            }
        case .authors:
            if matchedSearchAuthors.isEmpty {
                Section {
                    LibraryEmptyState(
                        title: "没有找到相关作者",
                        message: "试试作者中文名、原名、国别、时代或代表作。",
                        symbol: "person.crop.rectangle"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    libraryHeaderControls
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                }
            } else {
                Section {
                    ForEach(matchedSearchAuthors) { entry in
                        NavigationLink {
                            AuthorDetailView(author: entry.author, onChanged: { vm.load() })
                        } label: {
                            AuthorLibraryRow(entry: entry)
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 12) {
                        libraryHeaderControls
                        HStack {
                            Text("作者库")
                            Spacer()
                            Text("\(matchedSearchAuthors.count) 位").monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                }
            }
        case .translators:
            if matchedSearchTranslators.isEmpty {
                Section {
                    LibraryEmptyState(
                        title: "没有找到相关译者",
                        message: "试试译者中文名、原名或简介关键词。",
                        symbol: "person.crop.rectangle"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    libraryHeaderControls
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                }
            } else {
                Section {
                    ForEach(matchedSearchTranslators) { entry in
                        NavigationLink {
                            AuthorDetailView(author: entry.author, onChanged: { vm.load() })
                        } label: {
                            AuthorLibraryRow(entry: entry)
                        }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 12) {
                        libraryHeaderControls
                        HStack {
                            Text("译者库")
                            Spacer()
                            Text("\(matchedSearchTranslators.count) 位").monospacedDigit()
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 6, trailing: 0))
                }
            }
        }
    }

    private var primaryFilterOptions: [BookGroupOption] {
        [.author, .country, .tags, .publisher, .status]
    }

    private var libraryControlBar: some View {
        HStack(spacing: 8) {
            if groupOption == .none {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(primaryFilterOptions) { option in
                            Button {
                                selectFilterDimension(option)
                            } label: {
                                Text(option.shortTitle)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .padding(.horizontal, 12)
                                    .frame(height: 32)
                                    .foregroundStyle(.primary)
                                    .background(LibraryStyle.card, in: Capsule())
                                    .overlay {
                                        Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Text(groupOption.shortTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(LibraryStyle.accent, in: Capsule())
                    .accessibilityAddTraits(.isSelected)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        activeDimensionSubFilters
                    }
                    .padding(.vertical, 2)
                }
            }

            Divider()
                .frame(height: 18)

            HStack(spacing: 6) {
                if groupOption != .none {
                    Button {
                        resetAllFilters()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                            Text("清除")
                                .font(.caption.weight(.medium))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .foregroundStyle(LibraryStyle.accent)
                        .background(LibraryStyle.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除筛选")
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
                sortMenuButton
            }
        }
    }

    @ViewBuilder
    private var activeDimensionSubFilters: some View {
        switch groupOption {
        case .author:
            subFilterMenuPill(
                title: selectedAuthorCountry.isEmpty ? "国籍" : selectedAuthorCountry,
                active: !selectedAuthorCountry.isEmpty
            ) {
                Button {
                    selectedAuthorCountry = ""
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部国籍", selected: selectedAuthorCountry.isEmpty && missingFilter != .author)
                }
                ForEach(authorCountryOptions, id: \.self) { value in
                    Button {
                        missingFilter = .none
                        selectedAuthorCountry = value
                    } label: {
                        menuOptionLabel(value, selected: selectedAuthorCountry == value)
                    }
                }
            }
            subFilterMenuPill(
                title: selectedAuthorEra.isEmpty ? "年代" : selectedAuthorEra,
                active: !selectedAuthorEra.isEmpty
            ) {
                Button {
                    selectedAuthorEra = ""
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部年代", selected: selectedAuthorEra.isEmpty && missingFilter != .author)
                }
                ForEach(authorEraOptions, id: \.self) { value in
                    Button {
                        missingFilter = .none
                        selectedAuthorEra = value
                    } label: {
                        menuOptionLabel(value, selected: selectedAuthorEra == value)
                    }
                }
            }
            subFilterMenuPill(
                title: selectedAuthorInitial.isEmpty ? "首字母" : selectedAuthorInitial,
                active: !selectedAuthorInitial.isEmpty
            ) {
                Button {
                    selectedAuthorInitial = ""
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部首字母", selected: selectedAuthorInitial.isEmpty && missingFilter != .author)
                }
                ForEach(authorInitialOptions, id: \.self) { value in
                    Button {
                        missingFilter = .none
                        selectedAuthorInitial = value
                    } label: {
                        menuOptionLabel(value, selected: selectedAuthorInitial == value)
                    }
                }
            }
            subFilterTogglePill(title: "缺失作者", active: missingFilter == .author) {
                if missingFilter == .author {
                    missingFilter = .none
                } else {
                    selectedAuthorCountry = ""
                    selectedAuthorEra = ""
                    selectedAuthorInitial = ""
                    missingFilter = .author
                }
            }

        case .country:
            subFilterMenuPill(
                title: selectedCountry.isEmpty ? "选择国别" : selectedCountry,
                active: !selectedCountry.isEmpty
            ) {
                Button {
                    selectedCountry = ""
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部国别", selected: selectedCountry.isEmpty && missingFilter != .country)
                }
                ForEach(countryOptions) { option in
                    Button {
                        missingFilter = .none
                        selectedCountry = option.name
                    } label: {
                        menuOptionLabel("\(option.name)（\(option.count)）", selected: selectedCountry == option.name)
                    }
                }
            }
            subFilterTogglePill(title: "缺失国别", active: missingFilter == .country) {
                if missingFilter == .country {
                    missingFilter = .none
                } else {
                    selectedCountry = ""
                    missingFilter = .country
                }
            }

        case .tags:
            subFilterMenuPill(
                title: selectedMajorCategory?.name ?? "一级类目",
                active: !selectedMajorCategoryID.isEmpty
            ) {
                Button {
                    clearCategoryFilter()
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部类目", selected: selectedMajorCategoryID.isEmpty && missingFilter != .category)
                }
                ForEach(categoryDirectory) { group in
                    Button {
                        missingFilter = .none
                        selectedMajorCategoryID = group.id
                        selectedSecondaryCategoryID = ""
                        selectedTertiaryCategoryID = ""
                    } label: {
                        menuOptionLabel(group.name, selected: selectedMajorCategoryID == group.id)
                    }
                }
            }
            if let group = selectedCategoryGroup, !group.nodes.isEmpty {
                subFilterMenuPill(
                    title: selectedSecondaryCategory?.name ?? "二级类目",
                    active: !selectedSecondaryCategoryID.isEmpty
                ) {
                    Button {
                        selectedSecondaryCategoryID = ""
                        selectedTertiaryCategoryID = ""
                    } label: {
                        menuOptionLabel("全部\(group.name)", selected: selectedSecondaryCategoryID.isEmpty)
                    }
                    ForEach(group.nodes) { node in
                        Button {
                            selectedSecondaryCategoryID = node.id
                            selectedTertiaryCategoryID = ""
                        } label: {
                            menuOptionLabel(node.name, selected: selectedSecondaryCategoryID == node.id)
                        }
                    }
                }
            }
            if let node = selectedCategoryNode, !node.children.isEmpty {
                subFilterMenuPill(
                    title: selectedTertiaryCategory?.name ?? "三级类目",
                    active: !selectedTertiaryCategoryID.isEmpty
                ) {
                    Button {
                        selectedTertiaryCategoryID = ""
                    } label: {
                        menuOptionLabel("全部\(node.name)", selected: selectedTertiaryCategoryID.isEmpty)
                    }
                    ForEach(node.children) { child in
                        Button {
                            selectedTertiaryCategoryID = child.id
                        } label: {
                            menuOptionLabel(child.name, selected: selectedTertiaryCategoryID == child.id)
                        }
                    }
                }
            }
            subFilterTogglePill(title: "缺失类目", active: missingFilter == .category) {
                if missingFilter == .category {
                    missingFilter = .none
                } else {
                    clearCategoryFilter()
                    missingFilter = .category
                }
            }

        case .publisher:
            subFilterMenuPill(
                title: selectedPublisher.isEmpty ? "选择出版社" : selectedPublisher,
                active: !selectedPublisher.isEmpty
            ) {
                Button {
                    selectedPublisher = ""
                    missingFilter = .none
                } label: {
                    menuOptionLabel("全部出版社", selected: selectedPublisher.isEmpty && missingFilter != .publisher)
                }
                ForEach(publisherOptions) { option in
                    Button {
                        missingFilter = .none
                        selectedPublisher = option.name
                    } label: {
                        menuOptionLabel("\(option.name)（\(option.count)）", selected: selectedPublisher == option.name)
                    }
                }
            }
            subFilterTogglePill(title: "缺失出版社", active: missingFilter == .publisher) {
                if missingFilter == .publisher {
                    missingFilter = .none
                } else {
                    selectedPublisher = ""
                    missingFilter = .publisher
                }
            }

        case .status:
            ForEach(ReadingStatus.allCases) { status in
                subFilterTogglePill(title: status.rawValue, active: selectedReadingStatus == status) {
                    selectedReadingStatus = selectedReadingStatus == status ? nil : status
                }
            }

        default:
            EmptyView()
        }
    }

    private func subFilterMenuPill<Content: View>(
        title: String,
        active: Bool,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Menu(content: content) {
            HStack(spacing: 4) {
                Text(title)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
            }
            .font(.subheadline.weight(active ? .semibold : .medium))
            .padding(.horizontal, 11)
            .frame(height: 32)
            .foregroundStyle(active ? LibraryStyle.accent : .primary)
            .background(active ? LibraryStyle.accent.opacity(0.13) : LibraryStyle.card, in: Capsule())
            .overlay {
                Capsule().strokeBorder(active ? LibraryStyle.accent.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: active ? 0.8 : 0.5)
            }
        }
        .buttonStyle(.plain)
    }

    private func subFilterTogglePill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                action()
            }
        } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .medium))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 11)
                .frame(height: 32)
                .foregroundStyle(active ? LibraryStyle.accent : .primary)
                .background(active ? LibraryStyle.accent.opacity(0.13) : LibraryStyle.card, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(active ? LibraryStyle.accent.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: active ? 0.8 : 0.5)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var availableSortOptions: [BookSortOption] {
        if isShowingAuthorDirectory || (groupOption == .country && missingFilter != .country && selectedCountry.isEmpty) {
            return [.initial, .workCount]
        }
        return [.titleAsc, .titleDesc]
    }

    private func syncSortOption() {
        let options = availableSortOptions
        if !options.contains(sortOption) {
            sortOption = options.first ?? .titleAsc
        }
    }

    private var sortMenuButton: some View {
        Menu {
            Picker("排序", selection: $sortOption) {
                ForEach(availableSortOptions) { Text($0.title).tag($0) }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .font(.caption.weight(.semibold))
                .frame(width: 32, height: 32)
                .foregroundStyle(.primary)
                .background(LibraryStyle.card, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                }
        }
        .accessibilityLabel("排序")
    }

    @ViewBuilder
    private func menuOptionLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func selectFilterDimension(_ option: BookGroupOption) {
        clearSubFilters()
        groupOption = option
    }

    private func clearSubFilters() {
        missingFilter = .none
        clearCategoryFilter()
        selectedCountry = ""
        selectedPublisher = ""
        selectedReadingStatus = nil
        selectedAuthorCountry = ""
        selectedAuthorEra = ""
        selectedAuthorInitial = ""
    }

    private func resetAllFilters() {
        clearSubFilters()
        groupOption = .none
    }

    private var selectedCategoryGroup: CategoryDirectoryGroup? {
        categoryDirectory.first { $0.id == selectedMajorCategoryID }
    }

    private var selectedCategoryNode: CategoryDirectoryNode? {
        selectedCategoryGroup?.nodes.first { $0.id == selectedSecondaryCategoryID }
    }

    private var selectedMajorCategory: BookCategoryDimension? { vm.categoryDimensions.first { $0.id == selectedMajorCategoryID } }
    private var selectedSecondaryCategory: BookCategoryDimension? { vm.categoryDimensions.first { $0.id == selectedSecondaryCategoryID } }
    private var selectedTertiaryCategory: BookCategoryDimension? { vm.categoryDimensions.first { $0.id == selectedTertiaryCategoryID } }

    private func clearCategoryFilter() {
        selectedMajorCategoryID = ""
        selectedSecondaryCategoryID = ""
        selectedTertiaryCategoryID = ""
    }

    private var selectionActions: some View {
        HStack {
            Button(selection.count == vm.items.count ? "取消全选" : "全选") {
                selection = selection.count == vm.items.count ? [] : Set(vm.items.compactMap(\.id))
            }
            Text("已选 \(selection.count)").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("添加标签") { tagInput = ""; showTags = true }.disabled(selection.isEmpty)
            Menu("阅读状态") {
                ForEach(ReadingStatus.allCases) { status in
                    Button(status.rawValue) { vm.updateSelection(selection, status: status) }
                }
            }.disabled(selection.isEmpty)
            Button("取消收藏", role: .destructive) { confirmRemoval = true }.disabled(selection.isEmpty)
        }
        .font(.subheadline).padding().background(.regularMaterial)
    }

    @ViewBuilder private var authorRows: some View {
        let entries = sortedAuthorEntries
        if entries.isEmpty {
            Section {
                LibraryEmptyState(title: "没有符合筛选条件的藏书", message: "试试调整筛选条件，或点击清除查看全部藏书。", symbol: "person.crop.rectangle")
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
            } header: {
                libraryHeaderControls
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
            }
        } else {
            ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                Section {
                    ForEach(entry.books) { book in
                        bookRowButton(book)
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 12) {
                        if index == 0 {
                            libraryHeaderControls
                        }
                        Button {
                            selectedAuthor = entry.author
                        } label: {
                            HStack(spacing: 6) {
                                Text(entry.author.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                let meta = [entry.author.country, entry.author.era]
                                    .filter { !$0.isEmpty }
                                    .joined(separator: " · ")
                                if !meta.isEmpty {
                                    Text(meta)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(LibraryStyle.accent)
                                Spacer(minLength: 4)
                                Text("\(entry.books.count) 本")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("查看作者 \(entry.author.name) 详情")
                    }
                    .textCase(nil)
                    .listRowInsets(EdgeInsets(top: index == 0 ? 0 : 8, leading: 0, bottom: 6, trailing: 0))
                }
            }
        }
    }

    private var sortedAuthorEntries: [AuthorLibraryEntry] {
        let hasFilter = !selectedAuthorCountry.isEmpty || !selectedAuthorEra.isEmpty || !selectedAuthorInitial.isEmpty
        let filtered: [AuthorLibraryEntry]
        if hasFilter {
            filtered = vm.authorEntries.filter { entry in
                !entry.books.isEmpty
                    && (selectedAuthorCountry.isEmpty || entry.author.country == selectedAuthorCountry)
                    && (selectedAuthorEra.isEmpty || entry.author.era == selectedAuthorEra)
                    && (selectedAuthorInitial.isEmpty || entry.initial == selectedAuthorInitial)
            }
        } else {
            filtered = vm.authorEntries.filter { !$0.books.isEmpty }
        }
        guard sortOption == .workCount else { return filtered }
        return filtered.sorted { lhs, rhs in
            let leftCount = lhs.books.count
            let rightCount = rhs.books.count
            if leftCount != rightCount { return leftCount > rightCount }
            return lhs.sortKey < rhs.sortKey
        }
    }

    private var authorCountryOptions: [String] { vm.authorCountryOptions }
    private var authorEraOptions: [String] { vm.authorEraOptions }
    private var authorInitialOptions: [String] { vm.authorInitialOptions }

    private var groupedBooks: [BookSection] {
        let filtered = vm.items.filter { book in
            switch missingFilter {
            case .none: break
            case .author:
                if !book.authorNames.isEmpty && book.authorNames.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { return false }
            case .country:
                if !bookCountry(book).isEmpty { return false }
            case .category:
                if !book.categories.isEmpty { return false }
            case .publisher:
                if !book.publisher.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            }
            switch groupOption {
            case .tags:
                if !selectedMajorCategoryID.isEmpty,
                   !book.categories.contains(where: { $0.majorID == selectedMajorCategoryID }) {
                    return false
                }
                if !selectedSecondaryCategoryID.isEmpty,
                   !book.categories.contains(where: { $0.majorID == selectedMajorCategoryID && $0.secondaryID == selectedSecondaryCategoryID }) {
                    return false
                }
                guard !selectedTertiaryCategoryID.isEmpty else { return true }
                return book.categories.contains {
                    $0.majorID == selectedMajorCategoryID && $0.secondaryID == selectedSecondaryCategoryID && $0.tertiaryID == selectedTertiaryCategoryID
                }
            case .country:
                return selectedCountry.isEmpty || bookCountry(book) == selectedCountry
            case .publisher:
                return selectedPublisher.isEmpty || book.publisher == selectedPublisher
            case .status:
                return selectedReadingStatus == nil || book.readingStatus == selectedReadingStatus
            default:
                return true
            }
        }
        let sorted = vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? filtered.sorted {
            let ascending = $0.title.localizedStandardCompare($1.title) == .orderedAscending
            return sortOption == .titleAsc ? ascending : $0.title.localizedStandardCompare($1.title) == .orderedDescending
        }
        : filtered
        if missingFilter != .none {
            return [BookSection(title: missingFilter.title, items: sorted)]
        }
        let key: (Book) -> String
        switch groupOption {
        case .none: return [BookSection(title: "全部藏书", items: sorted)]
        case .author: key = { $0.author.isEmpty ? "未知作者" : $0.author }
        case .title: key = { $0.title.isEmpty ? "未知书名" : $0.title }
        case .country:
            if !selectedCountry.isEmpty { return [BookSection(title: selectedCountry, items: sorted)] }
            key = { bookCountry($0).isEmpty ? "未知国别" : bookCountry($0) }
        case .tags:
            let path = [selectedMajorCategory?.name, selectedSecondaryCategory?.name, selectedTertiaryCategory?.name].compactMap { $0 }
            return [BookSection(title: path.isEmpty ? "全部类目" : path.joined(separator: " > "), items: sorted)]
        case .status:
            if let selectedReadingStatus { return [BookSection(title: selectedReadingStatus.rawValue, items: sorted)] }
            key = { $0.readingStatus.rawValue }
        case .publisher:
            if !selectedPublisher.isEmpty { return [BookSection(title: selectedPublisher, items: sorted)] }
            key = { $0.publisher.isEmpty ? "未知出版社" : $0.publisher }
        }
        let grouped = Dictionary(grouping: sorted, by: key)
        return grouped.keys.sorted {
            if groupOption == .country && sortOption == .workCount {
                let leftCount = grouped[$0]?.count ?? 0
                let rightCount = grouped[$1]?.count ?? 0
                if leftCount != rightCount { return leftCount > rightCount }
            }
            return alphabeticalKey($0) < alphabeticalKey($1)
        }
            .map { BookSection(title: $0, items: grouped[$0] ?? []) }
    }

    private func alphabeticalKey(_ value: String) -> String {
        AlphabeticalSortKey.key(for: value)
    }

    private func bookCountry(_ book: Book) -> String {
        book.authorNames.lazy.compactMap { vm.authorCountries[$0] }.first { !$0.isEmpty } ?? ""
    }

    private var countryOptions: [DirectoryOption] {
        vm.countryCounts.map { DirectoryOption(name: $0.key, count: $0.value) }
            .sorted { alphabeticalKey($0.name) < alphabeticalKey($1.name) }
    }

    private var publisherOptions: [DirectoryOption] {
        vm.publisherCounts.map { DirectoryOption(name: $0.key, count: $0.value) }
            .sorted { alphabeticalKey($0.name) < alphabeticalKey($1.name) }
    }

    private var categoryDirectory: [CategoryDirectoryGroup] {
        vm.categoryDimensions.filter { $0.level == 1 }.map { major in
            let nodes = vm.categoryDimensions.filter { $0.level == 2 && $0.parentID == major.id }.map { secondary in
                CategoryDirectoryNode(
                    id: secondary.id,
                    name: secondary.name,
                    children: vm.categoryDimensions.filter { $0.level == 3 && $0.parentID == secondary.id }
                        .map { CategoryDirectoryLeaf(id: $0.id, name: $0.name) }
                        .sorted { alphabeticalKey($0.name) < alphabeticalKey($1.name) }
                )
            }.sorted { alphabeticalKey($0.name) < alphabeticalKey($1.name) }
            return CategoryDirectoryGroup(id: major.id, name: major.name, nodes: nodes)
        }
    }

}

struct BookLibraryRow: View {
    let book: Book
    var categoryDimensionMap: [String: BookCategoryDimension]? = nil
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            CachedCoverImageView(urlString: book.coverImageURL, title: book.title, author: book.author, width: 62, height: 88)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(book.title).font(.system(.headline, design: .serif)).foregroundStyle(.primary).lineLimit(2)
                    if book.readingStatus != .unread {
                        Text(book.readingStatus.rawValue)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(LibraryStyle.accent)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(LibraryStyle.accent.opacity(0.12), in: Capsule())
                            .fixedSize()
                    }
                }
                Text(book.author.isEmpty ? "作者待补充" : book.author)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                if !book.publisher.isEmpty { Text(book.publisher).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if let category = book.primaryCategory {
                    let lookup = categoryDimensionMap ?? Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchCategoryDimensions().map { ($0.id, $0) })
                    Text(category.displayName(using: lookup))
                        .font(.caption).foregroundStyle(LibraryStyle.accent).lineLimit(1)
                }
                if !book.translator.isEmpty {
                    Text("译者：" + book.translator).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }
}

struct BookEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var initialBook: Book
    @ObservedObject var vm: BooksViewModel
    @State private var showError = false

    var body: some View {
        NavigationStack {
            BookEditorView(
                book: $initialBook,
                availablePeople: vm.people,
                availablePublishers: vm.publishers,
                categoryDimensions: vm.categoryDimensions
            ) { value in
                if vm.save(value) { dismiss() } else { showError = true }
            }
        }
        .alert("未能保存", isPresented: $showError) { Button("好", role: .cancel) {} } message: { Text(vm.lastError) }
    }
}

private struct BookDetailView: View {
    @Environment(\.dismiss) private var dismiss
    let book: Book
    let edit: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    if !book.summary.isEmpty {
                        detailSection("内容简介") { Text(book.summary).font(.body).foregroundStyle(.secondary) }
                    }
                    if let author = primaryAuthor, !author.biography.isEmpty {
                        detailSection("作者简介") { Text(author.biography).font(.body).foregroundStyle(.secondary) }
                    }
                    detailSection("书籍信息") {
                        detailRows([
                            ("作者", book.author),
                            ("译者", book.translator),
                            ("出版社", book.publisher),
                            ("出版日期", book.publicationDate.isEmpty ? book.publishDate : book.publicationDate),
                            ("定价", book.price),
                            ("页数", book.pageCount),
                            ("ISBN", book.isbn),
                            ("类目", categoryDisplayText(for: book))
                        ])
                    }
                }
            }
            .background(LibraryStyle.background)
            .navigationTitle("书籍详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("编辑") { edit() } }
            }
        }
    }

    private func categoryDisplayText(for book: Book) -> String {
        guard !book.categories.isEmpty else { return "未设置" }
        let dimensions = Dictionary(uniqueKeysWithValues: DatabaseManager.shared.fetchCategoryDimensions().map { ($0.id, $0) })
        return book.categories.map { ($0.isPrimary ? "主类目：" : "") + $0.displayName(using: dimensions) }.joined(separator: "\n")
    }

    private var primaryAuthor: Author? {
        let name = book.authorNames.first ?? ""
        return DatabaseManager.shared.fetchAuthors().first { $0.name == name || $0.originalName == name }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            CachedCoverImageView(urlString: book.coverImageURL, title: book.title, author: book.author, width: 112, height: 160)
            VStack(alignment: .leading, spacing: 8) {
                Text(book.title).font(.title3.weight(.semibold))
                if !book.author.isEmpty { Text("作者：\(book.author)").foregroundStyle(.secondary) }
                if !book.publisher.isEmpty { Text("出版社：\(book.publisher)").foregroundStyle(.secondary) }
                if !book.price.isEmpty { Text("定价：\(book.price)").foregroundStyle(.secondary) }
                if !book.isbn.isEmpty { Text("ISBN：\(book.isbn)").foregroundStyle(.secondary) }
                Text(book.readingStatus.rawValue).font(.subheadline.weight(.medium)).foregroundStyle(LibraryStyle.accent)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LibraryStyle.accent.opacity(0.12))
    }

    private func detailSection<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline)
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.systemBackground))
        .overlay(alignment: .bottom) { Divider() }
    }

    private func detailRows(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if !row.1.isEmpty {
                    HStack(alignment: .top) {
                        Text(row.0).foregroundStyle(.secondary)
                        Spacer(minLength: 16)
                        Text(row.1).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

struct BookEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var book: Book
    var notice: String? = nil
    var isImportConfirmation = false
    var availablePeople: [Author] = DatabaseManager.shared.fetchAuthors()
    var availablePublishers: [String] = Array(Set(DatabaseManager.shared.fetchBooks().map(\.publisher).filter { !$0.isEmpty }))
        .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    var categoryDimensions: [BookCategoryDimension] = DatabaseManager.shared.fetchCategoryDimensions()
    let onSave: (Book) -> Void
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showingNetworkCover = false
    @State private var showingMetadataSearch = false
    @StateObject private var metadataSearchVM = BooksViewModel()
    @State private var showIntroFullscreen = false
    @State private var publicationExpanded = false

    var body: some View {
        Form {
            if let notice {
                Section {
                    Label(notice, systemImage: "info.circle").font(.subheadline).foregroundStyle(LibraryStyle.accent)
                }
            }
            Section {
                HStack(alignment: .center, spacing: 20) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        CachedCoverImageView(urlString: book.coverImageURL, title: book.title, author: book.author, width: 88, height: 124)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill")
                                    .font(.caption).foregroundStyle(.white)
                                    .padding(7).background(LibraryStyle.accent, in: Circle())
                                    .padding(5)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("更换图书封面")
                    VStack(alignment: .leading, spacing: 12) {
                        Text("图书封面").font(.subheadline.weight(.semibold))
                        Text("使用识别封面，或从相册选择")
                            .font(.caption).foregroundStyle(.secondary)
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            HStack(spacing: 6) {
                                Text(book.coverImageURL.isEmpty ? "添加封面" : "更换封面")
                                Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                            }.font(.subheadline.weight(.medium))
                        }.buttonStyle(.plain).foregroundStyle(LibraryStyle.accent)
                        Button { showingNetworkCover = true } label: {
                            Label("网络查找封面", systemImage: "network")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(LibraryStyle.accent)
                        .disabled(book.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && BookISBN.normalize(book.isbn) == nil)
                        Button {
                            showingMetadataSearch = true
                        } label: {
                            Label("搜索并补全资料", systemImage: "magnifyingglass")
                                .font(.subheadline.weight(.medium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(LibraryStyle.accent)
                        .disabled(BookISBN.normalize(book.isbn) == nil && book.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    Spacer(minLength: 0)
                    if !book.coverImageURL.isEmpty {
                        Menu {
                            Button("移除封面", role: .destructive) { book.coverImageURL = "" }
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 32, height: 44)
                                .foregroundStyle(.secondary)
                        }.accessibilityLabel("封面选项")
                    }
                }
                .padding(.vertical, 8)
            }
            Section("书籍信息") {
                field("书名", text: $book.title, prompt: "必填")
                ContributorListEditor(
                    title: "作者",
                    text: $book.author,
                    availablePeople: availablePeople
                )
                ContributorListEditor(
                    title: "译者",
                    text: $book.translator,
                    availablePeople: availablePeople
                )
            }
            Section("分类") {
                CategoryTreeEditor(
                    categories: $book.categories,
                    dimensions: categoryDimensions
                )
            }
            Section {
                field("ISBN", text: $book.isbn, prompt: "可稍后补充")
                PublisherEditor(value: $book.publisher, publishers: availablePublishers)
                DisclosureGroup("更多出版信息", isExpanded: $publicationExpanded) {
                    field("定价", text: $book.price)
                    field("页数", text: $book.pageCount)
                    field("出版时间", text: $book.publishDate)
                    field("出版日期", text: $book.publicationDate)
                    field("详情链接", text: $book.detailURL)
                    if isImportConfirmation { field("封面链接", text: $book.coverImageURL) }
                }
            } header: { Text("出版资料") }
            Section("阅读状态") {
                Picker("阅读状态", selection: $book.readingStatus) {
                    ForEach(ReadingStatus.allCases) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                }
            }
            Section("内容简介") {
                Button { showIntroFullscreen = true } label: { Label("全屏阅读简介", systemImage: "arrow.up.left.and.arrow.down.right") }
                TextField("记录这本书的内容……", text: $book.summary, axis: .vertical).lineLimit(4...10)
            }
        }
        .scrollContentBackground(.hidden)
        .background(LibraryStyle.background)
        .navigationTitle(isImportConfirmation ? "确认图书资料" : book.id == nil ? "添加书籍" : "书籍资料")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if isImportConfirmation { publicationExpanded = true }
        }
        .fullScreenCover(isPresented: $showIntroFullscreen) { IntroFullscreenView(summary: book.summary) }
        .sheet(isPresented: $showingNetworkCover) {
            NetworkCoverPicker(book: book) { url in
                book.coverImageURL = url
                showingNetworkCover = false
            }
        }
        .sheet(isPresented: $showingMetadataSearch) {
            NavigationStack {
                BookImportView(vm: metadataSearchVM, initialKeyword: BookISBN.normalize(book.isbn) ?? book.title) { selected in
                    mergeMissingMetadata(from: selected)
                    showingMetadataSearch = false
                }
            }
        }
        .task(id: selectedPhoto?.itemIdentifier) {
            guard let selectedPhoto else { return }
            if let path = await savePickedPhotoToLocalPath(selectedPhoto) { book.coverImageURL = path }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(isImportConfirmation ? "确认加入" : "保存") {
                    onSave(book)
                }
                .fontWeight(.semibold)
                    .disabled(book.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, prompt: String = "选填") -> some View {
        LabeledContent {
            TextField(prompt, text: text, axis: .vertical).multilineTextAlignment(.trailing)
        } label: { Text(label).foregroundStyle(.secondary) }
    }

    private func mergeMissingMetadata(from remoteBook: Book) {
        func fill(_ current: inout String, _ incoming: String) {
            guard current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            current = incoming
        }
        fill(&book.coverImageURL, remoteBook.coverImageURL)
        fill(&book.author, remoteBook.author)
        fill(&book.translator, remoteBook.translator)
        fill(&book.publisher, remoteBook.publisher)
        fill(&book.summary, remoteBook.summary)
        fill(&book.price, remoteBook.price)
        fill(&book.pageCount, remoteBook.pageCount)
        fill(&book.publishDate, remoteBook.publishDate)
        fill(&book.publicationDate, remoteBook.publicationDate)
        fill(&book.detailURL, remoteBook.detailURL)
    }

    private func savePickedPhotoToLocalPath(_ item: PhotosPickerItem) async -> String? {
        guard let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty else { return nil }
        guard let image = UIImage(data: data),
              let jpegData = image.jpegData(compressionQuality: 0.9) else { return nil }

        let fm = FileManager.default
        guard let doc = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        let folder = doc.appendingPathComponent("BookCovers", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)

        let name = "cover_\(UUID().uuidString).jpg"
        let fileURL = folder.appendingPathComponent(name)
        do {
            try jpegData.write(to: fileURL, options: .atomic)
            return fileURL.path
        } catch {
            return nil
        }
    }
}

private struct CategoryTreeEditor: View {
    @Binding var categories: [BookCategoryAssignment]
    let dimensions: [BookCategoryDimension]
    @State private var showingPicker = false

    var body: some View {
        Button { showingPicker = true } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text("类目").foregroundStyle(.secondary)
                    Text(categories.isEmpty ? "未设置" : "已设置 \(categories.count) 个类目").foregroundStyle(.primary)
                    ForEach(categories.prefix(3)) { category in
                        Text((category.isPrimary ? "主类目 · " : "") + category.displayName(using: dimensionLookup))
                            .font(.caption).foregroundStyle(LibraryStyle.accent).lineLimit(1)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showingPicker) {
            CategoryTreePicker(
                categories: $categories,
                dimensions: dimensions
            )
        }
    }

    private var dimensionLookup: [String: BookCategoryDimension] {
        Dictionary(uniqueKeysWithValues: dimensions.map { ($0.id, $0) })
    }
}

private struct CategoryTreePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var categories: [BookCategoryAssignment]
    let dimensions: [BookCategoryDimension]
    @State private var query = ""
    @State private var newTertiary = ""

    var body: some View {
        NavigationStack {
            List {
                if !categories.isEmpty {
                    Section("已选类目") {
                        ForEach(categories) { category in
                            HStack {
                                Button { makePrimary(category) } label: {
                                    Image(systemName: category.isPrimary ? "star.fill" : "star")
                                        .foregroundStyle(category.isPrimary ? LibraryStyle.accent : .secondary)
                                }.buttonStyle(.plain).accessibilityLabel("设为主类目")
                                Text(category.displayName(using: dimensionLookup))
                                Spacer()
                                Button(role: .destructive) { remove(category) } label: { Image(systemName: "trash") }
                                    .buttonStyle(.plain).accessibilityLabel("移除类目")
                            }
                        }
                    }
                }
                Section("添加类目") {
                    ForEach(dimensions.filter { $0.level == 1 }) { major in
                        majorSection(major)
                    }
                }
            }
            .searchable(text: $query, prompt: "搜索一级、二级或三级类目")
            .navigationTitle("选择类目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }

    private func nodesFor(_ majorID: String) -> [CategoryDirectoryNode] {
        let majorName = dimensionLookup[majorID]?.name ?? ""
        return dimensions.filter { $0.parentID == majorID && $0.level == 2 }.map { secondary in
            CategoryDirectoryNode(id: secondary.id, name: secondary.name, children: dimensions.filter { $0.parentID == secondary.id && $0.level == 3 }.map { CategoryDirectoryLeaf(id: $0.id, name: $0.name) }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        }.filter { query.isEmpty || SearchNormalizer.fuzzyMatch(query, candidate: majorName + " " + $0.name + " " + $0.children.map(\.name).joined(separator: " ")) }
    }

    @ViewBuilder
    private func majorSection(_ major: BookCategoryDimension) -> some View {
        DisclosureGroup {
            ForEach(nodesFor(major.id)) { node in
                secondarySection(majorID: major.id, node: node)
            }
        } label: {
            Text(major.name).foregroundStyle(Color.primary)
        }
    }

    @ViewBuilder
    private func secondarySection(majorID: String, node: CategoryDirectoryNode) -> some View {
        if node.children.isEmpty {
            Button { toggle(majorID: majorID, secondaryID: node.id, tertiaryID: "") } label: {
                selectionRow(node.name, selected: contains(majorID, node.id, ""))
            }
        } else {
            DisclosureGroup {
                ForEach(node.children) { child in
                    Button { toggle(majorID: majorID, secondaryID: node.id, tertiaryID: child.id) } label: {
                        selectionRow(child.name, selected: contains(majorID, node.id, child.id))
                    }
                }
            } label: {
                Text(node.name).foregroundStyle(Color.primary)
            }
        }
    }

    private func selectionRow(_ title: String, selected: Bool) -> some View {
        HStack {
            Text(title).foregroundStyle(.primary)
            Spacer()
            if selected { Image(systemName: "checkmark").foregroundStyle(LibraryStyle.accent) }
        }
        .contentShape(Rectangle())
    }

    private func contains(_ majorID: String, _ secondaryID: String, _ tertiaryID: String) -> Bool {
        categories.contains { $0.majorID == majorID && $0.secondaryID == secondaryID && $0.tertiaryID == tertiaryID }
    }
    private func toggle(majorID: String, secondaryID: String, tertiaryID: String) {
        let value = BookCategoryAssignment(majorID: majorID, secondaryID: secondaryID, tertiaryID: tertiaryID)
        if let index = categories.firstIndex(where: { $0.id == value.id }) { categories.remove(at: index) }
        else { categories.append(BookCategoryAssignment(majorID: majorID, secondaryID: secondaryID, tertiaryID: tertiaryID, isPrimary: categories.isEmpty)) }
        categories = BookCategoryAssignment.normalized(categories)
    }

    private var dimensionLookup: [String: BookCategoryDimension] {
        Dictionary(uniqueKeysWithValues: dimensions.map { ($0.id, $0) })
    }
    private func makePrimary(_ category: BookCategoryAssignment) {
        for index in categories.indices { categories[index].isPrimary = categories[index].id == category.id }
    }
    private func remove(_ category: BookCategoryAssignment) {
        categories.removeAll { $0.id == category.id }
        categories = BookCategoryAssignment.normalized(categories)
    }
}

private struct TagFlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: positions(in: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = positions(in: bounds.width, subviews: subviews)
        for (index, point) in result.points.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                proposal: .unspecified
            )
        }
    }

    private func positions(in width: CGFloat, subviews: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var points: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
            }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        return (points, subviews.isEmpty ? 0 : y + lineHeight)
    }
}

private struct IntroFullscreenView: View {
    @Environment(\.dismiss) private var dismiss
    let summary: String

    var body: some View {
        NavigationStack {
            IntroContentPage(text: summary)
            .navigationTitle("简介全屏浏览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

private struct IntroContentPage: View {
    let text: String

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                Text(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "暂无内容" : text)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .frame(minHeight: geo.size.height * 0.65, alignment: .top)
            }
        }
    }
}

private struct BookImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: BooksViewModel
    @State private var keyword = ""
    @State private var searching = false
    @State private var selectedDetail: BookDetailState?
    @State private var loadingDetailID: UUID?
    @State private var task: Task<Void, Never>?
    @State private var manualBook: Book?
    var initialKeyword: String = ""
    var onComplete: ((Book) -> Void)? = nil

    var body: some View {
        List {
            Section {
                Text("输入书名、作者或 ISBN，查找图书资料。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("书名、作者或 ISBN", text: $keyword)
                        .submitLabel(.search).onSubmit { search() }
                        .autocorrectionDisabled()
                }
                Button(action: search) {
                    HStack {
                        Spacer()
                        if searching { ProgressView().padding(.trailing, 6) }
                        Text(searching ? "正在查找图书…" : "搜索图书").fontWeight(.semibold)
                        Spacer()
                    }.padding(.vertical, 6)
                }
                .disabled(searching || loadingDetailID != nil || keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } footer: { Text("数据来源：豆瓣读书。") }
            if !vm.lastError.isEmpty {
                Section {
                    Label(vm.lastError, systemImage: "info.circle").font(.subheadline).foregroundStyle(.secondary)
                    Button("改为手动导入") { manualBook = .empty(isbn: BookISBN.normalize(keyword) ?? "") }
                }
            }
            if !vm.importCandidates.isEmpty {
                Section("已加载 \(vm.importCandidates.count) 本图书") {
                    ForEach(vm.importCandidates) { candidate in
                        Button {
                            guard loadingDetailID == nil else { return }
                            loadingDetailID = candidate.id
                            task = Task {
                                defer { loadingDetailID = nil }
                                if let detail = await vm.loadImportCandidateDetail(candidate), !Task.isCancelled {
                                    selectedDetail = BookDetailState(book: detail)
                                }
                            }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                BookLibraryRow(book: candidate.book)
                                HStack {
                                    if loadingDetailID == candidate.id { ProgressView().controlSize(.small) }
                                    Text("豆瓣读书")
                                    if !candidate.book.publisher.isEmpty { Text("· " + candidate.book.publisher).lineLimit(1) }
                                }.font(.caption).foregroundStyle(.secondary)
                            }.padding(.bottom, 6)
                        }
                        .buttonStyle(.plain)
                        .disabled(loadingDetailID != nil || vm.isSearchingImport)
                    }
                    if vm.hasMoreImportResults {
                        Button {
                            task = Task { await vm.loadMoreImportResults() }
                        } label: {
                            HStack {
                                Spacer()
                                if vm.isSearchingImport { ProgressView() }
                                Text(vm.isSearchingImport ? "正在加载…" : "加载更多")
                                Spacer()
                            }
                        }
                        .disabled(vm.isSearchingImport || searching || loadingDetailID != nil)
                    } else {
                        Text("已加载全部结果").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden).background(LibraryStyle.background)
        .navigationTitle("搜索导入").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
        .onAppear {
            vm.resetImportSearch()
            if keyword.isEmpty { keyword = initialKeyword }
            if !initialKeyword.isEmpty { search() }
        }
        .onDisappear { task?.cancel() }
        .sheet(item: $selectedDetail) { state in
            NavigationStack {
                BookImportDetailView(book: state.book) { detail in
                    if let onComplete {
                        onComplete(detail)
                        dismiss()
                        return true
                    }
                    let saved = vm.save(detail)
                    if saved { dismiss() }
                    return saved
                }
            }
        }
        .sheet(item: $manualBook) { book in BookEditorSheet(initialBook: book, vm: vm) }
    }

    private func search() {
        guard !searching, !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        searching = true
        task?.cancel()
        vm.resetImportSearch()
        let query = keyword
        task = Task {
            defer { searching = false }
            if let isbn = BookISBN.normalize(query) {
                // ISBN search previews details; scan import is the automatic path.
                do {
                    let book = try await RemoteSearchService().searchBook(byISBN: isbn)
                    if let book, !Task.isCancelled {
                        selectedDetail = BookDetailState(book: book)
                    } else if !Task.isCancelled {
                        vm.lastError = "没有找到这个 ISBN，可以换个关键词或手动录入。"
                    }
                } catch where !Task.isCancelled {
                    vm.lastError = "没有找到这个 ISBN，可以换个关键词或手动录入。"
                } catch {
                }
            } else {
                await vm.searchFuzzyImport(query)
            }
        }
    }
}

private struct BookDetailState: Identifiable {
    let id = UUID()
    let book: Book
}

private struct BookScanImportView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var vm: BooksViewModel
    @State private var stage = Stage.scanning
    @State private var isbn = ""
    @State private var draft = Book.empty()
    @State private var message = ""
    @State private var saveError = false
    private enum Stage { case scanning, searching, manual }

    var body: some View {
        NavigationStack {
            Group {
                switch stage {
                case .scanning:
                    VStack(spacing: 20) {
                        CodeScannerView { value in
                            guard stage == .scanning else { return }
                            guard let normalized = BookISBN.normalize(value) else {
                                message = "这不是有效的 ISBN，请对准以 978 或 979 开头的图书条码。"
                                return
                            }
                            isbn = normalized
                            stage = .searching
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 28))
                        .overlay(alignment: .center) {
                            RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.8), lineWidth: 2)
                                .frame(maxWidth: 270, maxHeight: 130).padding(24).allowsHitTesting(false)
                        }
                        VStack(spacing: 10) {
                            Text("对准书籍背面的 ISBN 条码").font(.headline)
                            Text(message.isEmpty ? "识别后自动联网查询，并加入你的书房。" : message)
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button("手动输入 ISBN") { draft = .empty(); stage = .manual }
                                .buttonStyle(.bordered).padding(.top, 8)
                        }
                        .padding(.bottom, 20)
                    }
                    .padding(20)
                case .searching:
                    VStack(spacing: 20) {
                        ProgressView().controlSize(.large)
                        Text("正在查找这本书").font(.system(.title2, design: .serif, weight: .semibold))
                        Text("ISBN \(isbn)").font(.subheadline.monospaced()).foregroundStyle(.secondary)
                        Text("查到后自动加入书房；没有结果时，可继续手动填写。")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }.padding(32).frame(maxWidth: .infinity, maxHeight: .infinity)
                case .manual:
                    BookEditorView(book: $draft, notice: message) { book in
                        if vm.save(book) { dismiss() } else { saveError = true }
                    }
                }
            }
            .background(LibraryStyle.background)
            .navigationTitle(stage == .manual ? "手动补充" : "扫码导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if stage != .manual {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                }
            }
            .task(id: isbn) {
                guard !isbn.isEmpty, stage == .searching else { return }
                let imported = await vm.importByISBN(isbn)
                guard !Task.isCancelled else { return }
                if imported { dismiss() }
                else {
                    draft = .empty(isbn: isbn)
                    message = vm.lastError + " 已保留识别到的 ISBN。"
                    stage = .manual
                }
            }
            .alert("未能保存", isPresented: $saveError) { Button("好", role: .cancel) {} } message: { Text(vm.lastError) }
        }
    }
}

private struct BookSection: Identifiable {
    var id: String { title }
    let title: String
    let items: [Book]
}

private struct DirectoryOption: Identifiable {
    var id: String { name }
    let name: String
    let count: Int
}

private enum MissingBookField: String, CaseIterable, Identifiable {
    case none, author, country, category, publisher

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: return "不限"
        case .author: return "缺失作者"
        case .country: return "缺失国别"
        case .category: return "缺失类目"
        case .publisher: return "缺失出版社"
        }
    }
}

private struct CategoryDirectoryGroup: Identifiable {
    let id: String
    let name: String
    let nodes: [CategoryDirectoryNode]
}

private struct CategoryDirectoryNode: Identifiable {
    let id: String
    let name: String
    let children: [CategoryDirectoryLeaf]
}

private struct CategoryDirectoryLeaf: Identifiable {
    let id: String
    let name: String
}

private enum BookSortOption: String, CaseIterable, Identifiable {
    case titleAsc
    case titleDesc
    case initial
    case workCount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .titleAsc: return "书名 A-Z"
        case .titleDesc: return "书名 Z-A"
        case .initial: return "按首字母"
        case .workCount: return "按关联作品数量"
        }
    }

    static func options(for group: BookGroupOption) -> [BookSortOption] {
        switch group {
        case .author, .country: return [.initial, .workCount]
        default: return [.titleAsc, .titleDesc]
        }
    }
}

private enum BookGroupOption: String, CaseIterable, Identifiable {
    case none
    case author
    case title
    case country
    case publisher
    case tags
    case status

    var shortTitle: String {
        switch self {
        case .none: return "书籍"
        case .author: return "作者"
        case .title: return "书名"
        case .country: return "国别"
        case .publisher: return "出版社"
        case .tags: return "类目"
        case .status: return "阅读状态"
        }
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "不分组"
        case .author: return "按作者分组"
        case .title: return "按书名分组"
        case .country: return "按作者国别分组"
        case .publisher: return "按出版社分组"
        case .tags: return "按类目分组"
        case .status: return "按阅读状态分组"
        }
    }
}

private struct BookImportDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @State var book: Book
    let onImport: (Book) -> Bool
    @State private var confirmationDraft: Book?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top, spacing: 20) {
                    CachedCoverImageView(urlString: book.coverImageURL, title: book.title, author: book.author, width: 100, height: 146)
                    VStack(alignment: .leading, spacing: 12) {
                        Text(book.title).font(.system(.title2, design: .serif, weight: .semibold))
                        Text(book.author).font(.headline)
                        Text(book.publisher).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    detailLine("ISBN", book.isbn)
                    detailLine("译者", book.translator)
                    detailLine("出版时间", book.publishDate)
                    detailLine("定价", book.price)
                    detailLine("页数", book.pageCount)
                }
                if !book.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("关于这本书").font(.headline)
                        Text(book.summary).lineSpacing(5).foregroundStyle(.secondary)
                    }
                }
                Button { confirmationDraft = book } label: {
                    Label("加入我的书房", systemImage: "plus").fontWeight(.semibold)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
            }.padding(24)
        }
        .background(LibraryStyle.background)
        .navigationTitle("图书详情").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $confirmationDraft) { draft in
            BookImportConfirmationSheet(book: draft, onImport: onImport)
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("返回") { dismiss() } } }
        .onAppear {
            let identities = book.authorNames.map(AuthorIdentity.parse)
            book.authorNames = identities.map(\.name)
        }
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value.isEmpty ? "—" : value).multilineTextAlignment(.trailing)
        }.font(.subheadline)
    }
}

private struct BookImportConfirmationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var book: Book
    let onImport: (Book) -> Bool
    @State private var showError = false

    var body: some View {
        NavigationStack {
            BookEditorView(book: $book, notice: "请核对导入与识别资料，所有字段均可修改。确认后加入书房。", isImportConfirmation: true) { value in
                if onImport(value) { dismiss() }
                else { showError = true }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .alert("未能加入书房", isPresented: $showError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("保存失败，请检查 ISBN 是否与已有书籍重复后重试。")
        }
    }
}

struct CachedCoverImageView: View {
    let urlString: String
    let title: String
    let author: String
    let width: CGFloat
    let height: CGFloat

    @StateObject private var loader = CachedCoverImageLoader()

    var body: some View {
        ZStack {
            placeholder
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .task(id: urlString) {
            await loader.load(urlString: urlString)
        }
        .accessibilityLabel(title.isEmpty ? "无封面" : "\(title)，\(author)")
    }

    private var placeholder: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(placeholderColor)
            VStack(alignment: .leading, spacing: max(3, height * 0.035)) {
                Text(title.isEmpty ? "未命名藏书" : title)
                    .font(.system(size: max(9, width * 0.16), weight: .semibold, design: .serif))
                    .lineLimit(width < 75 ? 3 : 5)
                Spacer(minLength: 0)
                Text(author.isEmpty ? "作者待补充" : author)
                    .font(.system(size: max(7, width * 0.105), weight: .medium))
                    .lineLimit(width < 75 ? 1 : 2)
                    .opacity(0.82)
            }
            .foregroundStyle(.white)
            .padding(max(7, width * 0.11))
        }
    }

    private var placeholderColor: Color {
        let palette: [Color] = [
            Color(red: 0.30, green: 0.43, blue: 0.36),
            Color(red: 0.49, green: 0.28, blue: 0.25),
            Color(red: 0.25, green: 0.38, blue: 0.49),
            Color(red: 0.43, green: 0.33, blue: 0.49),
            Color(red: 0.49, green: 0.40, blue: 0.22),
            Color(red: 0.27, green: 0.46, blue: 0.47)
        ]
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in (title + "|" + author).utf8 {
            hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
        return palette[Int(hash % UInt64(palette.count))]
    }
}

private struct NetworkCoverPicker: View {
    @Environment(\.dismiss) private var dismiss
    let book: Book
    let onSelect: (String) -> Void
    @State private var query: String
    @State private var results: [Book] = []
    @State private var isLoading = false
    @State private var message = ""
    @State private var task: Task<Void, Never>?

    init(book: Book, onSelect: @escaping (String) -> Void) {
        self.book = book
        self.onSelect = onSelect
        _query = State(initialValue: [book.title, book.author].filter { !$0.isEmpty }.joined(separator: " "))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        TextField("书名、作者或 ISBN", text: $query)
                            .submitLabel(.search)
                            .onSubmit(searchByKeyword)
                        Button(action: searchByKeyword) { Image(systemName: "magnifyingglass") }
                            .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                    }
                } footer: {
                    Text(BookISBN.normalize(book.isbn) == nil ? "使用书名和作者搜索豆瓣。" : "已优先使用 ISBN 在豆瓣检索；也可以修改关键词重新搜索。")
                }
                if isLoading {
                    HStack { Spacer(); ProgressView("正在查找封面…"); Spacer() }
                        .padding(.vertical, 24)
                } else if !message.isEmpty {
                    Text(message).foregroundStyle(.secondary)
                }
                ForEach(results) { candidate in
                    Button {
                        guard !candidate.coverImageURL.isEmpty else { return }
                        onSelect(candidate.coverImageURL)
                    } label: {
                        HStack(spacing: 16) {
                            CachedCoverImageView(
                                urlString: candidate.coverImageURL,
                                title: candidate.title,
                                author: candidate.author,
                                width: 62,
                                height: 88
                            )
                            VStack(alignment: .leading, spacing: 5) {
                                Text(candidate.title).font(.headline).foregroundStyle(.primary).lineLimit(2)
                                Text(candidate.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                Text(candidate.publisher).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "checkmark.circle").foregroundStyle(LibraryStyle.accent)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(candidate.coverImageURL.isEmpty)
                }
            }
            .navigationTitle("选择网络封面")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
            .task { await initialSearch() }
            .onDisappear { task?.cancel() }
        }
    }

    private func initialSearch() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let service = RemoteSearchService()
        if let isbn = BookISBN.normalize(book.isbn) {
            do {
                if let exact = try await service.searchBook(byISBN: isbn), !exact.coverImageURL.isEmpty {
                    results = [exact]
                    return
                }
            } catch {
                // Fall through to the title/author query.
            }
        }
        await search(query, service: service)
    }

    private func searchByKeyword() {
        task?.cancel()
        let value = query
        task = Task {
            isLoading = true
            defer { isLoading = false }
            await search(value, service: RemoteSearchService())
        }
    }

    private func search(_ value: String, service: RemoteSearchService) async {
        do {
            let page = try await service.searchBooksPage(query: value, cursor: nil)
            guard !Task.isCancelled else { return }
            results = page.candidates.map(\.book).filter { !$0.coverImageURL.isEmpty }
            message = results.isEmpty ? "没有找到可用封面，请更换关键词。" : ""
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            message = "封面检索失败：\(error.localizedDescription)"
        }
    }
}

private final class CoverNetworkMonitor {
    static let shared = CoverNetworkMonitor()
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "CollectionHub.CoverNetworkMonitor")
    private let lock = NSLock()
    private var connected = true

    var isConnected: Bool {
        lock.lock()
        defer { lock.unlock() }
        return connected
    }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self.connected = (path.status == .satisfied)
            self.lock.unlock()
        }
        monitor.start(queue: queue)
    }
}

private enum CoverImageStore {
    static let memoryCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 10
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()
}

@MainActor
private final class CachedCoverImageLoader: ObservableObject {
    @Published var image: UIImage?
    private var loadedKey: String = ""

    private let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    func load(urlString: String) async {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != loadedKey {
            image = nil
            loadedKey = trimmed
        }
        guard !trimmed.isEmpty else { return }

        if let cached = CoverImageStore.memoryCache.object(forKey: trimmed as NSString) {
            image = cached
            return
        }

        if let localImage = loadLocalImageIfPossible(from: trimmed) {
            CoverImageStore.memoryCache.setObject(localImage, forKey: trimmed as NSString)
            image = localImage
            return
        }

        if let local = cachedFileURL(for: trimmed),
           FileManager.default.fileExists(atPath: local.path),
           let data = try? Data(contentsOf: local),
           let diskImage = UIImage(data: data) {
            CoverImageStore.memoryCache.setObject(diskImage, forKey: trimmed as NSString)
            image = diskImage
            return
        }

        // Offline or non-HTTP URL: silently degrade to the typographic text cover.
        guard CoverNetworkMonitor.shared.isConnected,
              let remoteURL = URL(string: trimmed),
              let scheme = remoteURL.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return
        }

        purgeExpiredCacheIfNeeded()

        guard let data = await fetchRemoteImageData(url: remoteURL),
              !Task.isCancelled,
              loadedKey == trimmed,
              let fetchedImage = UIImage(data: data) else {
            return
        }

        CoverImageStore.memoryCache.setObject(fetchedImage, forKey: trimmed as NSString)
        self.image = fetchedImage
        if let local = cachedFileURL(for: trimmed) {
            try? FileManager.default.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: local, options: .atomic)
        }
    }

    private func cachedFileURL(for urlString: String) -> URL? {
        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let folder = cacheDir.appendingPathComponent("CollectionHubCoverCache", isDirectory: true)
        let hash = SHA256.hash(data: Data(urlString.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(hash).img")
    }

    private func purgeExpiredCacheIfNeeded() {
        let defaults = UserDefaults.standard
        let now = Date()
        let checkInterval: TimeInterval = 24 * 60 * 60
        let ttl: TimeInterval = 7 * 24 * 60 * 60
        let key = "CollectionHubCoverCacheLastCleanupAt"

        if let last = defaults.object(forKey: key) as? Date,
           now.timeIntervalSince(last) < checkInterval {
            return
        }
        defaults.set(now, forKey: key)

        guard let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return
        }
        let folder = cacheDir.appendingPathComponent("CollectionHubCoverCache", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for file in files {
            let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
            let modifiedAt = values?.contentModificationDate ?? .distantPast
            if now.timeIntervalSince(modifiedAt) > ttl {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    private func loadLocalImageIfPossible(from raw: String) -> UIImage? {
        if raw.hasPrefix("file://"),
           let fileURL = URL(string: raw),
           let data = try? Data(contentsOf: fileURL),
           let image = UIImage(data: data) {
            return image
        }
        if raw.hasPrefix("/") {
            let fileURL = URL(fileURLWithPath: raw)
            if let data = try? Data(contentsOf: fileURL),
               let image = UIImage(data: data) {
                return image
            }
        }
        return nil
    }

    private func fetchRemoteImageData(url: URL) async -> Data? {
        guard CoverNetworkMonitor.shared.isConnected else { return nil }
        var request = URLRequest(url: url)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("https://book.douban.com/", forHTTPHeaderField: "Referer")
        request.timeoutInterval = 6

        do {
            let (data, response) = try await CoverImageStore.session.data(for: request)
            if let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty {
                return data
            }
        } catch {
            // Network/offline error: do not retry, degrade immediately to text cover.
            return nil
        }

        // Only retry without Referer when server rejected the Referer header.
        guard CoverNetworkMonitor.shared.isConnected else { return nil }
        var fallback = URLRequest(url: url)
        fallback.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        fallback.timeoutInterval = 6
        if let (data, response) = try? await CoverImageStore.session.data(for: fallback),
           let http = response as? HTTPURLResponse,
           (200...299).contains(http.statusCode),
           !data.isEmpty {
            return data
        }

        return nil
    }
}


private struct ContributorListEditor: View {
    let title: String
    @Binding var text: String
    let availablePeople: [Author]
    @State private var showingPicker = false
    @State private var showingNewPerson = false

    private var selectedNames: [String] { ContributorNames.parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text("\(selectedNames.count) 位").font(.caption).foregroundStyle(.tertiary)
            }
            ForEach(selectedNames, id: \.self) { name in
                HStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.fill").foregroundStyle(LibraryStyle.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                        if let person = availablePeople.first(where: { $0.name == name }),
                           !person.originalName.isEmpty, person.originalName != name {
                            Text(person.originalName).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button { remove(name) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("移除\(title)\(name)")
                }
            }
            HStack {
                Button { showingPicker = true } label: {
                    Label("从已有人员选择", systemImage: "person.crop.circle.badge.checkmark")
                }.disabled(availablePeople.isEmpty)
                Spacer()
                Button { showingNewPerson = true } label: { Label("新建人员", systemImage: "plus.circle") }
            }
            .font(.subheadline)
        }
        .padding(.vertical, 6)
        .sheet(isPresented: $showingPicker) {
            PersonPicker(people: availablePeople, selectedNames: Binding(
                get: { Set(selectedNames) },
                set: { names in
                    let ordered = availablePeople.filter { names.contains($0.name) }.map(\.name)
                    text = ordered.joined(separator: " / ")
                }
            ))
        }
        .sheet(isPresented: $showingNewPerson) {
            AuthorEditorSheet(initialAuthor: Author(id: nil, name: "", country: "", originalName: "", biography: "", representativeWorks: "")) { person in
                var names = selectedNames
                if !names.contains(person.name) { names.append(person.name) }
                text = names.joined(separator: " / ")
            }
        }
    }

    private func remove(_ name: String) {
        text = selectedNames.filter { $0 != name }.joined(separator: " / ")
    }
}

private struct PersonPicker: View {
    @Environment(\.dismiss) private var dismiss
    let people: [Author]
    @Binding var selectedNames: Set<String>
    @State private var query = ""

    private var filteredPeople: [Author] {
        guard !query.isEmpty else { return people }
        return people.filter {
            SearchNormalizer.fuzzyMatch(query, candidate: [$0.name, $0.originalName, $0.country, $0.era].joined(separator: " "))
        }
    }

    var body: some View {
        NavigationStack {
            List(filteredPeople) { person in
                Button {
                    if !selectedNames.insert(person.name).inserted { selectedNames.remove(person.name) }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(person.name).foregroundStyle(.primary)
                            Text([person.originalName, person.country, person.era].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if selectedNames.contains(person.name) { Image(systemName: "checkmark").foregroundStyle(LibraryStyle.accent) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .searchable(text: $query, prompt: "搜索中文名、原名或国别")
            .navigationTitle("选择人员")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
    }
}

private struct PublisherEditor: View {
    @Binding var value: String
    let publishers: [String]
    @State private var showingPicker = false

    var body: some View {
        LabeledContent {
            HStack {
                TextField("选填", text: $value)
                    .multilineTextAlignment(.trailing)
                if !publishers.isEmpty {
                    Button { showingPicker = true } label: {
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } label: {
            Text("出版社").foregroundStyle(.secondary)
        }
        .sheet(isPresented: $showingPicker) {
            SearchableStringPicker(title: "选择出版社", prompt: "搜索出版社", values: publishers, selection: $value)
        }
    }
}

private struct SearchableStringPicker: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let prompt: String
    let values: [String]
    @Binding var selection: String
    @State private var query = ""

    private var filtered: [String] {
        query.isEmpty ? values : values.filter { SearchNormalizer.fuzzyMatch(query, candidate: $0) }
    }

    var body: some View {
        NavigationStack {
            List(filtered, id: \.self) { value in
                Button {
                    selection = value
                    dismiss()
                } label: {
                    HStack {
                        Text(value).foregroundStyle(.primary)
                        Spacer()
                        if selection == value { Image(systemName: "checkmark").foregroundStyle(LibraryStyle.accent) }
                    }
                }
            }
            .searchable(text: $query, prompt: Text(prompt))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
    }
}
