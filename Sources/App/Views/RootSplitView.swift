import SwiftUI
import SwiftData
import MemoCardCore

/// Root iPadOS NavigationSplitView routing active review streams, mastery filters,
/// decks, tags, archived cards, settings, and deep links from WidgetKit/Shortcuts.
struct RootSplitView: View {
    @Binding var pendingDeepLinkURL: URL?

    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\StudyCard.updatedAt, order: .reverse)])
    private var allCards: [StudyCard]

    @Query(sort: [SortDescriptor(\Deck.sortOrder), SortDescriptor(\Deck.createdAt)])
    private var decks: [Deck]

    @State private var selection: SidebarDestination? = .allActive
    @State private var navigationPath: [CardRoute] = []
    @State private var showNewDeckSheet = false
    @State private var newDeckName = ""
    @State private var newDeckIcon = "book.fill"
    @State private var newDeckColorHex = "#4F46E5"
    @State private var showQuickReviewFromDeepLink = false

    private let deckIcons = [
        "book.fill", "function", "atom", "leaf.fill", "globe.asia.australia.fill",
        "cpu", "terminal.fill", "doc.text.fill", "pencil.and.outline", "star.fill"
    ]

    private let deckColors = [
        "#4F46E5", "#20C997", "#339AF0", "#F59F00", "#F06595", "#845EF7"
    ]

    enum SidebarDestination: Hashable {
        case allActive
        case mastery(MasteryLevel)
        case deck(UUID)
        case tag(String)
        case archive
        case settings
    }

    struct CardRoute: Hashable {
        let cardID: UUID
        let focusHandwriting: Bool
    }

    private var activeCards: [StudyCard] {
        allCards.filter { !$0.isArchived }
    }

    private var archivedCards: [StudyCard] {
        allCards.filter { $0.isArchived }
    }

    private var activeTags: [String] {
        let set = Set(activeCards.flatMap(\.tags))
        return set.sorted()
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("复习流") {
                    NavigationLink(value: SidebarDestination.allActive) {
                        Label("全部待复习", systemImage: "rectangle.stack.fill")
                            .badge(activeCards.count)
                    }

                    ForEach(MasteryLevel.activeLevels) { level in
                        let count = activeCards.filter { $0.masteryLevel == level }.count
                        NavigationLink(value: SidebarDestination.mastery(level)) {
                            Label(level.title, systemImage: level.symbolName)
                                .foregroundStyle(level.tintColor)
                                .badge(count)
                        }
                    }
                }

                Section {
                    ForEach(decks) { deck in
                        NavigationLink(value: SidebarDestination.deck(deck.id)) {
                            Label {
                                Text(deck.name)
                            } icon: {
                                Image(systemName: deck.iconName)
                                    .foregroundStyle(Color(hex: deck.colorHex))
                            }
                            .badge(deck.activeCardCount)
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                deleteDeck(deck)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("学科与卡组")
                        Spacer()
                        Button {
                            showNewDeckSheet = true
                        } label: {
                            Image(systemName: "plus.circle.fill")
                        }
                        .buttonStyle(.plain)
                    }
                }

                if !activeTags.isEmpty {
                    Section("标签") {
                        ForEach(activeTags, id: \.self) { tag in
                            let count = activeCards.filter { $0.tags.contains(tag) }.count
                            NavigationLink(value: SidebarDestination.tag(tag)) {
                                Label("#\(tag)", systemImage: "tag")
                                    .badge(count)
                            }
                        }
                    }
                }

                Section("管理") {
                    NavigationLink(value: SidebarDestination.archive) {
                        Label("已掌握归档", systemImage: "archivebox.fill")
                            .badge(archivedCards.count)
                    }

                    NavigationLink(value: SidebarDestination.settings) {
                        Label("设置与诊断", systemImage: "gearshape.fill")
                    }
                }
            }
            .navigationTitle("墨卡 MemoCard")
        } detail: {
            NavigationStack(path: $navigationPath) {
                detailContent
                    .navigationDestination(for: CardRoute.self) { route in
                        if let card = allCards.first(where: { $0.id == route.cardID }) {
                            CardDetailView(
                                card: card,
                                initiallyFocusHandwriting: route.focusHandwriting,
                                onDeleted: {
                                    navigationPath.removeAll { $0.cardID == route.cardID }
                                }
                            )
                        } else {
                            ContentUnavailableView("卡片不存在或已删除", systemImage: "doc.questionmark")
                        }
                    }
            }
        }
        .onChange(of: selection) { _, _ in
            navigationPath.removeAll()
        }
        .onChange(of: pendingDeepLinkURL) { _, newURL in
            guard let url = newURL else { return }
            handleDeepLink(url)
            pendingDeepLinkURL = nil
        }
        .onAppear {
            SampleDataSeeder.seedIfNeeded(in: modelContext)
            SnapshotSyncService.reconcilePendingWidgetMutations(in: modelContext)
            SnapshotSyncService.syncSnapshot(from: modelContext)
            if let url = pendingDeepLinkURL {
                handleDeepLink(url)
                pendingDeepLinkURL = nil
            }
        }
        .sheet(isPresented: $showNewDeckSheet) {
            NavigationStack {
                Form {
                    TextField("学科或卡组名称（如 高等数学 / 英语错题）", text: $newDeckName)

                    Section("图标") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                            ForEach(deckIcons, id: \.self) { icon in
                                Button {
                                    newDeckIcon = icon
                                } label: {
                                    Image(systemName: icon)
                                        .font(.title3)
                                        .frame(width: 44, height: 44)
                                        .background(
                                            newDeckIcon == icon
                                                ? Color(hex: newDeckColorHex).opacity(0.22)
                                                : Color.primary.opacity(0.05),
                                            in: RoundedRectangle(cornerRadius: 12)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Section("颜色") {
                        HStack(spacing: 14) {
                            ForEach(deckColors, id: \.self) { hex in
                                Button {
                                    newDeckColorHex = hex
                                } label: {
                                    Circle()
                                        .fill(Color(hex: hex))
                                        .frame(width: 30, height: 30)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(.primary, lineWidth: newDeckColorHex == hex ? 2.5 : 0)
                                                .padding(-3)
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .navigationTitle("新建学科/卡组")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("取消") { showNewDeckSheet = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("创建") {
                            createDeck()
                        }
                        .disabled(newDeckName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .fullScreenCover(isPresented: $showQuickReviewFromDeepLink) {
            ReviewSessionView(
                title: "沉浸复习 · 全部待复习",
                initialCards: activeCards
            )
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch selection ?? .allActive {
        case .allActive:
            CardWallView(
                title: "全部待复习",
                cards: activeCards,
                selectedDeck: nil
            ) { card, focusHandwriting in
                navigationPath.append(CardRoute(cardID: card.id, focusHandwriting: focusHandwriting))
            }

        case .mastery(let level):
            CardWallView(
                title: "掌握度 · \(level.title)",
                cards: activeCards.filter { $0.masteryLevel == level },
                selectedDeck: nil
            ) { card, focusHandwriting in
                navigationPath.append(CardRoute(cardID: card.id, focusHandwriting: focusHandwriting))
            }

        case .deck(let deckID):
            let deck = decks.first { $0.id == deckID }
            CardWallView(
                title: deck?.name ?? "学科卡组",
                cards: activeCards.filter { $0.deck?.id == deckID },
                selectedDeck: deck
            ) { card, focusHandwriting in
                navigationPath.append(CardRoute(cardID: card.id, focusHandwriting: focusHandwriting))
            }

        case .tag(let tag):
            CardWallView(
                title: "#\(tag)",
                cards: activeCards.filter { $0.tags.contains(tag) },
                selectedDeck: nil
            ) { card, focusHandwriting in
                navigationPath.append(CardRoute(cardID: card.id, focusHandwriting: focusHandwriting))
            }

        case .archive:
            ArchiveView(archivedCards: archivedCards) { card in
                navigationPath.append(CardRoute(cardID: card.id, focusHandwriting: false))
            }

        case .settings:
            SettingsView()
        }
    }

    private func createDeck() {
        let trimmed = newDeckName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let deck = Deck(
            name: trimmed,
            iconName: newDeckIcon,
            colorHex: newDeckColorHex,
            sortOrder: decks.count
        )
        modelContext.insert(deck)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
        newDeckName = ""
        showNewDeckSheet = false
        selection = .deck(deck.id)
    }

    private func deleteDeck(_ deck: Deck) {
        if selection == .deck(deck.id) {
            selection = .allActive
        }
        modelContext.delete(deck)
        try? modelContext.save()
        SnapshotSyncService.syncSnapshot(from: modelContext)
    }

    private func handleDeepLink(_ url: URL) {
        guard url.scheme?.lowercased() == "memocard" else { return }
        let host = url.host?.lowercased() ?? ""
        if host == "card",
           let idString = url.pathComponents.dropFirst().first,
           let uuid = UUID(uuidString: idString),
           let target = allCards.first(where: { $0.id == uuid }) {
            selection = target.isArchived ? .archive : .allActive
            navigationPath = [CardRoute(cardID: uuid, focusHandwriting: false)]
        } else if host == "new-handwriting" {
            let card = StudyCard(
                paperStyle: AppPreferences.shared.defaultPaperStyle,
                stickyColor: AppPreferences.shared.defaultStickyColor,
                masteryLevel: .unfamiliar
            )
            modelContext.insert(card)
            try? modelContext.save()
            SnapshotSyncService.syncSnapshot(from: modelContext)
            selection = .allActive
            navigationPath = [CardRoute(cardID: card.id, focusHandwriting: true)]
        } else if host == "review" {
            selection = .allActive
            showQuickReviewFromDeepLink = true
        }
    }
}
