import CoreBluetooth
import Foundation

/// The service's own connection to the recorder. iOS keeps it while the app is paused, and starts the app again when
/// something happens on it after having ended the app; not after the person swiped the app away.
@MainActor
final class BluetoothLink: NSObject, RecorderLink {
  var isConnected: Bool { peripheral?.state == .connected && closing == nil }

  private let lost: () -> Void
  private var central: CBCentralManager?
  private var peripheral: CBPeripheral?
  private var wanted: (id: UUID, after: Int)?
  private var opening: CheckedContinuation<(session: PocketSession, joined: Bool), Error>?
  private var session: PocketSession?
  private var joined = false
  /// Set while the old connection is ending. A new one has to wait for that, three seconds at most.
  private var closing: Task<Void, Never>?
  private var watchdog: Task<Void, Never>?
  private var undiscovered = 0
  private var writer: CBCharacteristic?
  private var replies: CBCharacteristic?
  private var audio: CBCharacteristic?

  init(lost: @escaping () -> Void) { self.lost = lost }

  /// Has to happen while the app starts, or iOS doesn't hand back the connection it kept.
  func prepare() {
    guard central == nil else { return }
    central = CBCentralManager(delegate: self, queue: .main, options: [
      CBCentralManagerOptionRestoreIdentifierKey: "openpocket.recorder", CBCentralManagerOptionShowPowerAlertKey: false,
    ])
  }

  func open(_ id: UUID, after seconds: Int) async throws -> (session: PocketSession, joined: Bool) {
    if let session, session.isOpen, isConnected { return (session, true) }
    prepare()
    return try await withCheckedThrowingContinuation { continuation in
      finish(.failure(PocketFault.disconnected))
      opening = continuation
      wanted = (id, seconds)
      connect()
    }
  }

  func close() {
    finish(.failure(PocketFault.disconnected))
    wanted = nil
    watchdog?.cancel()
    session?.closed()
    session = nil
    guard let central, central.state == .poweredOn, let peripheral, [.connected, .connecting].contains(peripheral.state), closing == nil else { return }
    let wasConnected = peripheral.state == .connected
    central.cancelPeripheralConnection(peripheral)
    guard wasConnected else { return }
    closing = Task {
      try? await Task.sleep(for: .seconds(3))
      if !Task.isCancelled { closed() }
    }
  }
  private func closed() {
    closing?.cancel()
    closing = nil
    connect()
  }

  private func connect() {
    guard let wanted, let central, opening != nil, closing == nil else { return }
    switch central.state {
    case .poweredOn: break
    case .unauthorized, .unsupported: return finish(.failure(PocketFault.unavailable))
    default: return // Bluetooth is off or starting; it says when that changes.
    }
    guard let found = peripheral?.identifier == wanted.id ? peripheral : central.retrievePeripherals(withIdentifiers: [wanted.id]).first else {
      return finish(.failure(PocketFault.unavailable))
    }
    peripheral = found
    found.delegate = self
    guard found.state != .connected else {
      joined = true
      return discover(found)
    }
    let services = [PocketWire.current.service, PocketWire.legacy.service].map(CBUUID.init(string:))
    joined = central.retrieveConnectedPeripherals(withServices: services).contains { $0.identifier == found.identifier }
    central.connect(found, options: wanted.after == 0 ? nil : [CBConnectPeripheralOptionStartDelayKey: wanted.after])
  }

  private func discover(_ peripheral: CBPeripheral) {
    watchdog?.cancel()
    watchdog = Task {
      try? await Task.sleep(for: .seconds(20))
      if !Task.isCancelled { failed(.silent) }
    }
    peripheral.discoverServices(nil)
  }

  private func choose(from services: [CBService]) {
    for channels in [PocketWire.current, PocketWire.legacy] {
      func find(_ service: String, _ id: String, _ allowed: CBCharacteristicProperties) -> CBCharacteristic? {
        services.first { $0.uuid == CBUUID(string: service) }?.characteristics?.first { $0.uuid == CBUUID(string: id) && !$0.properties.isDisjoint(with: allowed) }
      }
      guard let writer = channels.write.compactMap({ find(channels.service, $0, [.write, .writeWithoutResponse]) }).first,
            let replies = find(channels.service, channels.replies, [.notify, .indicate]),
            let audio = find(channels.audioService, channels.audio, [.notify, .indicate]) else { continue }
      (self.writer, self.replies, self.audio) = (writer, replies, audio)
      if replies.isNotifying { ready() } else { peripheral?.setNotifyValue(true, for: replies) }
      return
    }
    failed(.unavailable)
  }

  private func ready() {
    guard opening != nil else { return }
    watchdog?.cancel()
    let session = PocketSession(send: { [weak self] in self?.write($0) }, listen: { [weak self] in try await self?.listen($0) })
    self.session = session
    finish(.success((session, joined)))
  }

  private func write(_ data: Data) {
    guard let peripheral, let writer, peripheral.state == .connected else { return }
    peripheral.writeValue(data, for: writer, type: writer.properties.contains(.write) ? .withResponse : .withoutResponse)
  }

  private func listen(_ on: Bool) async throws {
    guard let peripheral, let audio, peripheral.state == .connected else { throw PocketFault.disconnected }
    peripheral.setNotifyValue(on, for: audio)
    for _ in 0..<50 where on && !audio.isNotifying { try await Task.sleep(for: .milliseconds(100)) }
    if on, !audio.isNotifying { throw PocketFault.silent }
  }

  private func failed(_ fault: PocketFault) {
    let continuation = opening
    opening = nil
    close()
    continuation?.resume(throwing: fault)
  }
  private func finish(_ result: Result<(session: PocketSession, joined: Bool), Error>) {
    opening?.resume(with: result)
    opening = nil
  }
  private func ended() {
    watchdog?.cancel()
    session?.closed()
    session = nil
    finish(.failure(PocketFault.disconnected))
    lost()
  }
}

extension BluetoothLink: @preconcurrency CBCentralManagerDelegate {
  func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
    peripheral = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral])?.first
    peripheral?.delegate = self
  }

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    // Turning Bluetooth off ends every connection without a word.
    if central.state != .poweredOn, session != nil {
      closing?.cancel()
      closing = nil
      session?.closed()
      session = nil
      lost()
    }
    connect()
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard opening != nil, peripheral == self.peripheral else { return central.cancelPeripheralConnection(peripheral) }
    discover(peripheral)
  }

  func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
    if peripheral == self.peripheral { ended() }
  }

  func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
    guard peripheral == self.peripheral else { return }
    if closing != nil { return closed() }
    // News of an earlier connection, while the next one is on its way.
    guard ![.connected, .connecting].contains(peripheral.state) else { return }
    ended()
  }
}

extension BluetoothLink: @preconcurrency CBPeripheralDelegate {
  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard error == nil, let services = peripheral.services, !services.isEmpty else { return failed(.disconnected) }
    undiscovered = services.count
    services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
  }

  func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
    guard error == nil else { return failed(.disconnected) }
    undiscovered -= 1
    if undiscovered == 0 { choose(from: peripheral.services ?? []) }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
    guard characteristic == replies else { return }
    if characteristic.isNotifying { ready() } else if opening != nil { failed(.disconnected) }
  }

  func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
    guard error == nil, let value = characteristic.value else { return }
    if characteristic == replies { session?.received(control: value) } else if characteristic == audio { session?.received(audio: value) }
  }
}
