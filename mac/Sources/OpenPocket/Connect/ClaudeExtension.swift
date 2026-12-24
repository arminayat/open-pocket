import AppKit
import Foundation

/// Brings Open Pocket into the Claude app with one click here and one there. Claude opens the file, says what it is, and
/// asks whether to install it.
enum ClaudeExtension {
    /// The whole file. `script` is `Resources/claude-extension.js`.
    static func file(address: String, script: Data, icon: Data?, version: String) throws -> Data {
        var manifest: [String: Any] = [
            "manifest_version": "0.3", "name": "open-pocket", "display_name": "Open Pocket", "version": version,
            "description": "Ask about anything you recorded.",
            "long_description": "Claude can list, search and read your recordings in Open Pocket on this Mac: titles, summaries, to-dos, notes and transcripts. It can’t change or delete anything. What it reads becomes part of your chat, like everything you type there. Open Pocket has to be open.",
            "author": ["name": "Open Pocket"],
            "server": ["type": "node", "entry_point": "server/index.js",
                       "mcp_config": ["command": "node", "args": ["${__dirname}/server/index.js"], "env": [String: String]()]] as [String: Any],
            "tools": LibraryTools.tools.map { ["name": $0.name, "description": $0.text] },
            "compatibility": ["platforms": ["darwin"], "runtimes": ["node": ">=18.0.0"]] as [String: Any],
        ]
        if icon != nil { manifest["icon"] = "icon.png" }
        let about: [String: Any] = [
            "address": address, "server": AssistantProtocol.server, "current": AssistantProtocol.current,
            "discovery": AssistantProtocol.discovery, "toolList": AssistantProtocol.toolList,
            "closed": "Open Pocket can’t be reached. Ask the person to open it on this Mac, and to check that Claude may read recordings in Open Pocket › Settings › Claude and ChatGPT.",
        ]
        let files = [("manifest.json", try json(manifest)), ("server/index.js", script), ("server/about.json", try json(about))]
        return StoredZip.data(files + (icon.map { [("icon.png", $0)] } ?? []))
    }

    /// Puts the file where this app keeps temporary ones, for Claude to open.
    static func write(address: String) throws -> URL {
        guard let script = Bundle.main.url(forResource: "claude-extension", withExtension: "js") else { throw CocoaError(.fileNoSuchFile) }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let data = try file(address: address, script: Data(contentsOf: script), icon: icon(256), version: version)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Open Pocket.mcpb")
        try? FileManager.default.removeItem(at: url)
        guard FileManager.default.createFile(atPath: url.path, contents: data, attributes: [.posixPermissions: 0o600]) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }

    private static func icon(_ side: Int) -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let image = NSImage(named: NSImage.applicationIconName) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        return bitmap.representation(using: .png, properties: [:])
    }

    private static func json(_ value: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }
}

/// A ZIP file without compression, which is all a few small files need.
enum StoredZip {
    static func data(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), directory = Data()
        for file in files {
            let name = Data(file.name.utf8), size = UInt32(file.data.count), start = UInt32(out.count)
            // Version 2.0, names in UTF-8, stored, 1 January 1980.
            let facts = bytes(UInt16(20), UInt16(0x0800), UInt16(0), UInt16(0), UInt16(0x21)) + bytes(crc(file.data), size, size) + bytes(UInt16(name.count), UInt16(0))
            out += bytes(UInt32(0x04034b50)) + facts + name + file.data
            // Made on Unix, a plain file that its owner may change and everybody may read.
            directory += bytes(UInt32(0x02014b50)) + bytes(UInt16(0x0314)) + facts + bytes(UInt16(0), UInt16(0), UInt16(0)) + bytes(UInt32(0o100644) << 16, start) + name
        }
        let count = UInt16(files.count), start = UInt32(out.count)
        return out + directory + bytes(UInt32(0x06054b50)) + bytes(UInt16(0), UInt16(0), count, count) + bytes(UInt32(directory.count), start) + bytes(UInt16(0))
    }

    private static func bytes<T: FixedWidthInteger>(_ values: T...) -> Data {
        values.reduce(into: Data()) { data, value in withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
    }

    static func crc(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { sum, byte in
            (0..<8).reduce(sum ^ UInt32(byte)) { value, _ in value >> 1 ^ (value & 1 == 1 ? 0xedb88320 : 0) }
        }
    }
}
