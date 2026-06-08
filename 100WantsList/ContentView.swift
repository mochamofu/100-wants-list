import SwiftUI
import Observation

enum ListMode: String, CaseIterable, Codable, Identifiable {
    case wishes = "やりたいこと"
    case goals = "目標"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .wishes: "sparkles"
        case .goals: "target"
        }
    }

    var storageKey: String {
        switch self {
        case .wishes: "wishes"
        case .goals: "goals"
        }
    }
}

enum DisplayMode: String, CaseIterable, Identifiable {
    case list = "リスト"
    case checker = "チェッカー"
    case board = "ボード"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .list: "list.bullet"
        case .checker: "square.grid.3x3"
        case .board: "rectangle.3.group"
        }
    }
}

struct WishItem: Identifiable, Codable, Equatable {
    let id: UUID
    var title: String
    var isDone: Bool
    var source: Source
    var genreName: String?

    enum Source: String, Codable {
        case mine
        case suggested
    }

    init(
        id: UUID = UUID(),
        title: String,
        isDone: Bool = false,
        source: Source = .mine,
        genreName: String? = nil
    ) {
        self.id = id
        self.title = title
        self.isDone = isDone
        self.source = source
        self.genreName = genreName
    }
}

@Observable
final class WishStore {
    private let storageKey = "hundred-wants.lists.v2"

    var selectedMode: ListMode = .wishes
    private var lists: [String: [WishItem]] = [:]

    var items: [WishItem] {
        get { lists[selectedMode.storageKey] ?? [] }
        set {
            lists[selectedMode.storageKey] = newValue
            save()
        }
    }

    var completedCount: Int {
        items.filter(\.isDone).count
    }

    var remainingSlots: Int {
        max(0, 100 - items.count)
    }

    init() {
        load()
        seedIfNeeded()
    }

    func add(_ title: String, source: WishItem.Source = .mine, genreName: String? = nil) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, items.count < 100 else { return }
        var next = items
        next.insert(WishItem(title: trimmed, source: source, genreName: genreName), at: 0)
        items = next
    }

    func update(_ item: WishItem, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = items
        next[index].title = trimmed
        next[index].source = .mine
        next[index].genreName = nil
        items = next
    }

    func toggle(_ item: WishItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        var next = items
        next[index].isDone.toggle()
        items = next
    }

    func delete(_ item: WishItem) {
        items = items.filter { $0.id != item.id }
    }

    func fillWithSuggestions(count: Int, genre: SuggestionGenre?) {
        let slots = min(max(count, 0), remainingSlots)
        guard slots > 0 else { return }

        let pool = genre?.items(for: selectedMode) ?? SuggestionBank.genres.flatMap { $0.items(for: selectedMode) }
        let existingTitles = Set(items.map(\.title))
        let candidates = pool
            .filter { !existingTitles.contains($0) }
            .shuffled()
            .prefix(slots)

        var next = items
        next.insert(
            contentsOf: candidates.map {
                WishItem(title: $0, source: .suggested, genreName: genre?.name)
            },
            at: 0
        )
        items = next
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: [WishItem]].self, from: data) {
            lists = decoded
            return
        }

        if let legacyData = UserDefaults.standard.data(forKey: "hundred-wants.items.v1"),
           let legacyItems = try? JSONDecoder().decode([WishItem].self, from: legacyData) {
            lists[ListMode.wishes.storageKey] = legacyItems
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(lists) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private func seedIfNeeded() {
        if lists[ListMode.wishes.storageKey, default: []].isEmpty {
            lists[ListMode.wishes.storageKey] = [
                WishItem(title: "朝の散歩で新しい道を見つける"),
                WishItem(title: "ずっと気になっていた店でひとりランチする"),
                WishItem(title: "未来の自分に手紙を書く")
            ]
        }

        if lists[ListMode.goals.storageKey, default: []].isEmpty {
            lists[ListMode.goals.storageKey] = [
                WishItem(title: "毎日5分だけ記録する"),
                WishItem(title: "今月の最優先テーマを1つ決める")
            ]
        }

        save()
    }
}

struct ContentView: View {
    @State var store: WishStore
    @State private var newWish = ""
    @State private var suggestionCount = 10
    @State private var selectedGenre = SuggestionBank.genres[0]
    @State private var displayMode: DisplayMode = .list
    @State private var editingItem: WishItem?
    @State private var dailyPrompt = SuggestionBank.dailyPrompt()

    var body: some View {
        NavigationStack {
            ZStack {
                BackgroundView()

                ScrollView {
                    VStack(spacing: 18) {
                        ModeSwitcher(selectedMode: $store.selectedMode)

                        HeaderCard(
                            mode: store.selectedMode,
                            totalCount: store.items.count,
                            completedCount: store.completedCount,
                            remainingSlots: store.remainingSlots,
                            dailyPrompt: dailyPrompt
                        ) {
                            dailyPrompt = SuggestionBank.dailyPrompt()
                        }

                        AddWishPanel(mode: store.selectedMode, text: $newWish) {
                            store.add(newWish)
                            newWish = ""
                        }

                        GenreSuggestionPanel(
                            mode: store.selectedMode,
                            count: $suggestionCount,
                            selectedGenre: $selectedGenre,
                            remainingSlots: store.remainingSlots,
                            fillGenre: {
                                store.fillWithSuggestions(count: suggestionCount, genre: selectedGenre)
                            },
                            fillRandom: {
                                store.fillWithSuggestions(count: suggestionCount, genre: nil)
                            }
                        )

                        DisplayModeSwitcher(displayMode: $displayMode)

                        switch displayMode {
                        case .list:
                            WishListSection(
                                mode: store.selectedMode,
                                items: store.items,
                                onToggle: store.toggle,
                                onEdit: { editingItem = $0 },
                                onDelete: store.delete
                            )
                        case .checker:
                            ClearCheckerSection(
                                mode: store.selectedMode,
                                items: store.items,
                                onToggle: store.toggle,
                                onEdit: { editingItem = $0 }
                            )
                        case .board:
                            BoardSection(
                                mode: store.selectedMode,
                                items: store.items,
                                onToggle: store.toggle,
                                onEdit: { editingItem = $0 },
                                onDelete: store.delete
                            )
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 22)
                }
            }
            .navigationTitle("100のリスト")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editingItem) { item in
                EditWishView(item: item) { updatedTitle in
                    store.update(item, title: updatedTitle)
                }
            }
        }
    }
}

private struct DisplayModeSwitcher: View {
    @Binding var displayMode: DisplayMode

    var body: some View {
        Picker("表示", selection: $displayMode) {
            ForEach(DisplayMode.allCases) { mode in
                Label(mode.rawValue, systemImage: mode.systemImage)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(4)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct BackgroundView: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.98, green: 0.95, blue: 0.90),
                Color(red: 0.89, green: 0.96, blue: 0.94),
                Color(red: 0.95, green: 0.93, blue: 0.99)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

private struct ModeSwitcher: View {
    @Binding var selectedMode: ListMode

    var body: some View {
        Picker("モード", selection: $selectedMode) {
            ForEach(ListMode.allCases) { mode in
                Label(mode.rawValue, systemImage: mode.systemImage)
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(4)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct HeaderCard: View {
    let mode: ListMode
    let totalCount: Int
    let completedCount: Int
    let remainingSlots: Int
    let dailyPrompt: String
    let refreshPrompt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Label(mode.rawValue, systemImage: mode.systemImage)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(dailyPrompt)
                        .font(.title3.weight(.bold))
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                Button(action: refreshPrompt) {
                    Image(systemName: "sparkles")
                        .font(.title3)
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.borderedProminent)
                .clipShape(Circle())
                .accessibilityLabel("今日のワクワクを更新")
            }

            HStack(spacing: 12) {
                StatPill(title: "リスト", value: "\(totalCount)/100", tint: .pink)
                StatPill(title: "達成", value: "\(completedCount)", tint: .green)
                StatPill(title: "空き", value: "\(remainingSlots)", tint: .blue)
            }

            ProgressView(value: Double(totalCount), total: 100)
                .tint(.pink)
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct StatPill: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(spacing: 4) {
            Text(value)
                .font(.headline.weight(.bold))
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct AddWishPanel: View {
    let mode: ListMode
    @Binding var text: String
    let add: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("自分で追加", systemImage: "pencil.and.list.clipboard")
                .font(.headline)

            HStack(spacing: 10) {
                TextField("\(mode.rawValue)を書く", text: $text, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...3)

                Button(action: add) {
                    Image(systemName: "plus")
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.borderedProminent)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("リストに追加")
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct GenreSuggestionPanel: View {
    let mode: ListMode
    @Binding var count: Int
    @Binding var selectedGenre: SuggestionGenre
    let remainingSlots: Int
    let fillGenre: () -> Void
    let fillRandom: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("10ジャンルから埋める", systemImage: "square.grid.2x2")
                .font(.headline)

            Picker("ジャンル", selection: $selectedGenre) {
                ForEach(SuggestionBank.genres) { genre in
                    Label(genre.name, systemImage: genre.systemImage)
                        .tag(genre)
                }
            }
            .pickerStyle(.menu)

            VStack(alignment: .leading, spacing: 8) {
                Text(selectedGenre.description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                HStack {
                    Stepper(value: $count, in: 1...max(1, min(10, remainingSlots))) {
                        Text("\(count)個分")
                            .font(.title3.weight(.bold))
                    }
                }
            }

            HStack(spacing: 10) {
                Button(action: fillGenre) {
                    Label("このジャンル", systemImage: selectedGenre.systemImage)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button(action: fillRandom) {
                    Image(systemName: "dice")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("全ジャンルからランダム追加")
            }
            .disabled(remainingSlots == 0)

            GenrePreviewGrid(mode: mode)
        }
        .padding(16)
        .background(Color.white.opacity(0.72), in: RoundedRectangle(cornerRadius: 8))
        .onChange(of: remainingSlots) { _, newValue in
            count = min(count, max(1, min(10, newValue)))
        }
    }
}

private struct GenrePreviewGrid: View {
    let mode: ListMode

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 148), spacing: 8)], spacing: 8) {
            ForEach(SuggestionBank.genres) { genre in
                VStack(alignment: .leading, spacing: 6) {
                    Label(genre.name, systemImage: genre.systemImage)
                        .font(.caption.weight(.bold))
                    Text(genre.items(for: mode).prefix(2).joined(separator: " / "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

private struct WishListSection: View {
    let mode: ListMode
    let items: [WishItem]
    let onToggle: (WishItem) -> Void
    let onEdit: (WishItem) -> Void
    let onDelete: (WishItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("\(mode.rawValue)リスト", systemImage: "checklist")
                .font(.headline)

            if items.isEmpty {
                ContentUnavailableView(
                    "まだ空です",
                    systemImage: "sparkle.magnifyingglass",
                    description: Text("まずは1つだけ書いてみましょう。")
                )
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 8))
            } else {
                LazyVStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        WishRow(
                            number: index + 1,
                            item: item,
                            onToggle: { onToggle(item) },
                            onEdit: { onEdit(item) },
                            onDelete: { onDelete(item) }
                        )
                    }
                }
            }
        }
    }
}

private struct WishRow: View {
    let number: Int
    let item: WishItem
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(Color.black.opacity(0.06), in: Circle())

            Button(action: onToggle) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isDone ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.isDone ? "未達成に戻す" : "達成にする")

            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.body.weight(.semibold))
                    .strikethrough(item.isDone)
                    .foregroundStyle(item.isDone ? .secondary : .primary)
                    .fixedSize(horizontal: false, vertical: true)

                if item.source == .suggested {
                    Label(item.genreName ?? "提案", systemImage: "sparkles")
                        .font(.caption)
                        .foregroundStyle(.pink)
                }
            }

            Spacer(minLength: 8)

            Menu {
                Button("編集", systemImage: "square.and.pencil", action: onEdit)
                Button("削除", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("操作")
        }
        .padding(14)
        .background(Color.white.opacity(0.82), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct ClearCheckerSection: View {
    let mode: ListMode
    let items: [WishItem]
    let onToggle: (WishItem) -> Void
    let onEdit: (WishItem) -> Void

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 5), count: 10)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("クリアチェッカー", systemImage: "square.grid.3x3")
                    .font(.headline)
                Spacer()
                Text("\(items.count)/100")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: columns, spacing: 5) {
                ForEach(0..<100, id: \.self) { index in
                    CheckerCell(
                        number: index + 1,
                        item: item(at: index),
                        onToggle: {
                            if let item = item(at: index) {
                                onToggle(item)
                            }
                        },
                        onEdit: {
                            if let item = item(at: index) {
                                onEdit(item)
                            }
                        }
                    )
                }
            }
            .padding(10)
            .background(Color.white.opacity(0.78), in: RoundedRectangle(cornerRadius: 8))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)

            HStack(spacing: 10) {
                CheckerLegend(color: .green, title: "達成")
                CheckerLegend(color: .pink, title: "入力済み")
                CheckerLegend(color: .gray, title: "空き")
                Spacer()
            }
        }
    }

    private func item(at index: Int) -> WishItem? {
        guard items.indices.contains(index) else { return nil }
        return items[index]
    }
}

private struct CheckerCell: View {
    let number: Int
    let item: WishItem?
    let onToggle: () -> Void
    let onEdit: () -> Void

    var body: some View {
        Group {
            if item == nil {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.black.opacity(0.05))
                    .overlay {
                        Text("\(number)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("\(number)番 空き")
            } else {
                Menu {
                    Button(item?.isDone == true ? "未達成に戻す" : "達成にする", systemImage: "checkmark.circle", action: onToggle)
                    Button("編集", systemImage: "square.and.pencil", action: onEdit)
                } label: {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(cellColor)
                        .overlay {
                            VStack(spacing: 2) {
                                Text("\(number)")
                                    .font(.caption2.weight(.bold))
                                if item?.isDone == true {
                                    Image(systemName: "checkmark")
                                        .font(.caption2.weight(.black))
                                }
                            }
                            .foregroundStyle(.white)
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(number)番 \(item?.title ?? "")")
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var cellColor: Color {
        guard let item else { return .gray }
        if item.isDone { return .green }
        return item.source == .suggested ? .pink : .blue
    }
}

private struct CheckerLegend: View {
    let color: Color
    let title: String

    var body: some View {
        Label {
            Text(title)
                .font(.caption)
        } icon: {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
        }
    }
}

private struct BoardSection: View {
    let mode: ListMode
    let items: [WishItem]
    let onToggle: (WishItem) -> Void
    let onEdit: (WishItem) -> Void
    let onDelete: (WishItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("ジャンル別ボード", systemImage: "rectangle.3.group")
                .font(.headline)

            VStack(spacing: 12) {
                BoardColumn(
                    title: "手入力",
                    systemImage: "pencil",
                    items: items.filter { $0.source == .mine },
                    onToggle: onToggle,
                    onEdit: onEdit,
                    onDelete: onDelete
                )

                ForEach(SuggestionBank.genres) { genre in
                    BoardColumn(
                        title: genre.name,
                        systemImage: genre.systemImage,
                        items: items.filter { $0.genreName == genre.name },
                        onToggle: onToggle,
                        onEdit: onEdit,
                        onDelete: onDelete
                    )
                }

                BoardColumn(
                    title: "ランダム提案",
                    systemImage: "dice",
                    items: items.filter { $0.source == .suggested && $0.genreName == nil },
                    onToggle: onToggle,
                    onEdit: onEdit,
                    onDelete: onDelete
                )
            }
        }
    }
}

private struct BoardColumn: View {
    let title: String
    let systemImage: String
    let items: [WishItem]
    let onToggle: (WishItem) -> Void
    let onEdit: (WishItem) -> Void
    let onDelete: (WishItem) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: systemImage)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Spacer()
                Text("\(items.count)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.06), in: Capsule())
            }

            if items.isEmpty {
                Text("まだ空き")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Color.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(items) { item in
                    BoardCard(
                        item: item,
                        onToggle: { onToggle(item) },
                        onEdit: { onEdit(item) },
                        onDelete: { onDelete(item) }
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(12)
        .background(Color.black.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct BoardCard: View {
    let item: WishItem
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(action: onToggle) {
                Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(item.isDone ? .green : .secondary)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)

            Text(item.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(item.isDone ? .secondary : .primary)
                .strikethrough(item.isDone)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Menu {
                Button("編集", systemImage: "square.and.pencil", action: onEdit)
                Button("削除", systemImage: "trash", role: .destructive, action: onDelete)
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 34, height: 34)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.88), in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: Color.black.opacity(0.05), radius: 3, y: 1)
    }
}

private struct EditWishView: View {
    let item: WishItem
    let save: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String

    init(item: WishItem, save: @escaping (String) -> Void) {
        self.item = item
        self.save = save
        _title = State(initialValue: item.title)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("内容") {
                    TextField("内容", text: $title, axis: .vertical)
                        .lineLimit(2...6)
                }
            }
            .navigationTitle("編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") {
                        dismiss()
                    }
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        save(title)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
}

struct SuggestionGenre: Identifiable, Hashable {
    let name: String
    let systemImage: String
    let description: String
    let wishes: [String]
    let goals: [String]

    var id: String { name }

    func items(for mode: ListMode) -> [String] {
        switch mode {
        case .wishes: wishes
        case .goals: goals
        }
    }
}

enum SuggestionBank {
    static let prompts = [
        "今日は、少しだけ未来の自分が喜ぶ予定を1つ入れてみる。",
        "まだ知らない近所の景色を探しに行く。",
        "小さくても『やった』と言えることを1つ選ぶ。",
        "誰かに話したくなる体験を予約する。",
        "ずっと後回しにしていた好奇心を10分だけ試す。"
    ]

    static let genres: [SuggestionGenre] = [
        SuggestionGenre(
            name: "旅",
            systemImage: "map",
            description: "近場から遠出まで、景色を変えるアイデア。",
            wishes: ["夜行列車に乗る", "行ったことのない県に泊まる", "朝市で朝ごはんを食べる", "小さな島へ行く", "温泉宿で読書する", "海外の屋台で食べ歩く", "青春18きっぷ旅をする", "ひとり旅の写真集を作る", "空港で予定を決める旅をする", "地元の観光名所を巡る"],
            goals: ["今年中に国内旅行を3回する", "旅行貯金を毎月1万円積み立てる", "行きたい場所100件を地図に登録する", "旅先で毎回1冊本を読む", "月1回は知らない街を歩く", "英語でホテル予約できるようにする", "旅行写真を毎回整理する", "有休を計画的に使う", "移動時間を楽しむ習慣を作る", "年1回は長めの休みを取る"]
        ),
        SuggestionGenre(
            name: "体験",
            systemImage: "ticket",
            description: "一度やってみたい、記憶に残るイベント。",
            wishes: ["陶芸を体験する", "乗馬をする", "熱気球に乗る", "舞台を最前列で観る", "茶道を習う", "ガラス工房に行く", "キャンドルを作る", "料理教室に参加する", "ボルダリングを試す", "星空観察会に行く"],
            goals: ["月1回新しい体験に申し込む", "苦手なことを年3つ試す", "体験後に感想を3行残す", "イベント情報を週1回確認する", "一緒に行く人を毎月誘う", "予算内で体験リストを管理する", "季節ごとの体験を決める", "予約が必要な予定を先に入れる", "体験用の写真フォルダを作る", "初めての場所に慣れる練習をする"]
        ),
        SuggestionGenre(
            name: "学び",
            systemImage: "book",
            description: "好奇心を育てる学習テーマ。",
            wishes: ["心理学の入門書を読む", "動画編集を覚える", "写真の構図を学ぶ", "短いエッセイを書く", "美術史をかじる", "お金の基礎を勉強する", "外国語で日記を書く", "哲学カフェに行く", "プログラミングで小物を作る", "資格の体験講座を受ける"],
            goals: ["毎日15分勉強する", "月2冊ノンフィクションを読む", "学んだことを週1回まとめる", "オンライン講座を1つ完走する", "知らない単語を毎日3つ調べる", "半年で小さな作品を公開する", "読書メモを50件残す", "朝に学習時間を固定する", "質問リストを作って調べる", "学習仲間を1人見つける"]
        ),
        SuggestionGenre(
            name: "健康",
            systemImage: "heart",
            description: "気分と体力を底上げする小さな行動。",
            wishes: ["森の中を散歩する", "サウナで整う", "寝具を気持ちよく整える", "朝日を浴びる習慣を試す", "旬の野菜で料理する", "足湯に行く", "ヨガを体験する", "一日だけ早寝する", "温かいスープを作る", "香りのいい入浴剤を使う"],
            goals: ["週3回20分歩く", "睡眠時間を7時間確保する", "水を毎日1.5L飲む", "夜のスマホ時間を減らす", "週2回ストレッチする", "健康診断を予約する", "朝食を抜かない", "疲れを感じたら予定を減らす", "月1回体調を振り返る", "肩こり対策を続ける"]
        ),
        SuggestionGenre(
            name: "人間関係",
            systemImage: "person.2",
            description: "大切な人との時間を増やすきっかけ。",
            wishes: ["友だちに手紙を書く", "家族写真を撮る", "久しぶりの人に連絡する", "誕生日を丁寧に祝う", "友人と朝ごはんを食べる", "感謝を直接伝える", "小さな贈り物を選ぶ", "親と昔の話をする", "誰かのおすすめを試す", "一緒に旅行計画を立てる"],
            goals: ["週1回誰かに連絡する", "感謝を毎日1つメモする", "約束をすぐカレンダーに入れる", "相手の話を遮らず聞く", "大切な日をリマインダーに入れる", "月1回会いたい人に会う", "返信を後回しにしない", "気持ちを短く言葉にする", "無理な誘いは丁寧に断る", "応援したい人を具体的に助ける"]
        ),
        SuggestionGenre(
            name: "創作",
            systemImage: "paintpalette",
            description: "作ることで気持ちが動くアイデア。",
            wishes: ["短編小説を書く", "部屋の写真集を作る", "好きな曲のプレイリストを公開する", "手帳をデコる", "ロゴを作ってみる", "料理のレシピカードを作る", "ポスターをデザインする", "刺しゅうを試す", "自分のZINEを作る", "スマホでミニ動画を撮る"],
            goals: ["週1回作品を完成させる", "30日間スケッチする", "創作用の時間を固定する", "作品置き場を作る", "月末に作ったものを見返す", "完璧にせず公開する練習をする", "参考作品を毎週5つ集める", "道具を整理する", "小さな締切を作る", "感想をもらう場を作る"]
        ),
        SuggestionGenre(
            name: "暮らし",
            systemImage: "house",
            description: "毎日が少し好きになる生活の整え方。",
            wishes: ["花を飾る", "お気に入りのマグを買う", "朝の音楽を決める", "部屋の一角をカフェみたいにする", "香りを変える", "休日の定番朝食を作る", "机の上を整える", "季節の飾りを置く", "お気に入りの寝間着を用意する", "窓辺で読書する"],
            goals: ["毎日5分片づける", "不要なものを月20個手放す", "家計を週1回見る", "食材を使い切る", "洗濯の流れを整える", "朝の支度を短くする", "部屋の写真を月1回撮る", "水回りを毎週掃除する", "お気に入りだけを増やす", "生活用品を定位置に戻す"]
        ),
        SuggestionGenre(
            name: "仕事",
            systemImage: "briefcase",
            description: "キャリアや働き方を前向きにするテーマ。",
            wishes: ["憧れの人に話を聞く", "仕事道具を新調する", "集中できる場所を探す", "名刺代わりの作品を作る", "得意なことを棚卸しする", "新しい働き方を調べる", "カンファレンスに参加する", "ポートフォリオを作る", "朝活で仕事を進める", "自分の肩書きを考える"],
            goals: ["毎週成果を記録する", "重要タスクを朝一番に終える", "月1回キャリアを振り返る", "学びを仕事で1つ試す", "作業時間を見える化する", "苦手な連絡を早めに済ませる", "集中時間をカレンダーに入れる", "レビューを受ける機会を作る", "提案を月1つ出す", "休む時間も予定に入れる"]
        ),
        SuggestionGenre(
            name: "お金",
            systemImage: "yensign.circle",
            description: "自由度を上げるためのお金の使い方。",
            wishes: ["ごほうび予算を作る", "一生もの候補を調べる", "投資の本を読む", "財布を整える", "お気に入りの募金先を探す", "旅行貯金箱を作る", "体験にお金を使う日を作る", "手作りで節約を楽しむ", "欲しいものリストを整理する", "お金をかけない休日を設計する"],
            goals: ["毎月先取り貯金する", "固定費を見直す", "週1回支出を確認する", "無駄買い前に24時間待つ", "年間予算を作る", "緊急用資金を貯める", "投資を少額から学ぶ", "買ってよかったものを記録する", "欲しいものに優先順位をつける", "収入を増やす案を月1つ考える"]
        ),
        SuggestionGenre(
            name: "冒険",
            systemImage: "safari",
            description: "少し勇気がいるけれど面白い挑戦。",
            wishes: ["一人でバーに入る", "知らない人がいるイベントに行く", "オープンマイクに出る", "髪型を変える", "いつもと違う服を着る", "ひとり焼肉をする", "小さな大会に出る", "街角で似顔絵を描いてもらう", "高い場所から景色を見る", "ずっと言えなかった希望を伝える"],
            goals: ["月1回コンフォートゾーンを出る", "怖かったことを記録する", "挑戦を小さく分解する", "失敗しても続ける練習をする", "新しい場所に毎月行く", "誘われたら一度検討する", "自分から予定を提案する", "初対面で質問を1つする", "やらない理由を書き出す", "挑戦後に自分をほめる"]
        )
    ]

    static func dailyPrompt() -> String {
        prompts.randomElement() ?? prompts[0]
    }
}

#Preview {
    ContentView(store: WishStore())
}
