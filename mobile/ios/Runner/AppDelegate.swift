import Flutter
import UIKit
import CoreBluetooth
import Foundation

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var radio: VillageRadio?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "Rescue27Radio") {
      radio = VillageRadio(messenger: registrar.messenger())
    }
  }
}

/// One CoreBluetooth central and one peripheral. A BLE notification and a
/// write-with-response form the two directions of the same Dart byte stream.
private final class VillageRadio: NSObject, NetServiceDelegate, NetServiceBrowserDelegate,
  CBCentralManagerDelegate, CBPeripheralDelegate, CBPeripheralManagerDelegate {
  let serviceID = CBUUID(string: "6a7f51c7-8abc-4573-b78e-76965ae17127")
  let dataID = CBUUID(string: "c1a158bf-6102-4c15-a5ef-f544fb9a5127")
  let dnsType = "_rescue27._tcp."
  private let channel: FlutterMethodChannel
  private var alias = ""
  private var gap = 15
  private var backgroundEnabled = false
  private var inBackground = false
  private var published: NetService?
  private var browser: NetServiceBrowser?
  private var found: [String: NetService] = [:]
  private var central: CBCentralManager?
  private var peripheral: CBPeripheralManager?
  private var characteristic: CBMutableCharacteristic?
  private var loop: Timer?
  private var scanning = false
  private var connecting: [UUID: CBPeripheral] = [:]
  private var links: [String: Link] = [:]

  private final class Link {
    let name: String
    var partner: CBPeripheral?
    var attribute: CBCharacteristic?
    var subscriber: CBCentral?
    var chunks: [Data] = []
    var pending = false
    init(_ name: String) { self.name = name }
  }

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "org.rescue27.app/radio", binaryMessenger: messenger)
    super.init()
    inBackground = UIApplication.shared.applicationState == .background
    NotificationCenter.default.addObserver(self, selector: #selector(didEnterBackground(_:)),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(willEnterForeground(_:)),
      name: UIApplication.willEnterForegroundNotification, object: nil)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "power":
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        result(["battery": level < 0 ? -1 : Int(level * 100),
                "charging": device.batteryState == .charging || device.batteryState == .full,
                "aware": false] as [String: Any])
      case "start":
        guard let name = args["alias"] as? String else { result(nil); return }
        if name != self.alias || args["paused"] as? Bool == true { self.stop() }
        if args["paused"] as? Bool != true {
          self.alias = name
          self.gap = args["gap"] as? Int ?? 15
          if self.inBackground {
            self.reportVisibility()
            result(nil)
            return
          }
          if self.published == nil, let port = args["port"] as? Int, port > 0 {
            self.startLAN(port: port)
          }
          if args["ble"] as? Bool == true, self.central == nil {
            let options = [CBCentralManagerOptionShowPowerAlertKey: false]
            self.central = CBCentralManager(delegate: self, queue: .main, options: options)
            self.peripheral = CBPeripheralManager(delegate: self, queue: .main,
              options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
          }
          if self.loop == nil { self.schedule() }
        }
        result(nil)
      case "background":
        let enabled = args["enabled"] as? Bool == true
        let message: String
        if !enabled {
          self.backgroundEnabled = false
          message = "Hintergrundbetrieb aus."
          if self.inBackground { self.stopBluetooth(); self.reportVisibility() }
        } else if self.inBackground || UIApplication.shared.applicationState != .active {
          message = "Zum Starten die App öffnen."
        } else if self.alias.isEmpty || self.central?.state != .poweredOn {
          message = "Bluetooth aktivieren und die Freigabe prüfen."
        } else {
          self.backgroundEnabled = true
          message = "iOS kann die App für Bluetooth-Ereignisse wecken. Dauerbetrieb ist nicht garantiert."
        }
        result(["active": self.backgroundEnabled, "text": message] as [String: Any])
      case "write":
        guard let id = args["id"] as? String, let link = self.links[id],
              let data = (args["bytes"] as? FlutterStandardTypedData)?.data,
              data.count <= 20000, link.chunks.count < 4096 else {
          result(FlutterError(code: "link", message: "Verbindung unterbrochen", details: nil))
          return
        }
        let maxLength = link.partner?.maximumWriteValueLength(for: .withResponse)
          ?? link.subscriber?.maximumUpdateValueLength ?? 20
        let size = max(1, min(244, maxLength))
        for start in stride(from: 0, to: data.count, by: size) {
          link.chunks.append(data.subdata(in: start..<min(start+size, data.count)))
        }
        self.send(link)
        result(nil)
      case "close":
        if let id = args["id"] as? String { self.close(id) }
        result(nil)
      case "stop": self.stop(); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func emit(_ method: String, _ args: [String: Any]) {
    if !alias.isEmpty { channel.invokeMethod(method, arguments: args) }
  }
  private func reportVisibility() {
    channel.invokeMethod("visibility", arguments: [
      "suspended": inBackground && !backgroundEnabled,
      "bleOnly": inBackground && backgroundEnabled
    ])
  }
  @objc private func didEnterBackground(_ note: Notification) {
    inBackground = true
    stopLAN()
    if backgroundEnabled {
      // Only service-filtered Core Bluetooth events can wake this app.
      scan()
    } else {
      stopBluetooth()
    }
    reportVisibility()
  }
  @objc private func willEnterForeground(_ note: Notification) {
    inBackground = false
    if scanning, central?.state == .poweredOn { central?.stopScan(); scanning = false }
    if !alias.isEmpty { scan() }
    // Dart checks the current battery reserve before restoring LAN and BLE.
    reportVisibility()
  }
  private func stop() {
    backgroundEnabled = false
    alias = ""
    stopLAN()
    stopBluetooth()
    UIDevice.current.isBatteryMonitoringEnabled = false
  }
  private func stopLAN() {
    loop?.invalidate(); loop = nil
    browser?.delegate = nil; browser?.stop(); browser = nil
    published?.delegate = nil; published?.stop(); published = nil
    for service in found.values { service.delegate = nil; service.stop() }
    found.removeAll()
  }
  private func stopBluetooth() {
    if central?.state == .poweredOn {
      central?.stopScan()
      for p in connecting.values { p.delegate = nil; central?.cancelPeripheralConnection(p) }
    }
    connecting.removeAll()
    for key in Array(links.keys) { links[key]?.partner?.delegate = nil; close(key) }
    if peripheral?.state == .poweredOn {
      peripheral?.stopAdvertising()
      peripheral?.removeAllServices()
    }
    central?.delegate = nil; peripheral?.delegate = nil
    central = nil; peripheral = nil; characteristic = nil
    scanning = false
  }
  private func schedule() {
    loop = Timer.scheduledTimer(withTimeInterval: TimeInterval(gap), repeats: false) {
      [weak self] _ in
      guard let self = self, !self.alias.isEmpty, !self.inBackground else { return }
      self.scan()
      for s in self.found.values where s.name != self.alias {
        self.resolveHost(s)
      }
      self.schedule()
    }
  }
  private func startLAN(port: Int) {
    let service = NetService(domain: "local.", type: dnsType, name: alias, port: Int32(port))
    published = service
    service.delegate = self
    service.publish()
    let search = NetServiceBrowser()
    browser = search
    search.delegate = self
    search.searchForServices(ofType: dnsType, inDomain: "local.")
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
    guard !inBackground, browser === self.browser, service.name.hasPrefix("r27-"),
          service.name != alias, found.count < 24 else { return }
    found[service.name] = service
    service.delegate = self
    service.resolve(withTimeout: 5)
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
    found.removeValue(forKey: service.name)?.stop()
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
    emit("status", ["text":"Lokales Netzwerk nicht verfügbar. Freigabe prüfen."])
  }
  func netServiceDidResolveAddress(_ sender: NetService) { resolveHost(sender) }
  private func resolveHost(_ service: NetService) {
    guard !inBackground, service.port > 0 else { return }
    for raw in service.addresses ?? [] {
      var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
      let ok = raw.withUnsafeBytes { bytes -> Bool in
        guard let address = bytes.bindMemory(to: sockaddr.self).baseAddress,
              address.pointee.sa_family == sa_family_t(AF_INET) else { return false }
        return getnameinfo(address, socklen_t(raw.count), &host, socklen_t(NI_MAXHOST),
          nil, 0, NI_NUMERICHOST) == 0
      }
      if ok {
        emit("found", ["name":service.name,"host":String(cString:host),"port":service.port])
        return
      }
    }
  }

  // Central side.
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard central === self.central else { return }
    if central.state == .poweredOn {
      scan()
      emit("status", ["text": inBackground ? "Bluetooth LE" : "Bluetooth und WLAN aktiv"])
    } else {
      scanning = false
      if backgroundEnabled {
        backgroundEnabled = false
        emit("backgroundState", ["active": false, "text": "Bluetooth nicht verfügbar. Hintergrundbetrieb aus."])
        if inBackground { stopBluetooth(); reportVisibility() }
      }
      if !inBackground { emit("status", ["text":"Bluetooth nicht verfügbar · WLAN bleibt aktiv"]) }
    }
  }
  private func scan() {
    guard !inBackground || backgroundEnabled, let c = central, c.state == .poweredOn, !scanning else { return }
    scanning = true
    c.scanForPeripherals(withServices: [serviceID], options: nil)
    DispatchQueue.main.asyncAfter(deadline: .now()+min(9, Double(gap)*0.6)) { [weak self] in
      if let self = self, self.central === c, !self.inBackground {
        c.stopScan()
        self.scanning = false
      }
    }
  }
  private func cid(_ p: CBPeripheral) -> String { "c:" + p.identifier.uuidString }
  private func pid(_ c: CBCentral) -> String { "p:" + c.identifier.uuidString }
  func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                      advertisementData: [String: Any], rssi RSSI: NSNumber) {
    guard connecting[p.identifier] == nil, links[cid(p)] == nil,
          connecting.count < 8, links.count < 14 else { return }
    connecting[p.identifier] = p
    p.delegate = self
    central.connect(p)
    DispatchQueue.main.asyncAfter(deadline: .now()+22) { [weak self] in
      if self?.connecting.removeValue(forKey:p.identifier) != nil { central.cancelPeripheralConnection(p) }
    }
  }
  func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
    p.discoverServices([serviceID])
  }
  func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    connecting.removeValue(forKey:p.identifier)
  }
  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
    connecting.removeValue(forKey:p.identifier)
    close(cid(p))
  }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard let service = p.services?.first(where: { $0.uuid == serviceID }) else {
      central?.cancelPeripheralConnection(p);return
    }
    p.discoverCharacteristics([dataID], for: service)
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard let c = service.characteristics?.first(where: { $0.uuid == dataID }) else {
      central?.cancelPeripheralConnection(p);return
    }
    p.setNotifyValue(true, for:c)
  }
  func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?) {
    guard error == nil, c.isNotifying else { central?.cancelPeripheralConnection(p);return }
    connecting.removeValue(forKey:p.identifier)
    let link = Link(cid(p))
    link.partner = p;link.attribute = c
    open(link)
  }
  func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    if let bytes = c.value, error == nil { receive(cid(p),bytes) }
  }
  func peripheral(_ p: CBPeripheral, didWriteValueFor c: CBCharacteristic, error: Error?) {
    guard let link = links[cid(p)] else { return }
    if error != nil { close(link.name); return }
    link.pending = false
    send(link)
  }

  // Peripheral side.
  func peripheralManagerDidUpdateState(_ manager: CBPeripheralManager) {
    guard manager.state == .poweredOn else { return }
    let service = CBMutableService(type:serviceID, primary:true)
    let data = CBMutableCharacteristic(type:dataID, properties:[.write,.notify],
      value:nil, permissions:[.writeable])
    characteristic = data
    service.characteristics = [data]
    manager.add(service)
  }
  func peripheralManager(_ manager: CBPeripheralManager, didAdd service: CBService, error: Error?) {
    if error == nil { manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey:[serviceID]]) }
  }
  func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                         didSubscribeTo characteristic: CBCharacteristic) {
    guard links.count < 14, characteristic.uuid == dataID else { return }
    let link = Link(pid(central))
    link.subscriber = central
    open(link)
  }
  func peripheralManager(_ manager: CBPeripheralManager, central: CBCentral,
                         didUnsubscribeFrom characteristic: CBCharacteristic) {
    close(pid(central))
  }
  func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    guard let first = requests.first else { return }
    for request in requests {
      guard request.offset == 0, request.characteristic.uuid == dataID,
            links[pid(request.central)] != nil, let data = request.value, data.count <= 512 else {
        manager.respond(to:first, withResult:.unlikelyError)
        return
      }
      receive(pid(request.central),data)
    }
    manager.respond(to:first, withResult:.success)
  }
  func peripheralManagerIsReady(toUpdateSubscribers manager: CBPeripheralManager) {
    for link in links.values where link.subscriber != nil { send(link) }
  }
  private func open(_ link: Link) {
    guard links[link.name] == nil else { return }
    links[link.name] = link
    emit("open", ["id":link.name])
  }
  private func receive(_ id: String, _ bytes: Data) {
    guard links[id] != nil else { return }
    emit("chunk", ["id":id,"bytes":FlutterStandardTypedData(bytes:bytes)])
  }
  private func close(_ id: String) {
    guard let link = links.removeValue(forKey:id) else { return }
    if let p = link.partner, p.state != .disconnected { central?.cancelPeripheralConnection(p) }
    emit("closed", ["id":id])
  }
  private func send(_ link: Link) {
    if let partner = link.partner, let c = link.attribute, !link.pending, !link.chunks.isEmpty {
      link.pending = true
      partner.writeValue(link.chunks.removeFirst(), for:c, type:.withResponse)
    } else if let subscriber = link.subscriber, let c = characteristic, let server = peripheral {
      while let first = link.chunks.first {
        if !server.updateValue(first, for:c, onSubscribedCentrals:[subscriber]) { return }
        link.chunks.removeFirst()
      }
    }
  }
}
