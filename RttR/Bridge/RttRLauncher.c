#include "RttRLauncher.h"
#include <SDL.h>
#include <SDL_main.h>

int RttRRunGame(int argc, char* argv[])
{
    // The app has its own (SwiftUI) lifecycle instead of SDL_UIKitRunApp, which normally does this
    SDL_SetMainReady();
    SDL_iPhoneSetEventPump(SDL_TRUE);
    // The game follows every rotation (the window is resized). Without this hint SDL would derive
    // the allowed orientations from the window size and flags.
    SDL_SetHint(SDL_HINT_ORIENTATIONS, "LandscapeLeft LandscapeRight Portrait PortraitUpsideDown");
    // Menus use the normal behavior of iOS for the home indicator. While a game runs, the video driver switches the
    // hint to 4 (auto-hide, system gestures deferred at the bottom and top edge), see VideoSDL2::SetDeferSystemGestures
    SDL_SetHint(SDL_HINT_IOS_HIDE_HOME_INDICATOR, "0");
    // Mix with the music of other apps and let iOS suspend the app in the background. Network games switch to
    // the playback category, which keeps the app running in the background (background mode "audio")
    SDL_SetHint(SDL_HINT_AUDIO_CATEGORY, "ambient");
    const int result = SDL_main(argc, argv);
    SDL_iPhoneSetEventPump(SDL_FALSE);
    return result;
}
