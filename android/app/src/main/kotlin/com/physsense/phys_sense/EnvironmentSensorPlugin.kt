package com.physsense.phys_sense

import android.Manifest
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/** Pressure, light, motion, steps, thermal state and battery temperature. */
internal class EnvironmentSensorPlugin(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    private val sensorManager =
        context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val streams = ArrayList<Pair<EventChannel, EventChannel.StreamHandler>>()

    init {
        val vector: (FloatArray) -> Map<String, Any?>? = { v ->
            if (v.size < 3) {
                null
            } else {
                mapOf(
                    "x" to v[0].toDouble(),
                    "y" to v[1].toDouble(),
                    "z" to v[2].toDouble(),
                )
            }
        }
        val ui = SensorManager.SENSOR_DELAY_UI
        val motionGap = MOTION_MIN_INTERVAL_NS

        addSensor(messenger, "pressure", Sensor.TYPE_PRESSURE, ui, 0L) { v ->
            mapOf("hPa" to v[0].toDouble())
        }
        addSensor(messenger, "light", Sensor.TYPE_LIGHT, ui, 0L) { v ->
            mapOf("lux" to v[0].toDouble())
        }
        addSensor(
            messenger, "accelerometer", Sensor.TYPE_ACCELEROMETER, MOTION_PERIOD_US, motionGap,
            toPayload = vector,
        )
        addSensor(
            messenger, "gyroscope", Sensor.TYPE_GYROSCOPE, MOTION_PERIOD_US, motionGap,
            toPayload = vector,
        )
        addSensor(
            messenger, "magnetometer", Sensor.TYPE_MAGNETIC_FIELD, MOTION_PERIOD_US, motionGap,
            withAccuracy = true, toPayload = vector,
        )
        addSensor(messenger, "steps", Sensor.TYPE_STEP_COUNTER, ui, 0L) { v ->
            mapOf("totalSteps" to v[0].toInt(), "cadence" to null)
        }
        addStream(messenger, "thermal", ThermalStreamHandler(context))
    }

    fun capabilities(): Map<String, String> {
        val hasThermalApi = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
        val thermal = if (hasThermalApi) Status.AVAILABLE else Status.RESTRICTED_BY_OS
        val hasBattery = batteryCelsius(readBatteryIntent(context)) != null
        val battery = if (hasBattery) Status.AVAILABLE else Status.UNAVAILABLE_HARDWARE
        return mapOf(
            "pressure" to sensorStatus(context, sensorManager, Sensor.TYPE_PRESSURE),
            "light" to sensorStatus(context, sensorManager, Sensor.TYPE_LIGHT),
            "accelerometer" to
                sensorStatus(context, sensorManager, Sensor.TYPE_ACCELEROMETER),
            "gyroscope" to sensorStatus(context, sensorManager, Sensor.TYPE_GYROSCOPE),
            "magnetometer" to
                sensorStatus(context, sensorManager, Sensor.TYPE_MAGNETIC_FIELD),
            "steps" to sensorStatus(context, sensorManager, Sensor.TYPE_STEP_COUNTER),
            "thermal" to thermal,
            "battery" to battery,
        )
    }

    /**
     * Motion sensors that the maker calculates in software. Android has no flag
     * for this, but such sensors name themselves, as in "oem-pseudo-gyro" from
     * vendor "virtual_gyro".
     */
    fun simulatedSources(): List<String> {
        val candidates = mapOf(
            "accelerometer" to Sensor.TYPE_ACCELEROMETER,
            "gyroscope" to Sensor.TYPE_GYROSCOPE,
            "magnetometer" to Sensor.TYPE_MAGNETIC_FIELD,
        )
        val result = ArrayList<String>()
        for ((name, type) in candidates) {
            val sensor = sensorManager.getDefaultSensor(type) ?: continue
            val description = sensor.name + " " + sensor.vendor
            if (description.contains("pseudo", ignoreCase = true) ||
                description.contains("virtual", ignoreCase = true)
            ) {
                result.add(name)
            }
        }
        return result
    }

    fun dispose() {
        for ((channel, handler) in streams) {
            channel.setStreamHandler(null)
            handler.onCancel(null)
        }
        streams.clear()
    }

    private fun addSensor(
        messenger: BinaryMessenger,
        name: String,
        sensorType: Int,
        samplingPeriod: Int,
        minIntervalNs: Long,
        withAccuracy: Boolean = false,
        toPayload: (FloatArray) -> Map<String, Any?>?,
    ) {
        val handler = SensorStreamHandler(
            context, sensorManager, sensorType, samplingPeriod, minIntervalNs, toPayload,
            withAccuracy,
        )
        addStream(messenger, name, handler)
    }

    private fun addStream(
        messenger: BinaryMessenger,
        name: String,
        handler: EventChannel.StreamHandler,
    ) {
        val channel = EventChannel(messenger, CHANNEL_PREFIX + name)
        channel.setStreamHandler(SafeStreamHandler(handler))
        streams.add(Pair(channel, handler))
    }

    private companion object {
        // 200 Hz, the most that Android gives without a special permission.
        const val MOTION_PERIOD_US = 5_000

        // The period is only a hint; a 400 Hz sensor would flood the app.
        const val MOTION_MIN_INTERVAL_NS = 3_500_000L
    }
}

private fun sensorStatus(context: Context, manager: SensorManager, type: Int): String {
    val sensor = manager.getDefaultSensor(type)
    if (type == Sensor.TYPE_STEP_COUNTER && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        // getDefaultSensor may return null until the permission is granted, so
        // the feature flag decides whether the hardware exists.
        val exists = sensor != null ||
            context.hasFeature(PackageManager.FEATURE_SENSOR_STEP_COUNTER)
        if (exists && !context.isGranted(Manifest.permission.ACTIVITY_RECOGNITION)) {
            return Status.PERMISSION_REQUIRED
        }
    }
    return if (sensor != null) Status.AVAILABLE else Status.UNAVAILABLE_HARDWARE
}

private class SensorStreamHandler(
    private val context: Context,
    private val sensorManager: SensorManager,
    private val sensorType: Int,
    private val samplingPeriod: Int,
    private val minIntervalNs: Long,
    private val toPayload: (FloatArray) -> Map<String, Any?>?,
    private val withAccuracy: Boolean,
) : EventChannel.StreamHandler, SensorEventListener {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private var lastTimestampNs = 0L

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val status = sensorStatus(context, sensorManager, sensorType)
        if (status != Status.AVAILABLE) {
            events.error(status, "Sensor type $sensorType cannot be read", null)
            return
        }
        val sensor = sensorManager.getDefaultSensor(sensorType)
        if (sensor == null) {
            events.error(Status.UNAVAILABLE_HARDWARE, "No sensor of type $sensorType", null)
            return
        }
        sink = events
        lastTimestampNs = 0L
        if (!sensorManager.registerListener(this, sensor, samplingPeriod, mainHandler)) {
            onCancel(null)
            events.error(Status.RESTRICTED_BY_OS, "Sensor could not be enabled", null)
        }
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        sensorManager.unregisterListener(this)
    }

    override fun onSensorChanged(event: SensorEvent) {
        val target = sink ?: return
        // event.values is reused by the system; toPayload copies out of it now.
        val values = event.values
        if (values.isEmpty()) return
        for (value in values) {
            if (value.isNaN() || value.isInfinite()) return
        }
        if (minIntervalNs > 0L && lastTimestampNs != 0L) {
            val elapsed = event.timestamp - lastTimestampNs
            if (elapsed >= 0L && elapsed < minIntervalNs) return
        }
        val payload = toPayload(values) ?: return
        lastTimestampNs = event.timestamp
        target.success(
            if (withAccuracy) payload + ("accuracy" to event.accuracy) else payload,
        )
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
    }
}

/** Sends the current state at once, then whenever severity or temperature changes. */
private class ThermalStreamHandler(
    private val context: Context,
) : EventChannel.StreamHandler {
    private val powerManager =
        context.getSystemService(Context.POWER_SERVICE) as PowerManager
    private var sink: EventChannel.EventSink? = null
    private var receiver: BroadcastReceiver? = null
    private var thermalListener: PowerManager.OnThermalStatusChangedListener? = null
    private var severity = "unknown"
    private var celsius: Double? = null

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        sink = events

        val batteryReceiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                update(severity, batteryCelsius(intent))
            }
        }
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        val sticky: Intent? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(
                    batteryReceiver, filter, Context.RECEIVER_NOT_EXPORTED,
                )
            } else {
                context.registerReceiver(batteryReceiver, filter)
            }
        receiver = batteryReceiver

        celsius = batteryCelsius(sticky)
        severity = "unknown"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            severity = severityName(powerManager.currentThermalStatus)
            val listener = PowerManager.OnThermalStatusChangedListener { status ->
                update(severityName(status), celsius)
            }
            // This overload delivers on the main thread.
            powerManager.addThermalStatusListener(listener)
            thermalListener = listener
        }
        send()
    }

    override fun onCancel(arguments: Any?) {
        stop()
    }

    private fun stop() {
        sink = null
        val registeredReceiver = receiver
        receiver = null
        if (registeredReceiver != null) context.unregisterReceiver(registeredReceiver)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val listener = thermalListener
            thermalListener = null
            if (listener != null) powerManager.removeThermalStatusListener(listener)
        }
    }

    private fun update(newSeverity: String, newCelsius: Double?) {
        if (newSeverity == severity && newCelsius == celsius) return
        severity = newSeverity
        celsius = newCelsius
        send()
    }

    private fun send() {
        val payload = mapOf<String, Any?>("severity" to severity, "batteryCelsius" to celsius)
        sink?.success(payload)
    }

    private fun severityName(status: Int): String = when (status) {
        PowerManager.THERMAL_STATUS_NONE -> "nominal"
        PowerManager.THERMAL_STATUS_LIGHT -> "light"
        PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
        PowerManager.THERMAL_STATUS_SEVERE -> "severe"
        PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
        PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
        PowerManager.THERMAL_STATUS_SHUTDOWN -> "emergency"
        else -> "unknown"
    }
}

/** Reads the sticky battery broadcast without registering a receiver. */
private fun readBatteryIntent(context: Context): Intent? =
    context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))

private fun batteryCelsius(intent: Intent?): Double? {
    if (intent == null) return null
    val tenths = intent.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, Int.MIN_VALUE)
    // Outside -40..120 °C is a driver placeholder, not a battery temperature.
    return if (tenths in -400..1200) tenths / 10.0 else null
}
