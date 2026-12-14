import SwiftUI

@main
struct AVMTrackerApp: App {
    @StateObject private var store = SessionStore.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        PhoneSettings.registerDefaults()
        _ = PhoneRecorder.shared          // create its location manager on the main thread
        WatchLink.shared.activate()
        SessionStore.shared.mergePhoneLogs()
    }

    var body: some Scene {
        WindowGroup {
            SessionListView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(.yellow)
                .onOpenURL { url in DeepLinks.handle(url, store: store) }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        KuulaportiService.shared.processPending()
                        GameLiveActivity.shared.update(from: LiveSession.shared)   // (1.33.0) iOS starts it only now
                        CameraLink.shared.appOpened()                              // (1.36.1) my saved cameras connect by themselves
                    }
                }
        }
    }
}

enum PhoneSettings {
    enum Keys {
        static let smoothRoute = "smoothRoute"
        static let healthStyle = "includeHealthStyle"
        static let motionCSV = "includeMotion"
        static let autoExport = "autoExport"
        static let maxHR = "maxHR"
        static let names = "customNames"
        static let phoneCompass = "phoneCompassWithWatch"
        static let kuulaportti = "nameFromKuulaportti"
        static let kuulaporttiUser = "kuulaporttiUser"
        static let gpxHz = "gpxPointsPerSecond"
        static let iCloudDrop = "iCloudDrop"
        static let liveActivity = "liveActivity"      // (1.33.0) the game on the lock screen
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            Keys.smoothRoute: true,
            Keys.healthStyle: true,
            Keys.motionCSV: true,
            Keys.autoExport: true,
            Keys.maxHR: 190,
            Keys.phoneCompass: true,
            Keys.kuulaportti: true,
            Keys.kuulaporttiUser: "uusitalo",
            Keys.gpxHz: 10,
            Keys.iCloudDrop: true,
            Keys.liveActivity: true,
        ])
    }

    static var exportOptions: ExportOptions {
        let d = UserDefaults.standard
        return ExportOptions(smoothRoute: d.bool(forKey: Keys.smoothRoute),
                             includeHealthStyle: d.bool(forKey: Keys.healthStyle),
                             includeMotion: d.bool(forKey: Keys.motionCSV),
                             gpxPointsPerSecond: d.integer(forKey: Keys.gpxHz))
    }

    static var autoExport: Bool { UserDefaults.standard.bool(forKey: Keys.autoExport) }
    static var iCloudDrop: Bool { UserDefaults.standard.bool(forKey: Keys.iCloudDrop) }
    static var phoneCompass: Bool { UserDefaults.standard.bool(forKey: Keys.phoneCompass) }
    static var kuulaportti: Bool { UserDefaults.standard.bool(forKey: Keys.kuulaportti) }
    static var kuulaporttiUser: String {
        (UserDefaults.standard.string(forKey: Keys.kuulaporttiUser) ?? "").trimmingCharacters(in: .whitespaces)
    }
    static var maxHR: Double { Double(max(120, UserDefaults.standard.integer(forKey: Keys.maxHR))) }
}
