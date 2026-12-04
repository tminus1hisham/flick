#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "placement.h"
#include "supervisor.h"
#include "utils.h"

namespace {

// Windows 10/11 lower the clock speed ("EcoQoS") and stop honouring a process's
// timer-resolution request once its window is not the foreground one. Playback
// needs neither: the video, audio and torrent threads must keep their pace
// while another app is focused or the picture-in-picture window is over it.
// Declared here because older SDKs lack the names; looked up at run time
// because older systems lack the function.
struct PowerThrottlingState {
  ULONG version;
  ULONG control_mask;
  ULONG state_mask;
};
constexpr ULONG kPowerThrottlingVersion = 1;
constexpr ULONG kThrottleExecutionSpeed = 0x1;
constexpr ULONG kThrottleIgnoreTimerResolution = 0x4;
constexpr int kProcessPowerThrottling = 4;  // PROCESS_INFORMATION_CLASS

void OptOutOfPowerThrottling() {
  using SetProcessInformationFn =
      BOOL(WINAPI *)(HANDLE, int, LPVOID, DWORD);
  HMODULE kernel = ::GetModuleHandleW(L"kernel32.dll");
  if (!kernel) return;
  auto set = reinterpret_cast<SetProcessInformationFn>(
      ::GetProcAddress(kernel, "SetProcessInformation"));
  if (!set) return;
  // Control both behaviours and leave the throttling state at 0 (off).
  PowerThrottlingState state{kPowerThrottlingVersion,
                             kThrottleExecutionSpeed | kThrottleIgnoreTimerResolution,
                             0};
  if (!set(::GetCurrentProcess(), kProcessPowerThrottling, &state, sizeof(state))) {
    // Older Windows 10 builds do not know the timer flag; keep the speed one.
    state.control_mask = kThrottleExecutionSpeed;
    set(::GetCurrentProcess(), kProcessPowerThrottling, &state, sizeof(state));
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  int supervisor_exit = 0;
  if (RunSupervisor(&supervisor_exit)) {
    return supervisor_exit;
  }

  OptOutOfPowerThrottling();

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  if (auto placement = LoadWindowPlacement()) window.SetInitialPlacement(*placement);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Flick", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
