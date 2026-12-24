import AppKit
import Foundation

/// The Pocket Mic virtual microphone, bundled inside the app and installed into
/// /Library/Audio/Plug-Ins/HAL with an administrator password prompt.
enum PocketMicDriver {
    static let bundleName = "Pocket Mic.driver"
    static let installedPath = "/Library/Audio/Plug-Ins/HAL/\(bundleName)"

    static var bundled: URL? { Bundle.main.url(forResource: "Pocket Mic", withExtension: "driver") }

    static var isLoaded: Bool { AudioDevices.pocketMic != nil }

    static var installedVersion: String? { version(atPath: installedPath) }
    static var bundledVersion: String? { bundled.flatMap { version(atPath: $0.path) } }

    private static func version(atPath path: String) -> String? {
        let plist = URL(fileURLWithPath: path).appendingPathComponent("Contents/Info.plist")
        guard let dict = NSDictionary(contentsOf: plist) else { return nil }
        return dict["CFBundleShortVersionString"] as? String
    }

    static var installerCommand: String? {
        guard let script = Bundle.main.url(forResource: "install-pocket-mic", withExtension: "sh"),
              !script.path.contains(where: { $0.isNewline }) else { return nil }
        return "/bin/bash \(quote(script.path))"
    }

    static var aliasInstalled: Bool {
        let url = URL(fileURLWithPath: installedPath)
        return (try? url.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile) == true
    }

    static func agentPrompt(command: String?) -> String {
        let action = command.map { """
        Run the following command on this Mac using the installer bundled with Open Pocket:
        \($0)
        It checks the device first, backs up an existing Pocket Mic driver or Finder alias if replacement is needed, installs the signed driver, and briefly restarts Core Audio. Verify again by appending --check to the same command.
        """ } ?? """
        Use the Install Pocket Mic button in Open Pocket’s Set up screen. If you cannot control the app, guide me through that click. Verify that system_profiler SPAudioDataType lists Pocket Mic with input and output channels.
        """
        return """
        Help me finish the step Install Pocket Mic in the setup of Open Pocket for Mac. Only work on Pocket Mic. If it is already working, leave it alone. Warn me before interrupting audio.
        \(action)
        Let me approve the macOS administrator dialog myself. Never ask for a password or Pocket key in chat. Do not download anything or change other drivers, permissions or my default audio devices.
        Confirm that Pocket Mic is available for both input and output. Check that the step turns green if you can see the app. If anything fails, report the exact error and the safest next step. Do not claim live dictation works without testing it.
        """
    }

    /// The sandboxed build only offers the user-run installer in PocketMicSetup.
    static func install() -> String? {
        guard !Distribution.appStore else { return "Use the Pocket Mic setup instructions." }
        guard let source = bundled?.path else { return "This build doesn’t include Pocket Mic." }
        let shell = [
            "rm -rf \(quote(installedPath))",
            "cp -R \(quote(source)) /Library/Audio/Plug-Ins/HAL/",
            "chown -R root:wheel \(quote(installedPath))",
            "killall coreaudiod",
        ].joined(separator: " && ")
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(escaped)\" with administrator privileges")?.executeAndReturnError(&error)
        if let error {
            if (error[NSAppleScript.errorNumber] as? Int) == -128 { return "Cancelled." }
            return error[NSAppleScript.errorMessage] as? String ?? "Install failed."
        }
        return nil
    }

    private static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
}
