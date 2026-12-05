package com.pocketparty.ble

import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.os.Build
import android.content.pm.PackageManager
import android.content.Context
import android.os.ParcelUuid
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

class PocketPartyBLE(godot: Godot) : GodotPlugin(godot) {

    companion object {
        private val SERVICE_UUID: UUID = UUID.fromString("A7C30001-5A2B-4C9E-9D1A-8F0000000001")
        private val CHAR_UUID: UUID = UUID.fromString("A7C30002-5A2B-4C9E-9D1A-8F0000000001")
        private val CCCD_UUID: UUID = UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    }

    private val bluetoothManager: BluetoothManager by lazy {
        activity!!.getSystemService(Context.BLUETOOTH_SERVICE) as BluetoothManager
    }
    private val bluetoothAdapter: BluetoothAdapter? get() = bluetoothManager.adapter
    private var gattServer: BluetoothGattServer? = null
    private var localCharacteristic: BluetoothGattCharacteristic? = null
    private val subscribedCentrals = ConcurrentHashMap.newKeySet<BluetoothDevice>()
    private val remoteGatts = ConcurrentHashMap<String, BluetoothGatt>()
    private val mtuByAddress = ConcurrentHashMap<String, Int>()
    private val remoteChars = ConcurrentHashMap<String, BluetoothGattCharacteristic>()
    @Volatile private var opening = false
    @Volatile private var isStarted = false
    private val writes = mutableMapOf<String, java.util.ArrayDeque<ByteArray>>()
    private val busy = mutableSetOf<String>()
    private val notices = java.util.ArrayDeque<Pair<BluetoothDevice, ByteArray>>()
    private var notifying: BluetoothDevice? = null

    override fun getPluginName(): String = "PocketPartyBLE"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo("ble_ready", String::class.java),
        SignalInfo("on_ble_packet", ByteArray::class.java),
        SignalInfo("on_peer_found", Int::class.javaObjectType, String::class.java, Int::class.javaObjectType)
    )

    private fun permissions(): Array<String> =
        if (Build.VERSION.SDK_INT >= 31) arrayOf("android.permission.BLUETOOTH_SCAN", "android.permission.BLUETOOTH_ADVERTISE", "android.permission.BLUETOOTH_CONNECT")
        else arrayOf("android.permission.ACCESS_FINE_LOCATION")

    @Synchronized
    private fun finishOpening(message: String) {
        if (!opening) return
        opening = false
        if (message.isNotEmpty()) runCatching { stop_ble() }
        emitSignal("ble_ready", message)
    }

    @UsedByGodot
    fun prepare_ble() {
        val screen = activity ?: run { emitSignal("ble_ready", "Uygulama açıkken tekrar dene."); return }
        screen.runOnUiThread {
            if (opening) return@runOnUiThread
            opening = true
            val missing = permissions().filter { screen.checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
            if (missing.isNotEmpty()) screen.requestPermissions(missing.toTypedArray(), 4306)
            else openRadio()
        }
    }

    override fun onMainRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        if (requestCode != 4306 || !opening) return
        if (grantResults.isEmpty() || grantResults.any { it != PackageManager.PERMISSION_GRANTED }) {
            finishOpening("Bluetooth izni verilmedi. Tekrar dene veya uygulama ayarlarından izni aç.")
        } else openRadio()
    }

    private fun legacyLocationEnabled(): Boolean {
        val screen = activity ?: return false
        val location = screen.getSystemService(Context.LOCATION_SERVICE) as android.location.LocationManager
        return if (Build.VERSION.SDK_INT >= 28) location.isLocationEnabled else
            location.isProviderEnabled(android.location.LocationManager.GPS_PROVIDER) || location.isProviderEnabled(android.location.LocationManager.NETWORK_PROVIDER)
    }

    override fun onMainActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (requestCode != 4307 || !opening) return
        if (resultCode == android.app.Activity.RESULT_OK) openRadio()
        else finishOpening("Bluetooth açılmadı. Lobiye girmek için tekrar deneyebilirsin.")
    }

    @SuppressLint("MissingPermission")
    private fun openRadio() {
        try {
            val adapter = bluetoothAdapter
            when {
                adapter == null -> finishOpening("Bu cihazda Bluetooth bulunamadı.")
                !adapter.isEnabled -> activity?.startActivityForResult(android.content.Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE), 4307)
                adapter.bluetoothLeScanner == null -> finishOpening("Bu cihazda Bluetooth taraması kullanılamıyor.")
                Build.VERSION.SDK_INT in 23..30 && !legacyLocationEnabled() -> finishOpening("Yakındaki cihazları bulmak için cihaz ayarlarında Konum’u aç.")
                isStarted -> finishOpening("")
                adapter.bluetoothLeAdvertiser == null -> {
                    isStarted = true
                    startScanning(adapter)
                    finishOpening("")
                }
                else -> {
                    isStarted = true
                    startGattServer()
                    if (gattServer == null) finishOpening("Bluetooth yayını başlatılamadı.")
                    android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                        if (opening && isStarted) finishOpening("Bluetooth yanıt vermedi. Tekrar dene.")
                    }, 12000)
                }
            }
        } catch (e: RuntimeException) { finishOpening("Bluetooth açılamadı. İzinleri ve Bluetooth ayarını kontrol et.") }
    }

    @SuppressLint("MissingPermission")
    @UsedByGodot
    fun stop_ble() {
        if (!isStarted) return
        isStarted = false
        runCatching { bluetoothAdapter?.bluetoothLeScanner?.stopScan(scanCallback) }
        runCatching { bluetoothAdapter?.bluetoothLeAdvertiser?.stopAdvertising(advertiseCallback) }
        remoteGatts.values.forEach { runCatching { it.close() } }
        remoteGatts.clear()
        mtuByAddress.clear()
        synchronized(this) { writes.clear(); busy.clear(); notices.clear(); notifying = null }
        remoteChars.clear()
        subscribedCentrals.clear()
        runCatching { gattServer?.close() }
        gattServer = null
    }

    @SuppressLint("MissingPermission")
    @UsedByGodot
    fun send_ble_packet(packet: ByteArray) {
        if (packet.isEmpty()) return
        if (!isStarted) return
        try { sendFrames(packet) } catch (_: SecurityException) { stop_ble() }
    }

    override fun onMainDestroy() {
        opening = false
        stop_ble()
    }

    @SuppressLint("MissingPermission")
    @Synchronized
    private fun sendFrames(packet: ByteArray) {
        val localChar = localCharacteristic
        val server = gattServer
        if (localChar != null && server != null) {
            for (device in subscribedCentrals) {
                val maxBytes = (((mtuByAddress[device.address] ?: 23) - 3) / 16 * 16).coerceAtLeast(16)
                for (offset in packet.indices step maxBytes) {
                    if (notices.size >= 192) notices.removeFirst()
                    notices.addLast(device to packet.copyOfRange(offset, (offset + maxBytes).coerceAtMost(packet.size)))
                }
            }
        }
        pumpNotifications()
        for ((addr, gatt) in remoteGatts) {
            if (remoteChars[addr] == null) continue
            val queue = writes.getOrPut(addr) { java.util.ArrayDeque() }
            val batch = (((mtuByAddress[addr] ?: 23)-3)/16*16).coerceAtLeast(16)
            for (offset in packet.indices step batch) {
                if (queue.size >= 96) queue.removeFirst()
                queue.addLast(packet.copyOfRange(offset,(offset+batch).coerceAtMost(packet.size)))
            }
            pump(gatt)
        }
    }

    @SuppressLint("MissingPermission")
    @Synchronized
    private fun pump(gatt: BluetoothGatt) {
        val addr = gatt.device.address
        val queue = writes[addr] ?: return
        val ch = remoteChars[addr] ?: return
        if (queue.isEmpty() || addr in busy) return
        ch.writeType = BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        ch.value = queue.peekFirst()
        if (gatt.writeCharacteristic(ch)) {
            busy.add(addr)
            queue.removeFirst()
        }
    }

    @SuppressLint("MissingPermission")
    @Synchronized
    private fun pumpNotifications() {
        if (notifying != null) return
        val server = gattServer ?: return
        val ch = localCharacteristic ?: return
        while (notices.isNotEmpty()) {
            val (device, data) = notices.peekFirst()
            if (device !in subscribedCentrals) { notices.removeFirst(); continue }
            ch.value = data
            if (server.notifyCharacteristicChanged(device, ch, false)) {
                notices.removeFirst()
                notifying = device
            }
            return
        }
    }

    @SuppressLint("MissingPermission")
    private fun startGattServer() {
        val ctx = activity ?: return
        gattServer = bluetoothManager.openGattServer(ctx, gattServerCallback)
        val service = BluetoothGattService(SERVICE_UUID, BluetoothGattService.SERVICE_TYPE_PRIMARY)
        val ch = BluetoothGattCharacteristic(
            CHAR_UUID,
            BluetoothGattCharacteristic.PROPERTY_NOTIFY or BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE or BluetoothGattCharacteristic.PROPERTY_WRITE,
            BluetoothGattCharacteristic.PERMISSION_WRITE
        )
        ch.addDescriptor(BluetoothGattDescriptor(CCCD_UUID, BluetoothGattDescriptor.PERMISSION_WRITE or BluetoothGattDescriptor.PERMISSION_READ))
        localCharacteristic = ch
        service.addCharacteristic(ch)
        if (gattServer?.addService(service) != true) finishOpening("Bluetooth servisi başlatılamadı.")
    }

    @SuppressLint("MissingPermission")
    private fun startAdvertising(adapter: BluetoothAdapter) {
        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setConnectable(true)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .build()
        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(false)
            .addServiceUuid(ParcelUuid(SERVICE_UUID))
            .build()
        adapter.bluetoothLeAdvertiser?.startAdvertising(settings, data, advertiseCallback)
    }

    @SuppressLint("MissingPermission")
    private fun startScanning(adapter: BluetoothAdapter) {
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(SERVICE_UUID)).build()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        adapter.bluetoothLeScanner?.startScan(listOf(filter), settings, scanCallback)
    }

    private val advertiseCallback = object : AdvertiseCallback() {
        override fun onStartSuccess(settingsInEffect: AdvertiseSettings) { if (isStarted) finishOpening("") }
        override fun onStartFailure(errorCode: Int) { finishOpening("Bluetooth lobi yayını açılamadı (kod $errorCode).") }
    }

    private val scanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanFailed(errorCode: Int) { finishOpening("Bluetooth taraması açılamadı (kod $errorCode).") }
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            if (!isStarted) return
            val device = result.device ?: return
            val addr = device.address
            if (!remoteGatts.containsKey(addr)) {
                val name = device.name ?: "PocketParty"
                emitSignal("on_peer_found", addr.hashCode() and 0x7FFFFFFF, name, result.rssi)
                val ctx = activity ?: return
                val gatt = device.connectGatt(ctx, false, gattClientCallback, BluetoothDevice.TRANSPORT_LE)
                remoteGatts[addr] = gatt
            }
        }
    }

    private val gattClientCallback = object : BluetoothGattCallback() {
        @SuppressLint("MissingPermission")
        override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_CONNECTED) {
                if (!gatt.discoverServices()) gatt.disconnect()
            } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                val addr = gatt.device.address
                if (remoteGatts.remove(addr, gatt)) {
                    remoteChars.remove(addr)
                    synchronized(this@PocketPartyBLE) { writes.remove(addr); busy.remove(addr) }
                }
                gatt.close()
            }
        }

        @SuppressLint("MissingPermission")
        override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
            if (status == BluetoothGatt.GATT_SUCCESS) mtuByAddress[gatt.device.address] = mtu
        }

        override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
            val ch = gatt.getService(SERVICE_UUID)?.getCharacteristic(CHAR_UUID)
            val descriptor = ch?.getDescriptor(CCCD_UUID)
            if (status != BluetoothGatt.GATT_SUCCESS || ch == null || descriptor == null || !gatt.setCharacteristicNotification(ch,true)) {
                gatt.disconnect()
                return
            }
            descriptor.value = BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
            if (!gatt.writeDescriptor(descriptor)) gatt.disconnect()
        }

        @SuppressLint("MissingPermission")
        override fun onDescriptorWrite(gatt: BluetoothGatt, descriptor: BluetoothGattDescriptor, status: Int) {
            if (descriptor.uuid != CCCD_UUID) return
            if (status != BluetoothGatt.GATT_SUCCESS) { gatt.disconnect(); return }
            remoteChars[gatt.device.address] = descriptor.characteristic
            gatt.requestMtu(185)
        }

        override fun onCharacteristicWrite(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic, status: Int) {
            synchronized(this@PocketPartyBLE) {
                if (remoteGatts[gatt.device.address] != gatt) return
                busy.remove(gatt.device.address)
                pump(gatt)
            }
        }

        override fun onCharacteristicChanged(gatt: BluetoothGatt, characteristic: BluetoothGattCharacteristic) {
            val data = characteristic.value ?: return
            emitSignal("on_ble_packet", data)
        }
    }

    private val gattServerCallback = object : BluetoothGattServerCallback() {
        @SuppressLint("MissingPermission")
        override fun onServiceAdded(status: Int, service: BluetoothGattService) {
            if (!isStarted || !opening) return
            val adapter = bluetoothAdapter
            if (adapter == null || status != BluetoothGatt.GATT_SUCCESS) {
                finishOpening("Bluetooth lobi servisi açılamadı.")
                return
            }
            try {
                startScanning(adapter)
                startAdvertising(adapter)
            } catch (e: RuntimeException) { finishOpening("Bluetooth taraması veya yayını açılamadı.") }
        }
        override fun onMtuChanged(device: BluetoothDevice, mtu: Int) {
            mtuByAddress[device.address] = mtu
        }
        @SuppressLint("MissingPermission")
        override fun onCharacteristicWriteRequest(
            device: BluetoothDevice, requestId: Int, characteristic: BluetoothGattCharacteristic,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray?
        ) {
            if (value != null && value.isNotEmpty()) {
                emitSignal("on_ble_packet", value)
            }
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
            }
        }

        override fun onConnectionStateChange(device: BluetoothDevice, status: Int, newState: Int) {
            if (newState == BluetoothProfile.STATE_DISCONNECTED) synchronized(this@PocketPartyBLE) {
                subscribedCentrals.remove(device)
                if (notifying == device) notifying = null
                pumpNotifications()
            }
        }

        override fun onNotificationSent(device: BluetoothDevice, status: Int) {
            synchronized(this@PocketPartyBLE) {
                if (notifying == device) notifying = null
                pumpNotifications()
            }
        }

        override fun onDescriptorWriteRequest(
            device: BluetoothDevice, requestId: Int, descriptor: BluetoothGattDescriptor,
            preparedWrite: Boolean, responseNeeded: Boolean, offset: Int, value: ByteArray?
        ) {
            if (value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)) subscribedCentrals.add(device) else subscribedCentrals.remove(device)
            if (responseNeeded) {
                gattServer?.sendResponse(device, requestId, BluetoothGatt.GATT_SUCCESS, 0, null)
            }
        }
    }
}


