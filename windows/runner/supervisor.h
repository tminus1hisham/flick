#ifndef RUNNER_SUPERVISOR_H_
#define RUNNER_SUPERVISOR_H_

// Release builds run Flick as a child of a small supervisor process. The
// supervisor writes the child's stdout/stderr (engine and plugin logs) to a
// timestamped log and restarts the child when the Flutter engine reports
// "EGL Error: Context Lost": after a GPU device removal the engine never
// draws again (flutter/flutter#124194), so only a new process recovers.
//
// Returns true when this process was the supervisor; |exit_code| is then what
// wWinMain returns. Returns false in the app process itself.
bool RunSupervisor(int* exit_code);

#endif  // RUNNER_SUPERVISOR_H_
