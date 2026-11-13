package dev.local.flick

import android.content.Context
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.content.pm.Signature
import android.os.Build
import java.security.MessageDigest

// Paste your RELEASE signing cert's SHA-256 here (lowercase hex, no colons) to turn the
// anti-clone check ON. How to get it:
//   keytool -list -v -keystore <release.jks>        -> the "SHA256:" line (strip the colons)
//   apksigner verify --print-certs app-release.apk  -> "Signer #1 certificate SHA-256 digest"
// Empty string = check disabled (ships safe: a wrong value can never brick a real install).
internal const val EXPECTED_CERT_SHA256 = ""

internal const val FLICK_PACKAGE = "dev.local.flick"

/**
 * Pure anti-clone decision, testable without a Context. A repackaged + re-signed copy of Flick
 * ("mirror") carries a different signing certificate or a different package name; this catches it.
 *
 * Fails SAFE: debug builds, an unconfigured [expectedCert], or an unreadable [actualCert] all
 * return false, so nothing blocks development or a legitimate install.
 *
 * Honest ceiling (see design/hardening.md): the comparison lives in code and can be NOP-patched
 * in smali by anyone who can already decompile the APK. R8 renaming raises the cost of finding
 * it; it does not make it impossible.
 */
internal fun tamperVerdict(
    debuggable: Boolean,
    expectedCert: String,
    expectedPackage: String,
    actualPackage: String,
    actualCert: String?,
): Boolean {
    if (debuggable) return false
    if (expectedCert.isEmpty()) return false
    if (actualPackage != expectedPackage) return true
    if (actualCert == null) return false
    return !actualCert.equals(expectedCert, ignoreCase = true)
}

object Integrity {
    /** True only for a release build we can be sure is a modified/mirrored copy. */
    fun isTampered(context: Context): Boolean = tamperVerdict(
        debuggable = (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
        expectedCert = EXPECTED_CERT_SHA256,
        expectedPackage = FLICK_PACKAGE,
        actualPackage = context.packageName,
        actualCert = signingCertSha256(context),
    )

    private fun signingCertSha256(context: Context): String? = try {
        val pm = context.packageManager
        val certs: Array<Signature>? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            info.signingInfo?.apkContentsSigners
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES).signatures
        }
        certs?.firstOrNull()?.let { sig ->
            MessageDigest.getInstance("SHA-256").digest(sig.toByteArray())
                .joinToString("") { "%02x".format(it) }
        }
    } catch (_: Exception) {
        null // Unknown -> fail safe (tamperVerdict treats null as not-tampered).
    }
}
