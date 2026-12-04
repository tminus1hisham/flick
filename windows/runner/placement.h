#ifndef RUNNER_PLACEMENT_H_
#define RUNNER_PLACEMENT_H_

#include <windows.h>

#include <optional>

// Remembers the main window's normal position, size and maximized state in
// %APPDATA%/dev.local/flick/window.txt between launches.

// The saved placement, or nothing when the file is missing, unreadable or no
// connected monitor shows it any more.
std::optional<WINDOWPLACEMENT> LoadWindowPlacement();

// Saves |window|'s placement. Does nothing while it is a frameless window (the
// mini player or fullscreen), so the file keeps the placement from before.
void SaveWindowPlacement(HWND window);

#endif  // RUNNER_PLACEMENT_H_
