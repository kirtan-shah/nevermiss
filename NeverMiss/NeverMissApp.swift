import SwiftUI
import SwiftData
import Sparkle

// MARK: - NeverMissApp

@main
struct NeverMissApp: App {

    // MARK: - Properties

    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    static let updaterController = SPUStandardUpdaterController(
        startingUpdater: false,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )

    private let modelContainer: ModelContainer

    @Bindable var settings = SettingsManager.shared
    let syncManager = CalendarSyncManager.shared
    let appState = AppState.shared
    let authService = GoogleAuthService.shared
    let scheduler = MeetingScheduler.shared

    // MARK: - Initializers

    init() {
        do {
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                modelContainer = try ModelContainer(
                    for: CalendarEvent.self, SyncMetadata.self,
                    configurations: ModelConfiguration(isStoredInMemoryOnly: true)
                )
            } else {
                modelContainer = try CalendarStore.makeContainer()
            }
            CalendarSyncManager.shared.configure(with: modelContainer)
        } catch {
            fatalError("Failed to initialize SwiftData: \(error)")
        }
    }

    // MARK: - Body

    var body: some Scene {
        // Menu bar icon (toggleable from launch window)
        MenuBarExtra(isInserted: $settings.showMenuBarIcon) {
            MenuBarView()
        } label: {
            menuBarLabel
        }
        .menuBarExtraStyle(.window)

        // Settings window
        Settings {
            SettingsView()
                .modelContainer(modelContainer)
        }
        .windowResizability(.automatic)

        // Keeps the app alive when MenuBarExtra is hidden
        Window("", id: "keepalive") {
            EmptyView()
        }
        .defaultLaunchBehavior(.suppressed)
    }

    // MARK: - Private Helpers

    private var menuBarLabel: some View {
        Image("MenuBarIcon")
            .accessibilityLabel("NeverMiss")
    }
}
