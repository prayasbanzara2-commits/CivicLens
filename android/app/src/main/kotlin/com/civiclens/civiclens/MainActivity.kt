package com.civiclens.civiclens

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var usbCameraMonitor: UsbCameraMonitor? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val monitor = UsbCameraMonitor(applicationContext)
        monitor.register(flutterEngine.dartExecutor.binaryMessenger)
        usbCameraMonitor = monitor
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        usbCameraMonitor?.dispose()
        usbCameraMonitor = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
