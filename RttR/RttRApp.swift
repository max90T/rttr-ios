import SwiftUI

@main
struct RttRApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.orange)
                .onAppear { limitWindowSize() }
        }
    }
}

/// Smallest size the window may get on an iPad (Stage Manager, Split View). The short side of the iPhone 13 mini
/// is the smallest screen the menus are made for, so a window never gets smaller than this in either direction.
private let minimumWindowSize = CGSize(width: 375, height: 375)

private func limitWindowSize() {
    for scene in UIApplication.shared.connectedScenes {
        guard let windowScene = scene as? UIWindowScene else { continue }
        windowScene.sizeRestrictions?.minimumSize = minimumWindowSize
        let maxFps = windowScene.screen.maximumFramesPerSecond
        let phoneProMotion = Bundle.main.object(forInfoDictionaryKey: "CADisableMinimumFrameDurationOnPhone")
        NSLog("Window size limit: min=\(String(describing: windowScene.sizeRestrictions?.minimumSize)) "
              + "bounds=\(windowScene.effectiveGeometry.coordinateSpace.bounds) "
              + "maxFPS=\(maxFps) CADisableMinimumFrameDurationOnPhone=\(String(describing: phoneProMotion))")
    }
}

/// Imports the game files on first start, then runs the game.
struct RootView: View {
    @State private var installed = GameData.isInstalled

    var body: some View {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            // Unit tests are hosted by the app: do not block the main thread with the game loop
            Color.black
        } else if installed {
            GameView()
        } else {
            ImportView { installed = true }
        }
    }
}
