import SwiftUI
import UIKit

/// Starts the game. SDL puts its own UIWindow on top of this scene, so the launch splash is only
/// needed until SDL shows its first frame (and this view returns only if the game exits).
struct GameView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var started = false
    @State private var gameVisible = false
    @State private var hostWindow: UIWindow?
    @State private var exitCode: Int32?
    @State private var activeUserDataDirectory: URL?

    var body: some View {
        ZStack {
            if let exitCode {
                Color.black.ignoresSafeArea()
                Text("Game exited (code \(String(exitCode)))")
                    .foregroundStyle(.white)
            } else if gameVisible {
                Color.black.ignoresSafeArea()
            } else {
                LaunchSplashView()
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            guard !started else { return }
            started = true
            hostWindow = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
            KeyboardPrewarmer.warmUp()
            // Resolve iCloud Drive user-data storage off the main thread, then launch the game on
            // the main run loop so SDL/UIKit event handling stays responsive.
            Task {
                let userDataDir = await Task.detached(priority: .userInitiated) {
                    UserDataStorage.prepareDirectory()
                }.value
                activeUserDataDirectory = userDataDir
                RunLoop.main.perform {
                    exitCode = GameLauncher.run(userDataDirectory: userDataDir)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIWindow.didBecomeVisibleNotification)) { notification in
            guard !gameVisible,
                  let sdlWindow = notification.object as? UIWindow,
                  NSStringFromClass(type(of: sdlWindow)).hasPrefix("SDL")
            else { return }
            let swiftUiWindow = hostWindow ?? sdlWindow.windowScene?.windows.first {
                $0 !== sdlWindow && $0.windowLevel == .normal && !NSStringFromClass(type(of: $0)).hasPrefix("SDL")
            }
            hostWindow = swiftUiWindow
            // Wait one run loop turn so SDL's first presented frame is on screen before removing the splash view
            DispatchQueue.main.async {
                gameVisible = true
                if exitCode == nil {
                    swiftUiWindow?.isHidden = true
                }
            }
        }
        .onChange(of: exitCode) { _, newValue in
            if newValue != nil {
                hostWindow?.isHidden = false
                hostWindow?.makeKeyAndVisible()
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            guard newPhase == .active, let userDataDir = activeUserDataDirectory else { return }
            Task.detached(priority: .utility) {
                UserDataStorage.triggerDownloads(in: userDataDir)
            }
        }
    }
}

/// iOS loads the on-screen keyboard (input modes, spell checker, predictions) when it is shown for the
/// first time, which takes seconds on a device. Asking for it once at launch, before anything is
/// visible, moves that work to the start so the first text field in the game opens it quickly.
enum KeyboardPrewarmer {
    static func warmUp() {
        guard
            let window = UIApplication.shared.connectedScenes
                .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first
        else { return }
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        field.alpha = 0
        field.autocorrectionType = .no
        window.addSubview(field)
        // Without animation, and resigned in the same run loop turn, so the keyboard is never visible
        UIView.performWithoutAnimation {
            field.becomeFirstResponder()
            field.resignFirstResponder()
        }
        field.removeFromSuperview()
    }
}
