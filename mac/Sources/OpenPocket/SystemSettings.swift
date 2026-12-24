import AppKit

/// The places in System Settings the app sends people to.
enum SystemSettings: String {
    case bluetooth = "com.apple.BluetoothSettings"
    case bluetoothAccess = "com.apple.preference.security?Privacy_Bluetooth"
    case accessibility = "com.apple.preference.security?Privacy_Accessibility"
    case reminders = "com.apple.preference.security?Privacy_Reminders"
    case iCloud = "com.apple.systempreferences.AppleIDSettings"

    func open() { if let url = URL(string: "x-apple.systempreferences:\(rawValue)") { NSWorkspace.shared.open(url) } }
}
