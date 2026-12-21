import Foundation

/// A provider supplies the title, never a path. Never replace an existing image.
public enum VisualFile {
    public enum Format: String { case png, gif }
    public static func save(_ data: Data, title: String, in folder: URL, format: Format = .png) throws {
        let words = title.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let name = String(decoding: words.joined(separator: " ").utf8.prefix(120), as: UTF8.self)
        let stem = name.isEmpty ? "Morse drawing" : name
        for number in 1...999 {
            let file = number == 1 ? stem : "\(stem) \(number)"
            let url = folder.appendingPathComponent(file).appendingPathExtension(format.rawValue)
            do { return try data.write(to: url, options: .withoutOverwriting) } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
