package com.physsense.phys_sense

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.hardware.GeomagneticField
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.location.altitude.AltitudeConverter
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

/**
 * Positions from the system LocationManager, which never opens a dialog. Adds
 * height above sea level (Android 14 and later) and magnetic declination.
 */
internal class LocationPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) : EventChannel.StreamHandler, LocationListener {
    private val manager =
        context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val channel = EventChannel(messenger, CHANNEL_PREFIX + "location")
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null

    // Used on the worker thread only: it reads the geoid from disk.
    private var converter: Any? = null

    init {
        channel.setStreamHandler(SafeStreamHandler(this))
    }

    fun dispose() {
        channel.setStreamHandler(null)
        onCancel(null)
        worker.shutdown()
    }

    @SuppressLint("MissingPermission")
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val fine = context.isGranted(Manifest.permission.ACCESS_FINE_LOCATION)
        if (!fine && !context.isGranted(Manifest.permission.ACCESS_COARSE_LOCATION)) {
            events.error(Status.PERMISSION_REQUIRED, "Location is not allowed", null)
            return
        }
        val providers = providers(fine)
        if (providers.isEmpty()) {
            events.error(Status.UNAVAILABLE_HARDWARE, "No location provider", null)
            return
        }
        sink = events
        for (provider in providers) {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val request = LocationRequest.Builder(INTERVAL_MS)
                    .setQuality(LocationRequest.QUALITY_HIGH_ACCURACY)
                    .build()
                manager.requestLocationUpdates(
                    provider, request, context.mainExecutor, this,
                )
            } else {
                manager.requestLocationUpdates(
                    provider, INTERVAL_MS, 0f, this, Looper.getMainLooper(),
                )
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        manager.removeUpdates(this)
    }

    /** Fused positions already combine satellites, Wi-Fi and mobile masts. */
    private fun providers(fine: Boolean): List<String> {
        val all = manager.allProviders
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            all.contains(LocationManager.FUSED_PROVIDER)
        ) {
            return listOf(LocationManager.FUSED_PROVIDER)
        }
        val wanted = ArrayList<String>()
        if (fine) wanted.add(LocationManager.GPS_PROVIDER)
        wanted.add(LocationManager.NETWORK_PROVIDER)
        return wanted.filter { all.contains(it) }
    }

    override fun onLocationChanged(location: Location) {
        if (sink == null || worker.isShutdown) return
        worker.execute {
            val payload = payloadOf(location)
            mainHandler.post { sink?.success(payload) }
        }
    }

    // Abstract before Android 11, so leaving them out would crash there.
    override fun onProviderEnabled(provider: String) {
    }

    override fun onProviderDisabled(provider: String) {
    }

    @Deprecated("Called by the system before Android 10")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {
    }

    private fun payloadOf(location: Location): Map<String, Any?> {
        var altitude: Double? = if (location.hasAltitude()) location.altitude else null
        var verticalAccuracy: Double? = null
        if (altitude != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            location.hasVerticalAccuracy()
        ) {
            verticalAccuracy = location.verticalAccuracyMeters.toDouble()
        }
        var isMsl = false
        if (altitude != null &&
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            addSeaLevelAltitude(location)
        ) {
            altitude = location.mslAltitudeMeters
            isMsl = true
            if (location.hasMslAltitudeAccuracy()) {
                verticalAccuracy = location.mslAltitudeAccuracyMeters.toDouble()
            }
        }
        val field = GeomagneticField(
            location.latitude.toFloat(),
            location.longitude.toFloat(),
            (altitude ?: 0.0).toFloat(),
            location.time,
        )
        return mapOf(
            "latitude" to location.latitude,
            "longitude" to location.longitude,
            "accuracy" to
                if (location.hasAccuracy()) location.accuracy.toDouble() else null,
            "altitude" to altitude,
            "verticalAccuracy" to verticalAccuracy,
            "altitudeIsMsl" to isMsl,
            "declination" to field.declination.toDouble(),
            "timestamp" to location.time,
        )
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
    private fun addSeaLevelAltitude(location: Location): Boolean {
        if (location.hasMslAltitude()) return true
        return try {
            val existing = converter as? AltitudeConverter
            val current = existing ?: AltitudeConverter().also { converter = it }
            current.addMslAltitudeToLocation(context, location)
            location.hasMslAltitude()
        } catch (e: Exception) {
            false
        }
    }

    private companion object {
        const val INTERVAL_MS = 1000L
    }
}
