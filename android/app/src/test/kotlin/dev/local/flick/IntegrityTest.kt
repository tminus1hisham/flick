package dev.local.flick

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

private const val CERT = "aa11bb22cc33"
private const val PKG = "dev.local.flick"

class IntegrityTest {
    @Test
    fun aMatchingReleaseIsNotTampered() {
        assertFalse(tamperVerdict(debuggable = false, expectedCert = CERT, expectedPackage = PKG, actualPackage = PKG, actualCert = CERT))
    }

    @Test
    fun aDifferentSigningCertIsTampered() {
        assertTrue(tamperVerdict(debuggable = false, expectedCert = CERT, expectedPackage = PKG, actualPackage = PKG, actualCert = "deadbeef"))
    }

    @Test
    fun aRenamedPackageIsTampered() {
        assertTrue(tamperVerdict(debuggable = false, expectedCert = CERT, expectedPackage = PKG, actualPackage = "com.evil.clone", actualCert = CERT))
    }

    @Test
    fun certComparisonIgnoresHexCase() {
        assertFalse(tamperVerdict(debuggable = false, expectedCert = CERT, expectedPackage = PKG, actualPackage = PKG, actualCert = CERT.uppercase()))
    }

    @Test
    fun debugBuildsAreNeverBlocked() {
        assertFalse(tamperVerdict(debuggable = true, expectedCert = CERT, expectedPackage = PKG, actualPackage = "com.evil.clone", actualCert = "deadbeef"))
    }

    @Test
    fun anUnconfiguredCertDisablesTheCheck() {
        assertFalse(tamperVerdict(debuggable = false, expectedCert = "", expectedPackage = PKG, actualPackage = "com.evil.clone", actualCert = "deadbeef"))
    }

    @Test
    fun anUnreadableCertFailsSafe() {
        assertFalse(tamperVerdict(debuggable = false, expectedCert = CERT, expectedPackage = PKG, actualPackage = PKG, actualCert = null))
    }
}
