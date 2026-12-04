#include "placement.h"

#include <shlobj.h>

#include <cstdio>
#include <string>

namespace {

// Same folder as the supervisor's logs and the app's shared_preferences.
std::wstring FilePath() {
  PWSTR roaming = nullptr;
  std::wstring path;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                       &roaming))) {
    const std::wstring dir = std::wstring(roaming) + L"\\dev.local\\flick";
    ::SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
    path = dir + L"\\window.txt";
  }
  ::CoTaskMemFree(roaming);
  return path;
}

}  // namespace

std::optional<WINDOWPLACEMENT> LoadWindowPlacement() {
  const std::wstring path = FilePath();
  FILE* file = nullptr;
  if (path.empty() || _wfopen_s(&file, path.c_str(), L"r") != 0 || !file) return std::nullopt;
  long l, t, r, b;
  int maximized;
  const bool read = fscanf_s(file, "%ld %ld %ld %ld %d", &l, &t, &r, &b, &maximized) == 5;
  fclose(file);
  if (!read) return std::nullopt;

  WINDOWPLACEMENT placement{sizeof(WINDOWPLACEMENT)};
  placement.rcNormalPosition = {l, t, r, b};
  placement.showCmd = maximized ? SW_SHOWMAXIMIZED : SW_SHOWNORMAL;
  // Worth restoring only when a connected monitor shows a usable part of it.
  const RECT& rect = placement.rcNormalPosition;
  MONITORINFO monitor{sizeof(MONITORINFO)};
  RECT shown;
  if (r - l < 400 || b - t < 300) return std::nullopt;
  HMONITOR on = MonitorFromRect(&rect, MONITOR_DEFAULTTONULL);
  if (!on || !GetMonitorInfo(on, &monitor) || !IntersectRect(&shown, &rect, &monitor.rcWork) ||
      shown.right - shown.left < 100 || shown.bottom - shown.top < 50) {
    return std::nullopt;
  }
  return placement;
}

void SaveWindowPlacement(HWND window) {
  // The mini player and fullscreen both drop the caption. A hidden window is
  // still being set up (its default size must not replace the saved one).
  if (!IsWindowVisible(window) || (GetWindowLong(window, GWL_STYLE) & WS_CAPTION) != WS_CAPTION) return;
  WINDOWPLACEMENT placement{sizeof(WINDOWPLACEMENT)};
  if (!GetWindowPlacement(window, &placement)) return;
  const bool maximized = placement.showCmd == SW_SHOWMAXIMIZED ||
                         (placement.flags & WPF_RESTORETOMAXIMIZED);
  const RECT& r = placement.rcNormalPosition;

  const std::wstring path = FilePath();
  if (path.empty()) return;
  // Write beside the file and swap it in, so a crash never leaves half a file.
  const std::wstring temp = path + L".tmp";
  FILE* file = nullptr;
  if (_wfopen_s(&file, temp.c_str(), L"w") != 0 || !file) return;
  const bool wrote = fprintf(file, "%ld %ld %ld %ld %d\n", r.left, r.top, r.right,
                             r.bottom, maximized ? 1 : 0) > 0;
  const bool closed = fclose(file) == 0;
  if (wrote && closed) {
    MoveFileExW(temp.c_str(), path.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH);
  }
}
