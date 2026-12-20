import AppKit
import Foundation

// MARK: - ClipboardItem

struct ClipboardItem: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String?
    var imageFileName: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var timestamp: Date
    var isPinned: Bool

    init(id: UUID = UUID(), text: String? = nil, imageFileName: String? = nil, imageWidth: Int? = nil, imageHeight: Int? = nil, timestamp: Date = Date(), isPinned: Bool = false) {
        self.id = id
        self.text = text
        self.imageFileName = imageFileName
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.timestamp = timestamp
        self.isPinned = isPinned
    }

    var isImage: Bool { imageFileName != nil }

    var displayText: String {
        if let t = text { return t }
        if isImage { return "[Image]" }
        return ""
    }

    var characterCount: Int { text?.count ?? 0 }

    // Non-actor: resolve images directory without touching MainActor-isolated ClipboardStore statics.
    private static var imagesDirectoryURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MyClipboard/images", isDirectory: true)
    }

    var imageURL: URL? {
        guard let name = imageFileName else { return nil }
        return Self.imagesDirectoryURL.appendingPathComponent(name)
    }

    static func == (lhs: ClipboardItem, rhs: ClipboardItem) -> Bool {
        lhs.id == rhs.id
    }

    /// Content equality used for deduplication (ignores id/timestamp/pin).
    func isContentEqual(to other: ClipboardItem) -> Bool {
        if isImage && other.isImage {
            if let u1 = imageURL, let u2 = other.imageURL,
               let d1 = try? Data(contentsOf: u1), let d2 = try? Data(contentsOf: u2) {
                return d1 == d2
            }
            return imageWidth == other.imageWidth && imageHeight == other.imageHeight
        }
        if let a = text, let b = other.text {
            return a == b
        }
        return false
    }

    func contentKey() -> String {
        if let t = text { return "t:\(t)" }
        if let n = imageFileName { return "i:\(n):\(imageWidth ?? 0)x\(imageHeight ?? 0)" }
        return id.uuidString
    }
}

// MARK: - Relative time

extension Date {
    var relativeString: String {
        let s = Int(Date().timeIntervalSince(self))
        if s < 5 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s/60)m ago" }
        if s < 86400 { return "\(s/3600)h ago" }
        if s < 172800 { return "yesterday" }
        return "\(s/86400)d ago"
    }
}
