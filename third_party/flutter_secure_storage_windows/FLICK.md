# Windows secure storage compatibility

`flutter_secure_storage_windows` 4.2.2 is vendored here with its LICENSE.
The Dart implementation is unchanged: it uses Windows DPAPI through the maintained Win32 FFI implementation.
The only manifest change removes `pluginClass: FlutterSecureStorageWindowsPlugin`; `dartPluginClass` remains registered.

The native bridge exists for migration from old plugin storage and requires optional Visual Studio ATL headers.
Flick has no legacy secure-storage records to migrate, and FlutterSecureStorage's WindowsOptions already default to
`useBackwardCompatibility: false`. Do not enable that option with this patch: the legacy native channel is absent.

On upgrade, compare the upstream manifest and FFI files, preserve the license, and retain Dart-only registration unless
Flick gains a demonstrated migration requirement. This avoids changing storage algorithms or copying the legacy crypto code.
