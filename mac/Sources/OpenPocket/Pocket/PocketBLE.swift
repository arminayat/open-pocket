import CoreBluetooth
import Foundation

enum SwitchMode: String { case normal, call, unknown }

enum Finish {
    case grey, blue, pink
    init(deviceName: String?) {
        let n = (deviceName ?? "").uppercased()
        self = n.contains("_BLUE") ? .blue : n.contains("_PINK") ? .pink : .grey
    }
}

/// Bluetooth link to the Pocket. Uses only the documented command (001120a2/a3) and
/// audio (001120a1) characteristics; never subscribes to the vendor's other services.
/// Commands go to 001120a2 with response, like the vendor app, else to 001120a3.
final class PocketBLE: NSObject, ObservableObject {
    enum Status: Equatable {
        case bluetoothOff, unauthorized, noKey, searching, connecting, connected, keyRejected, notAnswering, released

        var label: String {
            switch self {
            case .bluetoothOff: return "Bluetooth is off"
            case .unauthorized: return "Bluetooth not allowed"
            case .noKey: return "No key yet"
            case .searching: return "Looking for your Pocket"
            case .connecting: return "Connecting"
            case .connected: return "Connected"
            case .keyRejected: return "Pocket rejected the key"
            case .notAnswering: return "Pocket isn't answering. Quit the official Pocket app"
            case .released: return "Released for your iPhone"
            }
        }
    }

    @Published private(set) var status: Status = .searching
    @Published private(set) var name: String?
    @Published private(set) var battery: Int?
    @Published private(set) var firmware: String?
    @Published private(set) var mode: SwitchMode = .unknown
    @Published private(set) var recorder = RecorderState()
    /// Let go so another device, like Open Pocket on iPhone, can connect. No reconnects until `resume()`.
    @Published private(set) var released = false

    /// Every `MCU&…` message, plus "DISCONNECTED" when the link drops.
    var onEvent: ((String) -> Void)?
    /// Raw MP3 bytes from the live stream.
    var onAudio: ((Data) -> Void)?

    static let cmdUUID = CBUUID(string: "001120A3-2233-4455-6677-889912345678")
    static let writeUUID = CBUUID(string: "001120A2-2233-4455-6677-889912345678")
    /// A new link sometimes goes silent before the login reply (Pocket Libre PROTOCOL.md);
    /// the vendor app recovers by reconnecting, so we do too.
    private static let loginTimeout: TimeInterval = 6
    static let audioUUID = CBUUID(string: "001120A1-2233-4455-6677-889912345678")
    private static let savedPeripheral = "pocketPeripheral"

    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var cmdChar: CBCharacteristic?
    private var writeChar: CBCharacteristic?
    private var loginTimer: DispatchWorkItem?
    private var silentLogins = 0
    private var audioChar: CBCharacteristic?
    private var key: String?
    private var retry: DispatchWorkItem?
    private var batteryTimer: Timer?
    private var startTimer: DispatchWorkItem?

    func start(key: String?) {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
        self.key = key
        guard key != nil else { status = .noKey; return }
        if central?.state == .poweredOn { connectOrScan() }
    }

    func reconnect(with newKey: String?) {
        released = false
        drop()
        status = .searching
        start(key: newKey)
    }

    func send(_ command: String) {
        guard let p = peripheral else { return }
        let data = Data("APP&\(command)".utf8)
        if let w = writeChar {
            p.writeValue(data, for: w, type: w.properties.contains(.write) ? .withResponse : .withoutResponse)
        } else if let c = cmdChar {
            p.writeValue(data, for: c, type: .withoutResponse)
        }
    }

    func stopRecording() { send("STO") }

    /// Starts a recording on the Pocket, unless one is running or already asked for.
    func startRecording() {
        guard recorder.start() else { return }
        send("STA")
        startTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.recorder.startTimedOut() }
        startTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: work)
    }

    /// Disconnects and stays away, so the Pocket is free for the iPhone.
    func release() {
        guard !released else { return }
        log.info("releasing the Pocket for another device")
        released = true
        drop()
        status = .released
    }

    func resume() {
        guard released else { return }
        released = false
        status = key == nil ? .noKey : .searching
        if central?.state == .poweredOn { connectOrScan() }
    }

    /// Sample state for `--snapshot` renders.
    func applyPreview(name: String, battery: Int, firmware: String, mode: SwitchMode) {
        self.name = name; self.battery = battery; self.firmware = firmware; self.mode = mode
        status = .connected
    }

    // MARK: - Connection

    private func connectOrScan() {
        retry?.cancel()
        guard !released else { return }
        guard let key, !key.isEmpty else { status = .noKey; return }
        if let p = peripheral, p.state == .connected || p.state == .connecting { return }
        if status != .notAnswering { status = .searching }
        guard let central else { return }
        if let s = UserDefaults.standard.string(forKey: Self.savedPeripheral),
           let id = UUID(uuidString: s),
           let known = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(known)   // completes whenever the Pocket comes into range
        }
        central.scanForPeripherals(withServices: nil, options: nil)
    }

    /// Status stays "Looking for your Pocket" until the link is up: a pending connect
    /// waits indefinitely while the Pocket is asleep or out of range.
    private func connect(_ p: CBPeripheral) {
        peripheral = p
        p.delegate = self
        central?.connect(p, options: nil)
    }

    private func drop() {
        retry?.cancel()
        loginTimer?.cancel()
        silentLogins = 0
        batteryTimer?.invalidate()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        cmdChar = nil
        writeChar = nil
        audioChar = nil
    }

    private func sendLogin(_ key: String) {
        send("SK&\(key)")
        loginTimer?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let p = self.peripheral else { return }
            self.silentLogins += 1
            log.error("no login reply (attempt \(self.silentLogins, privacy: .public)); reconnecting")
            if self.silentLogins >= 2 { self.status = .notAnswering }
            self.central?.cancelPeripheralConnection(p)
        }
        loginTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.loginTimeout, execute: work)
    }

    private func scheduleRetry(after seconds: Double) {
        retry?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.connectOrScan() }
        retry = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: - Messages

    private func handle(_ text: String) {
        if text.hasPrefix("MCU&SK&") {
            loginTimer?.cancel()
            silentLogins = 0
            if text.hasSuffix("OK") {
                status = .connected
                log.info("logged in to \(self.name ?? "Pocket", privacy: .public)")
                if let p = peripheral, let a = audioChar { p.setNotifyValue(true, for: a) }
                // The vendor app opens every connection this way. `T` sets the clock that names recordings.
                for (i, cmd) in ["BAT", "FW", "GET&USB", "SPACE", "WF", "REC&SECEN", "T&\(RecorderClock.string(from: Date()))", "STE"].enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 * Double(i + 1)) { [weak self] in self?.send(cmd) }
                }
                batteryTimer?.invalidate()
                batteryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in self?.send("BAT") }
            } else {
                status = .keyRejected
                log.error("Pocket rejected the key")
                if let p = peripheral { central?.cancelPeripheralConnection(p) }
            }
        } else if text.hasPrefix("MCU&REC&") {
            mode = text.hasSuffix("CON") ? .normal : text.hasSuffix("CALL") ? .call : .unknown
        } else if text.hasPrefix("MCU&BAT&") {
            battery = Int(text.dropFirst("MCU&BAT&".count))
        } else if text.hasPrefix("MCU&FW&") {
            firmware = String(text.dropFirst("MCU&FW&".count))
        }
        announce(text)
    }

    private func announce(_ event: String) {
        var next = recorder
        next.handle(event)
        if next != recorder { recorder = next }
        onEvent?(event)
    }
}

extension PocketBLE: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: connectOrScan()
        case .unauthorized: status = .unauthorized
        case .poweredOff: if !released { status = .bluetoothOff }
        default: break
        }
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData ad: [String: Any], rssi: NSNumber) {
        let n = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        guard n.uppercased().hasPrefix("PKT") else { return }
        c.stopScan()
        guard !released else { return }
        name = n
        if peripheral?.identifier == p.identifier, peripheral?.state == .connecting { return }
        if let old = peripheral, old.identifier != p.identifier { c.cancelPeripheralConnection(old) }
        connect(p)
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        c.stopScan()
        if released { c.cancelPeripheralConnection(p); return }
        if status != .notAnswering { status = .connecting }
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedPeripheral)
        if name == nil { name = p.name }
        p.discoverServices(nil)
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        log.error("connect failed: \(error?.localizedDescription ?? "", privacy: .public)")
        peripheral = nil
        guard !released else { return }
        if status != .notAnswering { status = .searching }
        scheduleRetry(after: 2)
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        log.info("disconnected")
        loginTimer?.cancel()
        cmdChar = nil
        writeChar = nil
        audioChar = nil
        batteryTimer?.invalidate()
        peripheral = nil
        announce("DISCONNECTED")
        if released {
            status = .released
        } else if status == .keyRejected {
            scheduleRetry(after: 30)
        } else {
            if status != .notAnswering { status = .searching }
            scheduleRetry(after: 2)
        }
    }
}

extension PocketBLE: CBPeripheralDelegate {
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        for s in p.services ?? [] { p.discoverCharacteristics([Self.cmdUUID, Self.writeUUID, Self.audioUUID], for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        for ch in s.characteristics ?? [] {
            if ch.uuid == Self.cmdUUID {
                cmdChar = ch
                p.setNotifyValue(true, for: ch)
            } else if ch.uuid == Self.writeUUID, !ch.properties.isDisjoint(with: [.write, .writeWithoutResponse]) {
                writeChar = ch
            } else if ch.uuid == Self.audioUUID {
                audioChar = ch
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        if ch.uuid == Self.cmdUUID, ch.isNotifying, let key { sendLogin(key) }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let value = ch.value else { return }
        if ch.uuid == Self.audioUUID {
            onAudio?(value)
        } else if ch.uuid == Self.cmdUUID {
            let text = String(decoding: value, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\u{0}\r\n"))
            handle(text)
        }
    }
}
