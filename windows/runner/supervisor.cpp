#include "supervisor.h"

#include <shlobj.h>
#include <windows.h>

#include <chrono>
#include <cstdio>
#include <deque>
#include <string>
#include <thread>

namespace {

constexpr wchar_t kChildEnv[] = L"FLICK_SUPERVISED";
constexpr wchar_t kDisableEnv[] = L"FLICK_NO_SUPERVISOR";
// Test hook: the child prints a simulated context-lost line after this many
// milliseconds, exercising detection and restart end to end.
constexpr wchar_t kFakeEnv[] = L"FLICK_FAKE_CONTEXT_LOST_MS";
constexpr char kContextLost[] = "EGL Error: Context Lost";
constexpr long kMaxLogBytes = 8 * 1024 * 1024;
// ponytail: fixed restart budget; a device that keeps hanging stops being
// restarted after this many losses in the window and is left for the user.
constexpr size_t kMaxRestarts = 3;
constexpr auto kRestartWindow = std::chrono::minutes(10);

bool HasEnv(const wchar_t* name) {
  return ::GetEnvironmentVariableW(name, nullptr, 0) > 0;
}

// Same folder as the app's shared_preferences (path_provider's app support).
std::wstring LogDir() {
  PWSTR roaming = nullptr;
  std::wstring dir;
  if (SUCCEEDED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                       &roaming))) {
    dir = std::wstring(roaming) + L"\\dev.local\\flick\\logs";
    ::SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr);
  }
  ::CoTaskMemFree(roaming);
  return dir;
}

class Log {
 public:
  Log() {
    const std::wstring dir = LogDir();
    if (dir.empty()) return;
    const std::wstring path = dir + L"\\flick.log";
    ::MoveFileExW(path.c_str(), (dir + L"\\flick.prev.log").c_str(),
                  MOVEFILE_REPLACE_EXISTING);
    file_ = _wfsopen(path.c_str(), L"ab", _SH_DENYWR);
  }
  ~Log() {
    if (file_) fclose(file_);
  }

  void Line(const std::string& text) {
    if (!file_ || bytes_ > kMaxLogBytes) return;
    SYSTEMTIME t;
    ::GetLocalTime(&t);
    bytes_ += fprintf(file_, "%04d-%02d-%02d %02d:%02d:%02d.%03d %s\n",
                      t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute,
                      t.wSecond, t.wMilliseconds, text.c_str());
    fflush(file_);
  }

 private:
  FILE* file_ = nullptr;
  long bytes_ = 0;
};

// Reads the child's output until it exits, logging each line. Signals
// |lost| once when the engine reports a lost context.
void Drain(HANDLE pipe, Log* log, HANDLE lost) {
  std::string pending;
  char buffer[4096];
  DWORD read = 0;
  bool signalled = false;
  while (::ReadFile(pipe, buffer, sizeof(buffer), &read, nullptr) && read) {
    pending.append(buffer, read);
    size_t end;
    while ((end = pending.find('\n')) != std::string::npos) {
      std::string line = pending.substr(0, end);
      pending.erase(0, end + 1);
      if (!line.empty() && line.back() == '\r') line.pop_back();
      log->Line(line);
      if (!signalled && line.find(kContextLost) != std::string::npos) {
        signalled = true;
        ::SetEvent(lost);
      }
    }
  }
  if (!pending.empty()) log->Line(pending);
}

BOOL CALLBACK CloseWindowsOf(HWND window, LPARAM pid) {
  DWORD owner = 0;
  ::GetWindowThreadProcessId(window, &owner);
  if (owner == static_cast<DWORD>(pid)) {
    ::PostMessageW(window, WM_CLOSE, 0, 0);
  }
  return TRUE;
}

struct AppWindow {
  DWORD pid;
  HWND window = nullptr;
};

BOOL CALLBACK FindAppWindow(HWND window, LPARAM param) {
  auto* app = reinterpret_cast<AppWindow*>(param);
  DWORD owner = 0;
  ::GetWindowThreadProcessId(window, &owner);
  if (owner == app->pid && ::IsWindowVisible(window) &&
      !::GetWindow(window, GW_OWNER)) {
    app->window = window;
    return FALSE;
  }
  return TRUE;
}

}  // namespace

bool RunSupervisor(int* exit_code) {
#ifndef NDEBUG
  return false;
#else
  if (HasEnv(kChildEnv)) {
    wchar_t ms[16];
    if (::GetEnvironmentVariableW(kFakeEnv, ms, 16) > 0) {
      std::thread([delay = _wtoi(ms)] {
        std::this_thread::sleep_for(std::chrono::milliseconds(delay));
        fprintf(stderr, "[ERROR:simulated] EGL Error: Context Lost (12302)\n");
        fflush(stderr);
      }).detach();
    }
    return false;
  }
  if (HasEnv(kDisableEnv) || ::IsDebuggerPresent()) return false;

  ::SetEnvironmentVariableW(kChildEnv, L"1");
  Log log;
  log.Line("supervisor: started");
  HANDLE lost = ::CreateEventW(nullptr, TRUE, FALSE, nullptr);
  std::deque<std::chrono::steady_clock::time_point> restarts;
  const std::wstring launch = ::GetCommandLineW();
  // After a restart the app resumes the video it was playing (lib/main.dart).
  std::wstring resume;

  while (true) {
    SECURITY_ATTRIBUTES inherit{sizeof(inherit), nullptr, TRUE};
    HANDLE out_read = nullptr, out_write = nullptr;
    if (!::CreatePipe(&out_read, &out_write, &inherit, 0)) return false;
    ::SetHandleInformation(out_read, HANDLE_FLAG_INHERIT, 0);

    STARTUPINFOW startup{sizeof(startup)};
    startup.dwFlags = STARTF_USESTDHANDLES;
    startup.hStdOutput = out_write;
    startup.hStdError = out_write;
    PROCESS_INFORMATION child{};
    std::wstring command = launch + resume;
    const BOOL started =
        ::CreateProcessW(nullptr, command.data(), nullptr, nullptr, TRUE, 0,
                         nullptr, nullptr, &startup, &child);
    ::CloseHandle(out_write);
    if (!started) {
      ::CloseHandle(out_read);
      // Run the app in this process rather than not at all.
      log.Line("supervisor: could not start the app; running unsupervised");
      return false;
    }
    ::CloseHandle(child.hThread);
    log.Line("supervisor: app pid " + std::to_string(child.dwProcessId));

    ::ResetEvent(lost);
    std::thread reader(Drain, out_read, &log, lost);
    // Windows lets the process the user launched (this one) take the
    // foreground, not its child, so bring the app's window to front here.
    for (int i = 0; i < 150; ++i) {
      if (::WaitForSingleObject(child.hProcess, 100) == WAIT_OBJECT_0) break;
      AppWindow app{child.dwProcessId};
      ::EnumWindows(FindAppWindow, reinterpret_cast<LPARAM>(&app));
      if (app.window) {
        ::SetForegroundWindow(app.window);
        break;
      }
    }
    const HANDLE waits[] = {child.hProcess, lost};
    const bool was_lost =
        ::WaitForMultipleObjects(2, waits, FALSE, INFINITE) ==
            WAIT_OBJECT_0 + 1 ||
        ::WaitForSingleObject(lost, 0) == WAIT_OBJECT_0;
    if (was_lost) {
      // media_kit's native fullscreen sizes the window to its monitor.
      AppWindow app{child.dwProcessId};
      ::EnumWindows(FindAppWindow, reinterpret_cast<LPARAM>(&app));
      RECT bounds{};
      MONITORINFO monitor{sizeof(monitor)};
      const bool fullscreen =
          app.window && ::GetWindowRect(app.window, &bounds) &&
          ::GetMonitorInfoW(
              ::MonitorFromWindow(app.window, MONITOR_DEFAULTTONEAREST),
              &monitor) &&
          ::EqualRect(&bounds, &monitor.rcMonitor);
      resume = fullscreen ? L" --resume-after-gpu-reset --fullscreen"
                          : L" --resume-after-gpu-reset";
      log.Line(std::string("supervisor: GPU context lost; restarting the app") +
               (fullscreen ? " (fullscreen)" : ""));
      ::EnumWindows(CloseWindowsOf, child.dwProcessId);
      if (::WaitForSingleObject(child.hProcess, 8000) != WAIT_OBJECT_0) {
        log.Line("supervisor: app did not close; ending it");
        ::TerminateProcess(child.hProcess, 1);
        ::WaitForSingleObject(child.hProcess, INFINITE);
      }
    }
    reader.join();
    ::CloseHandle(out_read);
    DWORD code = 0;
    ::GetExitCodeProcess(child.hProcess, &code);
    ::CloseHandle(child.hProcess);
    log.Line("supervisor: app exited with code " + std::to_string(code));

    const auto now = std::chrono::steady_clock::now();
    while (!restarts.empty() && now - restarts.front() > kRestartWindow) {
      restarts.pop_front();
    }
    if (!was_lost || restarts.size() >= kMaxRestarts) {
      if (was_lost) log.Line("supervisor: too many restarts; giving up");
      *exit_code = static_cast<int>(code);
      return true;
    }
    restarts.push_back(now);
    ::SetEnvironmentVariableW(kFakeEnv, nullptr);
  }
#endif
}
