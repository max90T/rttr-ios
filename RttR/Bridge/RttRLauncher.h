#ifndef RTTRLAUNCHER_H
#define RTTRLAUNCHER_H

/// Runs the game (s25client's main, renamed to SDL_main) on the calling (main) thread until it quits.
/// SDL pumps the main run loop meanwhile, so UIKit and SwiftUI keep working.
/// @return the exit code of the game
int RttRRunGame(int argc, char* _Nullable argv[_Nonnull]);

#endif
