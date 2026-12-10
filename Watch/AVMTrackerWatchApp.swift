import SwiftUI
import WatchKit

final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() {
        PhoneLink.shared.activate()
    }

    /// watchOS relaunches the app here if it quit while a workout was running.
    func handleActiveWorkoutRecovery() {
        WorkoutManager.shared.recover()
    }
}

@main
struct AVMTrackerWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var appDelegate
    @ObservedObject private var manager = WorkoutManager.shared
    @ObservedObject private var link = PhoneLink.shared

    init() {
        WatchSettings.registerDefaults()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(manager)
                .environmentObject(link)
        }
    }
}

struct WatchRootView: View {
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch manager.phase {
            case .idle:
                StartView()
            case .starting, .running, .paused, .ending:
                // (1.19.1) the game screens open at once; the numbers fill in as the workout starts
                SessionPagerView()
            case .summary:
                SummaryView()
            }
        }
        .onAppear {
            manager.launchHousekeeping()
            // (1.19.0) ask for the microphone once, before the first game, not in the middle of one
            if WatchSettings.micShots && ShotMic.permission == .undetermined { ShotMic.askPermission { _ in } }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { manager.screenCameBack() }
        }
    }
}
