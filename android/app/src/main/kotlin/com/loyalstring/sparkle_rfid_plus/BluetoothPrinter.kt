package com.loyalstring.sparkle_rfid_plus

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.OutputStream
import java.nio.charset.Charset
import java.util.UUID
import java.util.concurrent.Executors

/// Paired Bluetooth ESC/POS printer used only for delivery challan print.
class BluetoothPrinter(
    private val context: Context,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "com.loyalstring.sparkle_rfid_plus/bluetooth_printer")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var socket: BluetoothSocket? = null
    private var output: OutputStream? = null

    fun attach() {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "bondedDevices" -> bondedDevices(result)
                "connect" -> connect(call.argument<String>("address").orEmpty(), result)
                "print" -> print(
                    call.argument<List<*>>("lines").orEmpty().mapNotNull { entry ->
                        (entry as? Map<*, *>)?.entries?.associate { it.key.toString() to it.value }
                    },
                    result,
                )
                "disconnect" -> {
                    disconnect()
                    result.success(true)
                }
                "isConnected" -> result.success(socket?.isConnected == true)
                else -> result.notImplemented()
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun bondedDevices(result: MethodChannel.Result) {
        if (!hasConnectPermission()) {
            result.error("permission", "Please grant Bluetooth permissions", null)
            return
        }
        val adapter = BluetoothAdapter.getDefaultAdapter()
        if (adapter == null) {
            result.error("unsupported", "Bluetooth not supported", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("disabled", "Please turn on Bluetooth", null)
            return
        }
        val devices = adapter.bondedDevices.orEmpty().map { device ->
            mapOf(
                "name" to (device.name ?: "Unknown"),
                "address" to device.address,
            )
        }
        result.success(devices)
    }

    @SuppressLint("MissingPermission")
    private fun connect(address: String, result: MethodChannel.Result) {
        if (address.isBlank()) {
            result.error("address", "Select printer device", null)
            return
        }
        if (!hasConnectPermission()) {
            result.error("permission", "Please grant Bluetooth permissions", null)
            return
        }
        val adapter = BluetoothAdapter.getDefaultAdapter()
        if (adapter == null) {
            result.error("unsupported", "Bluetooth not supported", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("disabled", "Please turn on Bluetooth", null)
            return
        }
        worker.execute {
            try {
                disconnect()
                Thread.sleep(300)
                adapter.cancelDiscovery()
                val device: BluetoothDevice = adapter.getRemoteDevice(address)
                val next = device.createRfcommSocketToServiceRecord(serialUuid)
                next.connect()
                socket = next
                output = next.outputStream
                main.post { result.success("Bluetooth printer connected") }
            } catch (error: Exception) {
                disconnect()
                main.post {
                    result.error("connect", error.message ?: "Bluetooth printer connection failed", null)
                }
            }
        }
    }

    private fun print(lines: List<Map<String, Any?>>, result: MethodChannel.Result) {
        val stream = output
        if (socket?.isConnected != true || stream == null) {
            result.error("printer", "Printer not connected", null)
            return
        }
        worker.execute {
            try {
                stream.write(byteArrayOf(0x1B, 0x40))
                for (line in lines) {
                    val align = when (line["align"] as? String) {
                        "center" -> 1
                        "right" -> 2
                        else -> 0
                    }
                    val large = line["large"] == true
                    stream.write(byteArrayOf(0x1B, 0x61, align.toByte()))
                    stream.write(
                        if (large) byteArrayOf(0x1D, 0x21, 0x11)
                        else byteArrayOf(0x1D, 0x21, 0x00),
                    )
                    val text = "${line["text"] ?: ""}\n"
                    stream.write(encode(text))
                }
                stream.write(byteArrayOf(0x1B, 0x61, 0x00))
                stream.write(byteArrayOf(0x1D, 0x21, 0x00))
                stream.write(byteArrayOf(0x1B, 0x64, 0x03))
                stream.flush()
                main.post { result.success("Printed successfully") }
            } catch (error: Exception) {
                main.post {
                    result.error("print", error.message ?: "Printing failed", null)
                }
            }
        }
    }

    private fun disconnect() {
        runCatching { output?.close() }
        runCatching { socket?.close() }
        output = null
        socket = null
    }

    private fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun encode(text: String): ByteArray {
        return runCatching { text.toByteArray(Charset.forName("GBK")) }
            .getOrElse { text.toByteArray(Charsets.ISO_8859_1) }
    }

    private companion object {
        val serialUuid: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }
}
