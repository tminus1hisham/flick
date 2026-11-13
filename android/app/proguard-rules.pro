# Flick R8/ProGuard rules. See design/hardening.md "Layer 2 — R8".
#
# Strategy: obfuscate Flick's OWN Kotlin (dev.local.flick.**) — that is the point, since it
# holds the FCTV / Moviepire / torrent orchestration worth hiding. Those classes are reached
# by direct Kotlin references from MainActivity (or kept automatically because the manifest
# names them: .MainActivity, .DownloadService), so R8 can safely rename them.
#
# Only keep third-party packages that resolve classes by NAME at runtime (JNI callbacks or
# reflection) — R8 cannot see those references and would otherwise strip/rename them, crashing
# a release build that compiled clean. If the release device-smoke surfaces a ClassNotFound or
# UnsatisfiedLinkError in another plugin, add a -keep for it here.

# Keep crash line info so build/app/outputs/mapping/release/mapping.txt can symbolicate traces.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# JNI: never rename or strip native methods or the classes that declare them.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# libtorrent4j: SWIG bindings; native code calls back into these alert/listener classes by name.
-keep class org.libtorrent4j.** { *; }

# media_kit / libmpv: the video plugin's surface classes are touched from native playback.
-keep class com.alexmercerind.** { *; }

# background_downloader: WorkManager instantiates its Worker classes by name (reflection).
-keep class com.bbflight.background_downloader.** { *; }
