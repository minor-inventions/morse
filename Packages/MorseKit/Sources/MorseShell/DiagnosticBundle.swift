import Foundation

/// Package exactly two generated files. Never enumerate the application support folder.
public enum DiagnosticBundle {
    public static func write(report: Data, to destination: URL) throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try files.createDirectory(
            at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: folder) }
        let info = Bundle.main.infoDictionary
        let system = ProcessInfo.processInfo
        #if arch(arm64)
            let arch = "arm64"
        #else
            let arch = "x86_64"
        #endif
        let manifest = [
            "schema": "1", "version": info?["CFBundleShortVersionString"] as? String ?? "unknown",
            "build": info?["CFBundleVersion"] as? String ?? "unknown",
            "macOS": system.operatingSystemVersionString, "architecture": arch,
            "ramGiB": String(system.physicalMemory >> 30),
        ]
        let data = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try PrivateFile.write(data, to: folder.appendingPathComponent("manifest.json"))
        try PrivateFile.write(report, to: folder.appendingPathComponent("traces.json"))
        let zip = Process()
        zip.currentDirectoryURL = folder
        zip.environment = [:]
        zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        zip.arguments = ["-X", "-q", "bundle.zip", "manifest.json", "traces.json"]
        try zip.run()
        zip.waitUntilExit()
        guard zip.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        try PrivateFile.write(Data(contentsOf: folder.appendingPathComponent("bundle.zip")), to: destination)
    }
}
