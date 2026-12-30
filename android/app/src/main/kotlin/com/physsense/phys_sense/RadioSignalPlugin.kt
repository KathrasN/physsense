package com.physsense.phys_sense

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.net.wifi.WifiInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.CellInfoCdma
import android.telephony.CellInfoGsm
import android.telephony.CellInfoLte
import android.telephony.CellInfoWcdma
import android.telephony.TelephonyManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

private const val POLL_INTERVAL_MS = 1000L

// -127 (WifiInfo.INVALID_RSSI) means not connected.
private const val MIN_WIFI_DBM = -126

// The weakest defined level is NR SS-RSRP at -156 dBm. Int.MAX_VALUE marks an
// absent value and falls outside the range.
private const val MIN_CELL_DBM = -160

/** Polls Wi-Fi and cellular signal strength. Never scans. */
internal class RadioSignalPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler {
    private val channel = EventChannel(messenger, CHANNEL_PREFIX + "radio")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val wifiManager =
        context.applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
    private val telephonyManager =
        context.getSystemService(Context.TELEPHONY_SERVICE) as? TelephonyManager
    private var sink: EventChannel.EventSink? = null

    private val poll: Runnable = object : Runnable {
        override fun run() {
            val target = sink ?: return
            val wifi = readWifi()
            val cellular = readCellular()
            val payload = mapOf<String, Any?>(
                "wifiRssiDbm" to wifi.dbm,
                "wifiStatus" to wifi.status,
                "cellularDbm" to cellular.dbm,
                "cellularStatus" to cellular.status,
            )
            target.success(payload)
            mainHandler.postDelayed(this, POLL_INTERVAL_MS)
        }
    }

    init {
        channel.setStreamHandler(SafeStreamHandler(this))
    }

    fun capabilities(): Map<String, String> =
        mapOf("wifi" to wifiCapability(), "cellular" to cellularCapability())

    fun dispose() {
        channel.setStreamHandler(null)
        onCancel(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        mainHandler.removeCallbacks(poll)
        sink = events
        mainHandler.post(poll)
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        mainHandler.removeCallbacks(poll)
    }

    private fun wifiCapability(): String {
        val exists = wifiManager != null && context.hasFeature(PackageManager.FEATURE_WIFI)
        return if (exists) Status.AVAILABLE else Status.UNAVAILABLE_HARDWARE
    }

    private fun cellularCapability(): String {
        if (telephonyManager == null || !context.hasFeature(PackageManager.FEATURE_TELEPHONY)) {
            return Status.UNAVAILABLE_HARDWARE
        }
        // From API 29 TelephonyManager.getSignalStrength serves the reading and
        // documents no permission. Older versions need the cell list.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            !context.isGranted(Manifest.permission.ACCESS_FINE_LOCATION)
        ) {
            return Status.PERMISSION_REQUIRED
        }
        return Status.AVAILABLE
    }

    // getConnectionInfo is deprecated but still supported. Its replacement
    // needs ACCESS_NETWORK_STATE and a network callback for the same number.
    @Suppress("DEPRECATION")
    private fun readWifi(): Signal {
        val capability = wifiCapability()
        val manager = wifiManager
        if (capability != Status.AVAILABLE || manager == null) return Signal(null, capability)
        return try {
            val info: WifiInfo? = if (manager.isWifiEnabled) manager.connectionInfo else null
            signalOf(info?.rssi, MIN_WIFI_DBM)
        } catch (e: SecurityException) {
            Signal(null, Status.PERMISSION_REQUIRED)
        } catch (e: RuntimeException) {
            Signal(null, Status.OFFLINE_OR_UNAVAILABLE)
        }
    }

    private fun readCellular(): Signal {
        val capability = cellularCapability()
        val manager = telephonyManager
        if (capability != Status.AVAILABLE || manager == null) return Signal(null, capability)
        return try {
            val levels = ArrayList<Int>()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val strength = manager.signalStrength
                if (strength != null) {
                    for (cell in strength.cellSignalStrengths) levels.add(cell.dbm)
                }
            } else {
                addRegisteredCellLevels(manager, levels)
            }
            // Several radios can report at once (LTE with NR); show the strongest.
            val strongest = levels.filter { it >= MIN_CELL_DBM && it < 0 }.maxOrNull()
            signalOf(strongest, MIN_CELL_DBM)
        } catch (e: SecurityException) {
            Signal(null, Status.PERMISSION_REQUIRED)
        } catch (e: UnsupportedOperationException) {
            Signal(null, Status.UNAVAILABLE_HARDWARE)
        } catch (e: RuntimeException) {
            Signal(null, Status.OFFLINE_OR_UNAVAILABLE)
        }
    }

    // cellularCapability checks ACCESS_FINE_LOCATION first. The concrete types
    // are needed because CellInfo.getCellSignalStrength only exists from API 30.
    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun addRegisteredCellLevels(manager: TelephonyManager, levels: ArrayList<Int>) {
        val all = manager.allCellInfo ?: return
        val cells = all.filter { it.isRegistered }
        for (cell in cells.filterIsInstance<CellInfoLte>()) {
            levels.add(cell.cellSignalStrength.dbm)
        }
        for (cell in cells.filterIsInstance<CellInfoWcdma>()) {
            levels.add(cell.cellSignalStrength.dbm)
        }
        for (cell in cells.filterIsInstance<CellInfoGsm>()) {
            levels.add(cell.cellSignalStrength.dbm)
        }
        for (cell in cells.filterIsInstance<CellInfoCdma>()) {
            levels.add(cell.cellSignalStrength.dbm)
        }
    }

    private fun signalOf(dbm: Int?, minimum: Int): Signal {
        if (dbm == null || dbm < minimum || dbm >= 0) {
            return Signal(null, Status.OFFLINE_OR_UNAVAILABLE)
        }
        return Signal(dbm.toDouble(), Status.AVAILABLE)
    }

    private class Signal(val dbm: Double?, val status: String)
}
