package com.lukacode.sosapp

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

/**
 * Hands Dart the Maps key baked into the manifest (`com.google.android.geo.API_KEY`)
 * plus the package name and signing-cert SHA-1. Places REST calls need the latter two
 * as `X-Android-Package` / `X-Android-Cert` when the key is restricted to Android apps.
 */
object MapsConfigChannel {
    private const val CHANNEL = "com.lukacode.sosapp/maps_config"

    fun register(context: Context, messenger: BinaryMessenger) {
        val appContext = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "getMapsConfig" -> result.success(
                    mapOf(
                        "apiKey" to manifestApiKey(appContext),
                        "packageName" to appContext.packageName,
                        "certSha1" to signingCertSha1(appContext),
                    ),
                )
                else -> result.notImplemented()
            }
        }
    }

    private fun manifestApiKey(context: Context): String = try {
        val info = context.packageManager.getApplicationInfo(
            context.packageName,
            PackageManager.GET_META_DATA,
        )
        info.metaData?.getString("com.google.android.geo.API_KEY").orEmpty()
    } catch (_: Exception) {
        ""
    }

    @Suppress("DEPRECATION")
    private fun signingCertSha1(context: Context): String = try {
        val pm = context.packageManager
        val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = pm.getPackageInfo(
                context.packageName,
                PackageManager.GET_SIGNING_CERTIFICATES,
            ).signingInfo
            when {
                signingInfo == null -> emptyArray()
                signingInfo.hasMultipleSigners() -> signingInfo.apkContentsSigners
                else -> signingInfo.signingCertificateHistory
            }
        } else {
            pm.getPackageInfo(context.packageName, PackageManager.GET_SIGNATURES).signatures
        }
        val cert = signatures?.lastOrNull()
        if (cert == null) {
            ""
        } else {
            MessageDigest.getInstance("SHA-1").digest(cert.toByteArray())
                .joinToString("") { "%02X".format(it) }
        }
    } catch (_: Exception) {
        ""
    }
}
