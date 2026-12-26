# Windows exit crash

`bonsoir_windows` 7.3.0 is vendored here with its LICENSE. The only change is `detachFromEngine()` in
`windows/bonsoir_action.h`, called from the plugin's destructor in `windows/bonsoir_windows_plugin.cpp`.

Flutter destroys plugins after the engine has shut down. Any broadcast or discovery still open then unregistered its
stream handler from that engine, and the null engine crashed the app (0xc0000005 in `flutter_windows.dll`,
`FlutterDesktopMessengerSetCallback`) on every close.

On upgrade, check whether upstream's destructor still reaches `SetStreamHandler(nullptr)`. If not, drop this copy and
its `dependency_overrides` entry. To test: open Flick, close it, and read the last line of `flick.log`; it should say
`app exited with code 0`.
