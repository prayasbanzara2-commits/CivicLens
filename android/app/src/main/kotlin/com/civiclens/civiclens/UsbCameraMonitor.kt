package com.civiclens.civiclens

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Monitors external USB/OTG (UVC) cameras on Android and bridges attach/detach
 * events to Flutter so CivicLens can list external cameras and stop scanning
 * safely if a camera is unplugged.
 */
class UsbCameraMonitor(private val context: Context) : EventChannel.StreamHandler {
    private val usbManager = context.getSystemService(Context.USB_SERVICE) as? UsbManager
    private val cameraManager = context.getSystemService(Context.CAMERA_SERVICE) as? CameraManager

    private var eventSink: EventChannel.EventSink? = null
    private var receiverRegistered = false

    private val usbReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            val action = intent?.action ?: return
            if (action != UsbManager.ACTION_USB_DEVICE_ATTACHED &&
                action != UsbManager.ACTION_USB_DEVICE_DETACHED
            ) {
                return
            }

            val device = extractUsbDevice(intent)
            if (device != null && !isVideoCameraDevice(device)) {
                return
            }

            val eventType = if (action == UsbManager.ACTION_USB_DEVICE_ATTACHED) {
                "attached"
            } else {
                "detached"
            }

            eventSink?.success(
                mapOf(
                    "type" to eventType,
                    "device" to device?.let { serializeUsbDevice(it) },
                    "devices" to listExternalCameras()
                )
            )
        }
    }

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "listExternalCameras" -> result.success(listExternalCameras())
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(this)
    }

    fun listExternalCameras(): List<Map<String, Any?>> {
        val sources = mutableListOf<Map<String, Any?>>()
        val seenIds = mutableSetOf<String>()

        usbManager?.deviceList?.values
            ?.filter { isVideoCameraDevice(it) }
            ?.forEach { device ->
                val serialized = serializeUsbDevice(device)
                val id = serialized["id"] as String
                if (seenIds.add(id)) {
                    sources.add(serialized)
                }
            }

        // Also include any Camera2 external cameras not already matched via UsbManager.
        try {
            val manager = cameraManager ?: return sources
            for (cameraId in manager.cameraIdList) {
                val characteristics = manager.getCameraCharacteristics(cameraId)
                val facing = characteristics.get(CameraCharacteristics.LENS_FACING)
                if (facing == CameraCharacteristics.LENS_FACING_EXTERNAL) {
                    val id = "ext-cam-$cameraId"
                    if (sources.isEmpty() && seenIds.add(id)) {
                        sources.add(
                            mapOf(
                                "id" to id,
                                "name" to "External USB Camera ($cameraId)",
                                "cameraId" to cameraId,
                                "vendorId" to null,
                                "productId" to null
                            )
                        )
                    }
                }
            }
        } catch (_: Exception) {
            // Camera2 query can fail when camera permission has not been granted yet.
        }

        return sources
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
        registerReceiverIfNeeded()
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
        unregisterReceiverIfNeeded()
    }

    fun dispose() {
        eventSink = null
        unregisterReceiverIfNeeded()
    }

    private fun registerReceiverIfNeeded() {
        if (receiverRegistered) return
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(usbReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            context.registerReceiver(usbReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun unregisterReceiverIfNeeded() {
        if (!receiverRegistered) return
        try {
            context.unregisterReceiver(usbReceiver)
        } catch (_: IllegalArgumentException) {
            // Already unregistered.
        }
        receiverRegistered = false
    }

    private fun extractUsbDevice(intent: Intent): UsbDevice? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
        }
    }

    private fun isVideoCameraDevice(device: UsbDevice): Boolean {
        if (device.deviceClass == UsbConstants.USB_CLASS_VIDEO) {
            return true
        }
        for (i in 0 until device.interfaceCount) {
            if (device.getInterface(i).interfaceClass == UsbConstants.USB_CLASS_VIDEO) {
                return true
            }
        }
        return false
    }

    private fun serializeUsbDevice(device: UsbDevice): Map<String, Any?> {
        val label = device.productName?.takeIf { it.isNotBlank() }
            ?: device.manufacturerName?.takeIf { it.isNotBlank() }
            ?: "USB/OTG Camera"
        return mapOf(
            "id" to "usb-${device.vendorId}-${device.productId}-${device.deviceId}",
            "name" to label,
            "cameraId" to null,
            "vendorId" to device.vendorId,
            "productId" to device.productId
        )
    }

    companion object {
        const val METHOD_CHANNEL = "com.civiclens/usb_camera"
        const val EVENT_CHANNEL = "com.civiclens/usb_camera_events"
    }
}
