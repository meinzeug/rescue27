@file:Suppress("DEPRECATION", "OVERRIDE_DEPRECATION")
package org.rescue27.app

import android.Manifest.permission.*
import android.annotation.SuppressLint
import android.bluetooth.*
import android.bluetooth.le.*
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.net.wifi.aware.*
import android.os.*
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.net.Inet4Address
import java.util.ArrayDeque
import java.util.UUID

/** Only random aliases and the application service UUID are advertised.
 * The Dart peer protocol authenticates both endpoints before transferring data. */
@SuppressLint("MissingPermission")
class MainActivity : FlutterActivity() {
    private val handler=Handler(Looper.getMainLooper())
    private lateinit var channel: MethodChannel
    private val nsd by lazy { getSystemService(Context.NSD_SERVICE) as NsdManager }
    private var registration: NsdManager.RegistrationListener?=null
    private var discovery: NsdManager.DiscoveryListener?=null
    private val pending=ArrayDeque<NsdServiceInfo>()
    private var resolving=false
    private var running=false
    private var alias=""
    private var interval=15
    private var wantsBle=false
    private var prompting=false
    private var scanning=false
    private var canAdvertise=false
    private var localPort=0
    private val serviceType="_rescue27._tcp."
    private val manager by lazy { getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager }
    private val adapter get()=manager?.adapter
    private val serviceId=UUID.fromString("6a7f51c7-8abc-4573-b78e-76965ae17127")
    private val dataId=UUID.fromString("c1a158bf-6102-4c15-a5ef-f544fb9a5127")
    private val cccd=UUID.fromString("00002902-0000-1000-8000-00805f9b34fb")
    private val connections=mutableMapOf<String,Pipe>()
    private val starting=mutableSetOf<String>()
    private val packetLimits=mutableMapOf<String,Int>()
    private var server:BluetoothGattServer?=null
    private var peripheral:BluetoothGattCharacteristic?=null
    private var aware: Direct?=null
    private var visible = false
    internal fun userVisible() = visible && !isDestroyed && !isFinishing
    private var locationShare: LocationShareBridge? = null
    private var callAudio: CallAudioBridge? = null
    private var callCamera: CallCameraBridge? = null
    private val mediaPermission get() = callAudio?.asking == true || callCamera?.asking == true
    private var background = false
    private var pendingBackground: MethodChannel.Result? = null
    private val startTimeout = Runnable {
        if (pendingBackground != null) {
            endBackground("Android hat den Start nicht bestätigt.")
        }
    }

    // Leave the rest of Android's back gesture untouched. Only the marked
    // middle section of the left edge belongs to the mode switch.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val root = window.decorView
            root.addOnLayoutChangeListener { view, _, _, _, _, _, _, _, _ ->
                val density = view.resources.displayMetrics.density
                val center = view.height / 2
                val half = (84 * density).toInt().coerceAtMost(center)
                val width = (32 * density).toInt().coerceAtMost(view.width)
                if (width > 0 && half > 0) {
                    view.systemGestureExclusionRects = listOf(
                        android.graphics.Rect(0, center - half, width, center + half)
                    )
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        visible = true
        if (::channel.isInitialized) {
            channel.invokeMethod("visibility", mapOf("suspended" to false))
        }
    }

    override fun onResume() {
        super.onResume()
        callAudio?.resume()
        callCamera?.resume()
    }

    override fun onPause() {
        val ownDialog = mediaPermission
        callAudio?.pause(ownDialog)
        callCamera?.pause(ownDialog)
        super.onPause()
    }

    override fun onStop() {
        visible = false
        callAudio?.stop()
        callCamera?.stop()
        if (!background) suspendRadios()
        super.onStop()
    }

    private fun suspendRadios() {
        if (::channel.isInitialized) {
            channel.invokeMethod("visibility", mapOf("suspended" to true))
        }
        shutdown()
    }

    internal fun networkSessionAlive() = running && background && !isDestroyed && !isFinishing
    internal fun canPromoteRadio() = running && visible && pendingBackground != null && !isFinishing && !isDestroyed

    internal fun backgroundExchange() {
        if (!visible && networkSessionAlive()) emit("serviceTick")
    }

    internal fun backgroundChanged(enabled: Boolean, text: String) {
        if (!enabled && !background && pendingBackground == null) return
        handler.removeCallbacks(startTimeout)
        background = enabled
        val state = mapOf("active" to enabled, "text" to text)
        val result = pendingBackground
        pendingBackground = null
        result?.success(state)
        if (running) channel.invokeMethod("backgroundState", state)
        if (!enabled && !visible && running) suspendRadios()
    }

    private fun endBackground(message: String = "Hintergrundbetrieb aus.") {
        if (VillageRadioService.owner?.get() === this) {
            VillageRadioService.owner = null
            runCatching { stopService(Intent(this,VillageRadioService::class.java)) }
        }
        backgroundChanged(false,message)
    }

    private fun requestBackground(enable: Boolean, result: MethodChannel.Result) {
        fun reply(active: Boolean, message: String) {
            result.success(mapOf("active" to active, "text" to message))
        }
        if (!enable) {
            endBackground()
            reply(false, "Hintergrundbetrieb aus.")
            return
        }
        if (background) {
            reply(true,"Hintergrundbetrieb aktiv.")
            return
        }
        if (!visible || !running || isFinishing || isDestroyed) {
            reply(false, "Öffne die App und aktiviere zuerst den lokalen Funk.")
            return
        }
        if (mediaPermission || prompting || pendingBackground != null || locationShare?.pending == true) {
            reply(false,"Bestätige zuerst die laufende Freigabe.")
            return
        }
        pendingBackground = result
        if (Build.VERSION.SDK_INT >= 33 && !granted(POST_NOTIFICATIONS)) {
            runCatching { requestPermissions(arrayOf(POST_NOTIFICATIONS),2728) }
                .onFailure { endBackground("Mitteilungsfreigabe nicht verfügbar.") }
            return
        }
        promoteRadio()
    }

    private fun promoteRadio() {
        if (!canPromoteRadio()) {
            endBackground("Zum Starten die App öffnen.")
            return
        }
        try {
            if (!VillageRadioService.notificationsAvailable(this)) {
                endBackground("Mitteilungen sind gesperrt. Hintergrundbetrieb bleibt aus.")
                return
            }
            VillageRadioService.owner = WeakReference(this)
            handler.postDelayed(startTimeout,8000L)
            startForegroundService(Intent(this,VillageRadioService::class.java)
                .setAction(VillageRadioService.START))
        } catch (_: RuntimeException) {
            endBackground("Android hat den Hintergrundbetrieb nicht zugelassen.")
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val mayRequestMedia = {
            !prompting && !mediaPermission && pendingBackground == null && locationShare?.pending != true
        }
        callAudio = CallAudioBridge(this, messenger, mayRequestMedia)
        callCamera = CallCameraBridge(this, messenger, mayRequestMedia)
        locationShare = LocationShareBridge(this, messenger) {
            !prompting && !mediaPermission && pendingBackground == null
        }
        channel=MethodChannel(flutterEngine.dartExecutor.binaryMessenger,"org.rescue27.app/radio")
        channel.setMethodCallHandler { call,result ->
            when(call.method){
                "background" -> requestBackground(call.argument<Boolean>("enabled")==true,result)
                "start"->{
                    val requested=call.argument<String>("alias")!!
                    val pause=call.argument<Boolean>("paused")==true
                    if(pause || requested!=alias) shutdown()
                    if(!pause && (visible || background)){
                        running=true
                        alias=requested
                        localPort=call.argument<Int>("port") ?: 0
                        interval=call.argument<Int>("gap") ?: 15
                        if(localPort!=0 && registration==null) register()
                        if(discovery==null) discover()
                        wantsBle=call.argument<Boolean>("ble")==true
                        if(wantsBle) permission(call.argument<Boolean>("prompt")==true)
                    }else if(!visible && !background) {
                        channel.invokeMethod("visibility",mapOf("suspended" to true))
                    }
                    result.success(null)
                }
                "power"->{
                    val status=registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
                    val level=status?.getIntExtra(BatteryManager.EXTRA_LEVEL,-1) ?: -1
                    val scale=status?.getIntExtra(BatteryManager.EXTRA_SCALE,100) ?: 100
                    val plugged=(status?.getIntExtra(BatteryManager.EXTRA_PLUGGED,0) ?: 0)!=0
                    result.success(mapOf("battery" to if(level>=0 && scale>0)level*100/scale else -1,
                        "charging" to plugged, "aware" to awareAvailable()))
                }
                "write"->{
                    val id=call.argument<String>("id")!!
                    val bytes=call.argument<ByteArray>("bytes")!!
                    val accepted=connections[id]?.enqueue(bytes)==true
                    if(accepted) result.success(null) else result.error("link","Verbindung unterbrochen",null)
                }
                "close"->{connections[call.argument<String>("id")]?.end();result.success(null)}
                "stop"->{shutdown();result.success(null)}
                else->result.notImplemented()
            }
        }
    }

    private fun emit(event:String,vararg fields:Pair<String,Any>){
        if(running)channel.invokeMethod(event,mapOf(*fields))
    }
    private fun status(text:String)=emit("status","text" to text)
    private fun supportsAware()=Build.VERSION.SDK_INT>=33 && packageManager.hasSystemFeature(PackageManager.FEATURE_WIFI_AWARE)
    private fun awareAvailable()=supportsAware() && runCatching{
        getSystemService(WifiAwareManager::class.java)?.isAvailable==true
    }.getOrDefault(false)
    private fun granted(permission:String)=checkSelfPermission(permission)==PackageManager.PERMISSION_GRANTED

    private fun register(){
        val listener=object : NsdManager.RegistrationListener{
            override fun onRegistrationFailed(s:NsdServiceInfo,e:Int)=Unit
            override fun onUnregistrationFailed(s:NsdServiceInfo,e:Int)=Unit
            override fun onServiceRegistered(s:NsdServiceInfo)=Unit
            override fun onServiceUnregistered(s:NsdServiceInfo)=Unit
        }
        runCatching{
            nsd.registerService(NsdServiceInfo().apply{serviceName=alias;serviceType=this@MainActivity.serviceType;port=localPort},
                NsdManager.PROTOCOL_DNS_SD,listener)
            registration=listener
        }.onFailure{status("Lokales WLAN nicht verfügbar")}
    }

    private fun discover(){
        if(!running)return
        val listener=object:NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(t:String)=Unit
            override fun onDiscoveryStopped(t:String)=Unit
            override fun onStartDiscoveryFailed(t:String,e:Int)=Unit
            override fun onStopDiscoveryFailed(t:String,e:Int)=Unit
            override fun onServiceLost(s:NsdServiceInfo)=Unit
            override fun onServiceFound(s:NsdServiceInfo){handler.post{
                if(running && s.serviceName.startsWith("r27-") && s.serviceName!=alias && pending.size<24){
                    pending.add(s);resolveNext()
                }
            }}
        }
        runCatching{nsd.discoverServices(serviceType,NsdManager.PROTOCOL_DNS_SD,listener); discovery=listener}
        handler.postDelayed({
            if(discovery===listener){
                runCatching{nsd.stopServiceDiscovery(listener)}
                discovery=null
                discover()
            }
        },maxOf(15,interval)*1000L)
    }

    private fun resolveNext(){
        if(resolving || !running || pending.isEmpty())return
        resolving=true
        val request=pending.removeFirst()
        val callback=object:NsdManager.ResolveListener{
            override fun onResolveFailed(s:NsdServiceInfo,e:Int){handler.post{resolving=false;resolveNext()}}
            override fun onServiceResolved(s:NsdServiceInfo){handler.post{
                val host=s.host
                if(host is Inet4Address && s.port>0)emit("found","host" to (host.hostAddress ?: ""),"port" to s.port,"name" to s.serviceName)
                resolving=false;resolveNext()
            }}
        }
        runCatching{nsd.resolveService(request,callback)}.onFailure{resolving=false}
    }

    private fun permission(prompt:Boolean){
        val required=if(Build.VERSION.SDK_INT>=31)listOf(BLUETOOTH_SCAN,BLUETOOTH_CONNECT,BLUETOOTH_ADVERTISE) else listOf(ACCESS_FINE_LOCATION)
        val all=if(supportsAware())required+NEARBY_WIFI_DEVICES else required
        val needed=all.filter{checkSelfPermission(it)!=PackageManager.PERMISSION_GRANTED}
        if(needed.isNotEmpty() && prompt && !prompting && !mediaPermission){
            prompting=true
            runCatching{requestPermissions(needed.toTypedArray(),2727)}.onFailure{prompting=false}
        }
        // A missing grant or failed Wi-Fi Aware attach must never take down
        // ordinary WLAN discovery or a working Bluetooth connection.
        if(awareAvailable() && NEARBY_WIFI_DEVICES !in needed) {
            if(aware==null){
                val direct=Direct()
                aware=direct
                runCatching{direct.attach()}.onFailure{if(aware===direct)aware=null}
            }
        }else if(Build.VERSION.SDK_INT>=33){
            runCatching{aware?.stop()};aware=null
        }
        canAdvertise=Build.VERSION.SDK_INT<31 || BLUETOOTH_ADVERTISE !in needed
        val centralAllowed=if(Build.VERSION.SDK_INT>=31)
            BLUETOOTH_SCAN !in needed && BLUETOOTH_CONNECT !in needed
        else ACCESS_FINE_LOCATION !in needed
        if(centralAllowed){
            runCatching{beginBluetooth()}.onFailure{
                stopBluetooth()
                status("Bluetooth nicht verfügbar · WLAN bleibt aktiv")
            }
        }else{
            stopBluetooth()
            status("Bluetooth nicht freigegeben · WLAN bleibt aktiv")
        }
    }
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,results:IntArray){
        super.onRequestPermissionsResult(code,permissions,results)
        if(code==2727){
            prompting=false
            if(running && wantsBle)permission(false)
        }
        if(code==2728 && pendingBackground!=null){
            if(Build.VERSION.SDK_INT>=33 && !granted(POST_NOTIFICATIONS)) {
                endBackground("Keine sichtbare Mitteilung erlaubt. Hintergrundbetrieb bleibt aus.")
            }else promoteRadio()
        }
        if(code==LocationShareBridge.REQUEST) locationShare?.permissionResult()
        if (code == CallAudioBridge.REQUEST || code == CallCameraBridge.REQUEST) {
            val accepted = results.firstOrNull() == PackageManager.PERMISSION_GRANTED
            if (code == CallAudioBridge.REQUEST) callAudio?.permissionResult(accepted)
            else callCamera?.permissionResult(accepted)
        }
    }

    /** Bounded queues. Only one GATT write or notification is in flight per link. */
    private abstract inner class Pipe(val id:String,var frameSize:Int=20){
        val queue=ArrayDeque<ByteArray>()
        var busy=false
        var opened=false
        var closed=false
        fun open(){
            if(!running || opened || closed)return
            connections[id]=this;opened=true;emit("open","id" to id)
        }
        fun enqueue(bytes:ByteArray):Boolean{
            if(closed || bytes.size>20000 || queue.size*frameSize>100000){end();return false}
            var start=0
            while(start<bytes.size){
                val stop=minOf(start+frameSize,bytes.size)
                queue.add(bytes.copyOfRange(start,stop));start=stop
            }
            next();return !closed
        }
        fun next(){
            if(closed || busy || queue.isEmpty())return
            busy=true
            if(!runCatching{transmit(queue.removeFirst())}.getOrDefault(false)){end()}
        }
        fun completed(ok:Boolean){
            if(closed)return
            if(!ok){end();return}
            busy=false;next()
        }
        fun receive(bytes:ByteArray){if(opened && !closed)emit("chunk","id" to id,"bytes" to bytes)}
        fun end(){
            if(closed)return
            closed=true;queue.clear()
            if(connections[id]===this)connections.remove(id)
            if(opened)emit("closed","id" to id)
            runCatching{release()}
        }
        abstract fun transmit(bytes:ByteArray):Boolean
        abstract fun release()
    }

    private inner class Central(val device:BluetoothDevice):Pipe("c:"+device.address){
        var gatt:BluetoothGatt?=null
        var characteristic:BluetoothGattCharacteristic?=null
        private var discovering=false
        fun connect(){
            connections[id]=this
            gatt=device.connectGatt(this@MainActivity,false,callback,BluetoothDevice.TRANSPORT_LE)
            handler.postDelayed({if(!opened)end()},22000)
        }
        fun discoverAttributes(g:BluetoothGatt){
            if(closed || discovering)return
            discovering=true
            if(!g.discoverServices())end()
        }
        override fun transmit(bytes:ByteArray):Boolean{
            val c=characteristic?:return false
            c.writeType=BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            c.value=bytes
            return gatt?.writeCharacteristic(c)==true
        }
        override fun release(){
            starting.remove(id)
            gatt?.disconnect();gatt?.close()
        }
        val callback=object:BluetoothGattCallback(){
            override fun onConnectionStateChange(g:BluetoothGatt,status:Int,state:Int){handler.post{
                if(closed)return@post
                if(state==BluetoothProfile.STATE_CONNECTED && running && status==0){
                    if(!g.requestMtu(247))discoverAttributes(g)
                    // Some older peripherals never report MTU negotiation.
                    handler.postDelayed({discoverAttributes(g)},1800)
                }else end()
            }}
            override fun onMtuChanged(g:BluetoothGatt,mtu:Int,status:Int){handler.post{
                if(status==0)frameSize=(mtu-3).coerceIn(20,244)
                discoverAttributes(g)
            }}
            override fun onServicesDiscovered(g:BluetoothGatt,status:Int){handler.post{
                val c=g.getService(serviceId)?.getCharacteristic(dataId)
                val d=c?.getDescriptor(cccd)
                if(!closed && c!=null && d!=null && g.setCharacteristicNotification(c,true)){
                    characteristic=c
                    d.value=BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    if(!g.writeDescriptor(d))end()
                }else end()
            }}
            override fun onDescriptorWrite(g:BluetoothGatt,d:BluetoothGattDescriptor,status:Int){handler.post{
                if(status==0 && running)open() else end()
            }}
            override fun onCharacteristicWrite(g:BluetoothGatt,c:BluetoothGattCharacteristic,status:Int){handler.post{completed(status==0)}}
            override fun onCharacteristicChanged(g:BluetoothGatt,c:BluetoothGattCharacteristic){
                val bytes=c.value?.clone()?:return
                handler.post{receive(bytes)}
            }
        }
    }

    private inner class Peripheral(val device:BluetoothDevice):Pipe("p:"+device.address,packetLimits[device.address]?:20){
        override fun transmit(bytes:ByteArray):Boolean{
            val c=peripheral?:return false
            return if(Build.VERSION.SDK_INT>=33){
                server?.notifyCharacteristicChanged(device,c,false,bytes)==0
            }else{
                c.value=bytes;server?.notifyCharacteristicChanged(device,c,false)==true
            }
        }
        override fun release(){server?.cancelConnection(device)}
    }

    private val incoming=object:BluetoothGattServerCallback(){
        override fun onServiceAdded(status:Int,s:BluetoothGattService){handler.post{
            if(status==0 && running && canAdvertise)advertise()
        }}
        override fun onConnectionStateChange(d:BluetoothDevice,status:Int,state:Int){handler.post{
            if(state==BluetoothProfile.STATE_DISCONNECTED){
                packetLimits.remove(d.address)
                connections["p:"+d.address]?.end()
            }
        }}
        override fun onMtuChanged(d:BluetoothDevice,mtu:Int){handler.post{
            val limit=(mtu-3).coerceIn(20,244)
            packetLimits[d.address]=limit
            connections["p:"+d.address]?.frameSize=limit
        }}
        override fun onDescriptorWriteRequest(d:BluetoothDevice,request:Int,desc:BluetoothGattDescriptor,
            prepared:Boolean,response:Boolean,offset:Int,value:ByteArray){handler.post{
            val ok=desc.uuid==cccd && !prepared && offset==0 && running
            if(response)server?.sendResponse(d,request,if(ok)0 else BluetoothGatt.GATT_FAILURE,0,null)
            if(ok){
                val key="p:"+d.address
                if(value.contentEquals(BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE)){
                    if(connections[key]==null && connections.size<14)Peripheral(d).open()
                }else connections[key]?.end()
            }
        }}
        override fun onCharacteristicWriteRequest(d:BluetoothDevice,request:Int,c:BluetoothGattCharacteristic,
            prepared:Boolean,response:Boolean,offset:Int,value:ByteArray){handler.post{
            val link=connections["p:"+d.address]
            val ok=c.uuid==dataId && link!=null && !prepared && offset==0 && value.size<=512
            if(response)server?.sendResponse(d,request,if(ok)0 else BluetoothGatt.GATT_FAILURE,0,null)
            if(ok)link?.receive(value)
        }}
        override fun onNotificationSent(d:BluetoothDevice,status:Int){handler.post{connections["p:"+d.address]?.completed(status==0)}}
    }
    private val advertCallback=object:AdvertiseCallback(){
        override fun onStartFailure(code:Int){handler.post{status("Bluetooth-Suche aktiv · Senden eingeschränkt")}}
    }
    private fun advertise(){
        val config=AdvertiseSettings.Builder().setConnectable(true).setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_POWER).build()
        val data=AdvertiseData.Builder().setIncludeDeviceName(false).addServiceUuid(ParcelUuid(serviceId)).build()
        runCatching{adapter?.bluetoothLeAdvertiser?.startAdvertising(config,data,advertCallback)}
    }
    private val scan=object:ScanCallback(){
        override fun onScanResult(type:Int,r:ScanResult){handler.post{
            if(!running || !wantsBle || !scanning || connections.size>=14 || starting.size>=8)return@post
            if(Build.VERSION.SDK_INT>=31 && !granted(BLUETOOTH_CONNECT))return@post
            val key="c:"+r.device.address
            if(key !in connections && starting.add(key)){
                runCatching{Central(r.device).connect()}.onFailure{connections[key]?.end();starting.remove(key)}
            }
        }}
        override fun onScanFailed(code:Int){handler.post{status("Bluetooth-Suche nicht verfügbar · WLAN bleibt aktiv")}}
    }
    private val scanLoop=object:Runnable{
        override fun run(){
            if(!running || !wantsBle || !scanning)return
            runCatching{
                val scanner=adapter?.bluetoothLeScanner ?:run{scanning=false;return}
                val filter=ScanFilter.Builder().setServiceUuid(ParcelUuid(serviceId)).build()
                val settings=ScanSettings.Builder().setScanMode(if(interval<=5)ScanSettings.SCAN_MODE_BALANCED else ScanSettings.SCAN_MODE_LOW_POWER).build()
                scanner.startScan(listOf(filter),settings,scan)
                handler.postDelayed({runCatching{scanner.stopScan(scan)}},minOf(9000L,interval*600L))
                handler.postDelayed(this,maxOf(10000L,interval*1000L))
            }.onFailure{scanning=false}
        }
    }
    private fun beginBluetooth(){
        if(adapter?.isEnabled!=true){stopBluetooth();status("Bluetooth aus · WLAN bleibt aktiv");return}
        if(server==null && canAdvertise){
            server=manager?.openGattServer(this,incoming)
            val s=BluetoothGattService(serviceId,BluetoothGattService.SERVICE_TYPE_PRIMARY)
            val c=BluetoothGattCharacteristic(dataId,BluetoothGattCharacteristic.PROPERTY_WRITE or
                BluetoothGattCharacteristic.PROPERTY_NOTIFY,BluetoothGattCharacteristic.PERMISSION_WRITE)
            c.addDescriptor(BluetoothGattDescriptor(cccd,BluetoothGattDescriptor.PERMISSION_READ or BluetoothGattDescriptor.PERMISSION_WRITE))
            peripheral=c;s.addCharacteristic(c);server?.addService(s)
        }
        if(!scanning){scanning=true;scanLoop.run()}
        status(if(canAdvertise)"Bluetooth und WLAN aktiv" else "WLAN und Bluetooth-Suche aktiv · Sichtbarkeit eingeschränkt")
    }

    private fun stopBluetooth(){
        handler.removeCallbacks(scanLoop)
        scanning=false
        connections.values.filterNot{it.id.startsWith("a:")}.toList().forEach{it.end()}
        starting.clear();packetLimits.clear()
        runCatching{adapter?.bluetoothLeScanner?.stopScan(scan)}
        runCatching{adapter?.bluetoothLeAdvertiser?.stopAdvertising(advertCallback)}
        runCatching{server?.close()};server=null;peripheral=null
    }


    /** Wi-Fi Aware discovery messages provide an additional low-volume channel
     * on Android 13+. Each fragmented write waits for the platform result.
     * Receiver delivery still requires the separate encrypted application ACK. */
    @android.annotation.TargetApi(33)
    private inner class Direct {
        var handle:WifiAwareSession?=null
        private val sessions=mutableListOf<DiscoverySession>()
        private val transactions=mutableMapOf<Int,Air>()
        private var nextId=0
        private val service="org.rescue27.app"
        fun attach(){
            val api=getSystemService(WifiAwareManager::class.java)?:return
            if(!api.isAvailable){if(aware===this)aware=null;return}
            api.attach(object:AttachCallback(){
                override fun onAttached(s:WifiAwareSession){
                    if(!running || aware!==this@Direct){s.close();return}
                    handle=s
                    val pub=PublishConfig.Builder().setServiceName(service).setServiceSpecificInfo(alias.toByteArray()).build()
                    val sub=SubscribeConfig.Builder().setServiceName(service).build()
                    s.publish(pub,callback(true),handler)
                    s.subscribe(sub,callback(false),handler)
                }
                override fun onAttachFailed(){if(aware===this@Direct)aware=null}
            },handler)
        }
        private inner class Air(val session:DiscoverySession,val target:PeerHandle,id:String):Pipe(id,180){
            var sequence=0
            var expected=0
            override fun transmit(bytes:ByteArray):Boolean{
                val ticket=++nextId
                transactions[ticket]=this
                val frame=byteArrayOf((sequence++ and 255).toByte())+bytes
                session.sendMessage(target,ticket,frame)
                handler.postDelayed({if(transactions.remove(ticket)!=null)end()},8000)
                return true
            }
            fun onData(data:ByteArray){
                if(data.isEmpty() || (data[0].toInt() and 255)!=(expected++ and 255)){end();return}
                receive(data.copyOfRange(1,data.size))
            }
            override fun release(){transactions.entries.removeAll{it.value===this}}
        }
        private fun callback(publisher:Boolean)=object:DiscoverySessionCallback(){
            var current:DiscoverySession?=null
            private fun identifier(p:PeerHandle)="a:"+publisher+":"+p.hashCode()
            override fun onPublishStarted(s:PublishDiscoverySession){current=s;sessions.add(s)}
            override fun onSubscribeStarted(s:SubscribeDiscoverySession){current=s;sessions.add(s)}
            override fun onServiceDiscovered(peer:PeerHandle,info:ByteArray,filter:MutableList<ByteArray>){
                val partner=String(info)
                if(!partner.startsWith("r27-") || alias>=partner || connections.size>=14)return
                val id=identifier(peer)
                val session=current?:return
                if(id !in connections)Air(session,peer,id).open()
            }
            override fun onMessageReceived(peer:PeerHandle,bytes:ByteArray){
                val session=current?:return
                val id=identifier(peer)
                if(id !in connections && publisher && bytes.firstOrNull()==0.toByte() && connections.size<14){
                    Air(session,peer,id).open()
                }
                (connections[id] as? Air)?.onData(bytes)
            }
            override fun onMessageSendSucceeded(id:Int){transactions.remove(id)?.completed(true)}
            override fun onMessageSendFailed(id:Int){transactions.remove(id)?.completed(false)}
        }
        fun stop(){
            connections.values.filter{it.id.startsWith("a:")}.toList().forEach{it.end()}
            sessions.forEach{it.close()};handle?.close();transactions.clear()
        }
    }

    private fun shutdown(){
        running=false;wantsBle=false
        endBackground()
        handler.removeCallbacksAndMessages(null)
        connections.values.toList().forEach{it.end()}
        stopBluetooth()
        if(Build.VERSION.SDK_INT>=33)runCatching{aware?.stop()}
        aware=null
        registration?.let{runCatching{nsd.unregisterService(it)}};registration=null
        discovery?.let{runCatching{nsd.stopServiceDiscovery(it)}};discovery=null
        pending.clear();resolving=false;alias=""
    }
    override fun onDestroy() {
        callAudio?.dispose()
        callCamera?.dispose()
        locationShare?.dispose()
        shutdown()
        super.onDestroy()
    }
}
