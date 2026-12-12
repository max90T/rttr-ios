import SwiftUI

/// Pure SwiftUI replica of LaunchScreen.storyboard so the loading screen stays visually identical
/// while the game finishes initializing.
struct LaunchSplashView: View {
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isCompactHeight: Bool { verticalSizeClass == .compact }

    // Match LaunchScreen.storyboard's width/height/aspect-ratio constraints without a flexible maxHeight
    // frame that would steal height from the Spacers on narrower iPhones.
    private var logoMaxWidth: CGFloat {
        let maxHeight: CGFloat = isCompactHeight ? 168 : 313
        return min(564, maxHeight * (1128.0 / 626.0))
    }

    private var footerMaxWidth: CGFloat {
        let maxHeight: CGFloat = isCompactHeight ? 56 : 91
        return min(545, maxHeight * (1090.0 / 182.0))
    }

    var body: some View {
        ZStack {
            Color.clear
                .overlay {
                    Image("LaunchSplashBg")
                        .resizable()
                        .scaledToFill()
                }
                .clipped()

            VStack(spacing: 0) {
                Spacer(minLength: 4)

                Image("LaunchSplashLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: logoMaxWidth)
                    .padding(.horizontal, 16)

                Spacer(minLength: 4)

                Color.clear
                    .frame(height: isCompactHeight ? 96 : 190)
                    .overlay {
                        Image("LaunchSplashVillage")
                            .resizable()
                            .scaledToFill()
                    }
                    .clipped()

                Spacer(minLength: 4)

                Image("LaunchSplashFooter")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: footerMaxWidth)
                    .padding(.horizontal, 16)
                    .padding(.bottom, isCompactHeight ? 24 : 36)
            }
        }
        .ignoresSafeArea()
    }
}

#Preview {
    LaunchSplashView()
}
