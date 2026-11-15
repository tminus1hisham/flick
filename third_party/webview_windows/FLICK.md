Based on webview_windows 0.4.0 (BSD-3-Clause; see LICENSE).

Flick adds `callProtocol`, `listenProtocol` and `protocolEvents` to the existing
in-process WebView2 bridge. Moviepire needs request interception before any
navigation, native cookie scoping and cancellation; upstream exposes none of
these. This avoids a remote debugging port or JavaScript-only request blocking.
Keep this patch when updating upstream. No Android code is included or changed.

Uses C++17 string concatenation instead of four std::format calls so the existing
Windows SDK builds it. Fixes upstream's Network.setCacheDisabled parameter name.
Browser downloads are cancelled in WebView2's DownloadStarting event; the
DevTools download-behavior command is unsupported by this WebView2 Runtime.
Protocol calls and events retain their renderer session IDs, so cross-origin
provider frames and workers receive the same pre-navigation request policy.
