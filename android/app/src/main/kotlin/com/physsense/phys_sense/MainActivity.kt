package com.physsense.phys_sense

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var methods: MethodChannel? = null
    private var environment: EnvironmentSensorPlugin? = null
    private var acoustic: AcousticMeterPlugin? = null
    private var radio: RadioSignalPlugin? = null
    private var location: LocationPlugin? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val environmentPlugin = EnvironmentSensorPlugin(applicationContext, messenger)
        val acousticPlugin = AcousticMeterPlugin(applicationContext, messenger)
        val radioPlugin = RadioSignalPlugin(applicationContext, messenger)
        environment = environmentPlugin
        acoustic = acousticPlugin
        radio = radioPlugin
        location = LocationPlugin(applicationContext, messenger)

        val channel = MethodChannel(messenger, CHANNEL_PREFIX + "methods")
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getCapabilities") {
                val capabilities = HashMap<String, String>()
                capabilities.putAll(environmentPlugin.capabilities())
                capabilities.putAll(acousticPlugin.capabilities())
                capabilities.putAll(radioPlugin.capabilities())
                result.success(capabilities)
            } else if (call.method == "getSimulatedSources") {
                result.success(environmentPlugin.simulatedSources())
            } else {
                result.notImplemented()
            }
        }
        methods = channel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        methods?.setMethodCallHandler(null)
        methods = null
        environment?.dispose()
        environment = null
        acoustic?.dispose()
        acoustic = null
        radio?.dispose()
        radio = null
        location?.dispose()
        location = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
