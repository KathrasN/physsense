package com.physsense.phys_sense

import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.EventChannel

internal const val CHANNEL_PREFIX = "com.physsense.phys_sense/"

/** Wire values of the Dart CapabilityStatus enum. */
internal object Status {
    const val AVAILABLE = "available"
    const val UNAVAILABLE_HARDWARE = "unavailableHardware"
    const val PERMISSION_REQUIRED = "permissionRequired"
    const val RESTRICTED_BY_OS = "restrictedByOs"
    const val OFFLINE_OR_UNAVAILABLE = "offlineOrUnavailable"
}

internal fun Context.isGranted(permission: String): Boolean =
    checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

internal fun Context.hasFeature(feature: String): Boolean =
    packageManager.hasSystemFeature(feature)

/**
 * Turns an exception in onListen into a stream error. Dart only logs a failed
 * listen call, so an exception that escaped would leave the UI waiting.
 */
internal class SafeStreamHandler(
    private val delegate: EventChannel.StreamHandler,
) : EventChannel.StreamHandler {
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        try {
            delegate.onListen(arguments, events)
        } catch (e: Exception) {
            try {
                delegate.onCancel(null)
            } catch (ignored: Exception) {
                // The original failure is the one worth reporting.
            }
            val code =
                if (e is SecurityException) {
                    Status.PERMISSION_REQUIRED
                } else {
                    Status.OFFLINE_OR_UNAVAILABLE
                }
            events.error(code, e.toString(), null)
        }
    }

    override fun onCancel(arguments: Any?) {
        delegate.onCancel(arguments)
    }
}
