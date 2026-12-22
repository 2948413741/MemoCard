import SwiftUI
import SwiftData
import OSLog

@main
struct MemoCardApp: App {
    private let logger = Logger(subsystem: "com.memocard.app", category: "Lifecycle")
    private let container: ModelContainer

    @Environment(\.scenePhase) private var scenePhase
    @State private var pendingDeepLinkURL: URL?

    init() {
        do {
            let schema = Schema([StudyCard.self, Deck.self])
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
            self.container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootSplitView(pendingDeepLinkURL: $pendingDeepLinkURL)
                .onOpenURL { url in
                    logger.info("Received deep link: \(url.absoluteString, privacy: .public)")
                    pendingDeepLinkURL = url
                }
        }
        .modelContainer(container)
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                SnapshotSyncService.reconcilePendingWidgetMutations(in: container.mainContext)
                SnapshotSyncService.syncSnapshot(from: container.mainContext)
            case .background:
                SnapshotSyncService.syncSnapshot(from: container.mainContext)
            default:
                break
            }
        }
    }
}
