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
            case .notAnswering: return "Pocket isn’t answering. Quit the official Pocket app"
            case .released: return "Released for your iPhone"
            }
        }
    }

    @Published private(set) var status: Status = .searching { didSet { watchSearch() } }
    /// It has been looked for for a minute, so another device may have it.
    @Published private(set) var isOverdue = false
    @Published private(set) var name: String?
    @Published private(set) var battery: Int?
    @Published private(set) var firmware: String?
    @Published private(set) var mode: SwitchMode = .unknown
    @Published private(set) var recorder = RecorderState() { didSet { if recorder.deadline != oldValue.deadline { watchDeadline() } } }
    /// Let go so another device, like Open Pocket on iPhone, can connect. No reconnects until `resume()`.
    @Published private(set) var released = false
    /// Lists and downloads, once the Pocket accepted the key. Dictation doesn't wait for it: it reads what arrives itself.
    private(set) var session: PocketSession?
    /// The audio channel carries a stored recording instead of live sound.
    @Published private(set) var isTransferring = false

    /// Every `MCU&…` message, plus "DISCONNECTED" when the link drops and `RecorderState.missed`.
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
    private var searchTimer: Timer?
    private var limit: DispatchWorkItem?
    private var replies = ReplyDecoder()
    private var quiet: DispatchWorkItem?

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

    func send(_ command: String) { write(PocketWire.command(command)) }

    private func write(_ data: Data) {
        guard let p = peripheral else { return }
        if let w = writeChar {
            p.writeValue(data, for: w, type: w.properties.contains(.write) ? .withResponse : .withoutResponse)
        } else if let c = cmdChar {
            p.writeValue(data, for: c, type: .withoutResponse)
        }
    }

    func stopRecording() { send("STO") }

    /// Starts a recording on the Pocket, once it said that none is running.
    func startRecording(for purpose: RecorderState.Purpose = .recording) {
        guard recorder.want(purpose) else { return }
        // Only a new link ends a transfer. It's asked there.
        if isTransferring { relink() } else { send("STE") }
    }

    /// The app no longer wants the recording it asked for.
    func cancelStart(for purpose: RecorderState.Purpose) { recorder.cancel(purpose) }

    private func watchDeadline() {
        limit?.cancel()
        guard let deadline = recorder.deadline else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            follow(recorder.expire())
            watchDeadline()
        }
        limit = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline.timeIntervalSinceNow) + 0.05, execute: work)
    }

    /// Fetches a stored recording. Nothing is known to stop a transfer but closing the link, so a failure does that, and so
    /// does a press of the button.
    @MainActor
    func download(_ file: RecorderFile, to url: URL, progress: @escaping (_ received: Int, _ expected: Int) -> Void) async throws -> Int {
        guard let session else { throw PocketFault.disconnected }
        isTransferring = true
        defer { isTransferring = false }
        do { return try await session.download(file, to: url, progress: progress) } catch {
            if session === self.session { relink() }
            throw error
        }
    }

    /// Closes the link; it opens again by itself.
    func relink() {
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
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
    func applyPreview(name: String, battery: Int, firmware: String, mode: SwitchMode, status: Status = .connected,
                      recorder: RecorderState = RecorderState(), isOverdue: Bool = false) {
        self.name = name; self.battery = battery; self.firmware = firmware; self.mode = mode
        self.status = status; self.recorder = recorder; self.isOverdue = isOverdue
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

    private func watchSearch() {
        guard status == .searching else {
            searchTimer?.invalidate()
            searchTimer = nil
            if isOverdue { isOverdue = false }
            return
        }
        // Every new try sets the status again; the time goes on.
        guard searchTimer == nil, !isOverdue else { return }
        searchTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: false) { [weak self] _ in
            self?.searchTimer = nil
            self?.isOverdue = true
        }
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
        recorder.forget()
        endSession()
        batteryTimer?.invalidate()
        central?.stopScan()
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        cmdChar = nil
        writeChar = nil
        audioChar = nil
    }

    private func beginSession() {
        MainActor.assumeIsolated {
            // Live sound is always wanted, so the audio channel stays on.
            session = PocketSession(send: { [weak self] in self?.write($0) }, listen: { _ in })
        }
    }

    private func endSession() {
        MainActor.assumeIsolated { session?.closed() }
        session = nil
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

    /// Messages can arrive joined or in parts, and nothing marks an end, so the last one counts after a moment of quiet.
    private func received(control data: Data) {
        replies.feed(data).forEach(handle)
        quiet?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.finishReplies() }
        quiet = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    private func finishReplies() {
        quiet?.cancel()
        quiet = nil
        if let last = replies.flush() { handle(last) }
    }

    private func handle(_ reply: PocketReply) {
        let text = reply.value.isEmpty ? "MCU&\(reply.name)" : "MCU&\(reply.name)&\(reply.value)"
        if text.hasPrefix("MCU&SK&") {
            loginTimer?.cancel()
            silentLogins = 0
            if text.hasSuffix("OK") {
                beginSession()
                status = .connected
                log.info("logged in to \(self.name ?? "Pocket", privacy: .public)")
                if let p = peripheral, let a = audioChar { p.setNotifyValue(true, for: a) }
                if recorder.needsAnswer { send("STE") }
                // The vendor app opens every connection this way. `T` sets the clock that names recordings.
                for (i, cmd) in ["BAT", "FW", "GET&USB", "SPACE", "WF", "REC&SECEN", "T&\(RecorderClock.string(from: Date()))", "STE"].enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 * Double(i + 1)) { [weak self] in self?.send(cmd) }
                }
                batteryTimer?.invalidate()
                batteryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
                    if let self, !self.isTransferring { self.send("BAT") }
                }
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
        } else if text.hasPrefix("MCU&STA"), isTransferring {
            // Live sound can't be told from the recording being fetched. A new link has only live sound.
            log.info("button pressed during a transfer")
            recorder.hold(text)
            relink()
            return
        }
        announce(text)
    }

    private func announce(_ event: String) {
        var state = recorder
        let next = state.handle(event)
        if state != recorder { recorder = state }
        onEvent?(event)
        follow(next)
    }

    private func follow(_ next: RecorderState.Next?) {
        switch next {
        case .send(let command): send(command)
        case .pass(let event): announce(event)
        case nil: break
        }
    }
}

extension PocketBLE: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: connectOrScan()
        case .unauthorized: status = .unauthorized
        case .poweredOff, .resetting:
            // The link is gone, and macOS doesn't promise to say so.
            if peripheral != nil { linkEnded() }
            if !released { status = c.state == .poweredOff ? .bluetoothOff : .searching }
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

    private func linkEnded() {
        log.info("disconnected")
        loginTimer?.cancel()
        finishReplies()
        replies = ReplyDecoder()
        cmdChar = nil
        writeChar = nil
        audioChar = nil
        batteryTimer?.invalidate()
        peripheral = nil
        endSession()
        announce("DISCONNECTED")
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        linkEnded()
        // Nothing to look for until Bluetooth is back.
        guard c.state == .poweredOn else { return }
        if released {
            status = .released
        } else if status == .keyRejected {
            scheduleRetry(after: 30)
        } else {
            if status != .notAnswering { status = .searching }
            scheduleRetry(after: recorder.needsAnswer ? 0.1 : 2)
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
            // What was said before this sound is complete, such as the start of the recording it belongs to.
            if quiet != nil { finishReplies() }
            if isTransferring { MainActor.assumeIsolated { session?.received(audio: value) } } else { onAudio?(value) }
        } else if ch.uuid == Self.cmdUUID {
            // The key's own answer comes before there is a session.
            MainActor.assumeIsolated { session?.received(control: value) }
            received(control: value)
        }
    }
}
