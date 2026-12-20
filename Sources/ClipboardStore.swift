@preconcurrency import AppKit
import Foundation
import Combine

@MainActor
final class ClipboardStore: ObservableObject {
    static let shared = ClipboardStore()

    @Published var items: [ClipboardItem] = []
    @Published var isAccessibilityGranted: Bool = AXIsProcessTrusted()

    nonisolated(unsafe) private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var suppressUntil: Date?
    private var isObserving = false
    private let maxItems = 50
    private let maxTextLength = 100_000
    private var didBecomeActiveObserver: NSObjectProtocol?

    static var supportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("MyClipboard", isDirectory: true)
    }
    static var imagesDirectory: URL {
        supportDirectory.appendingPathComponent("images", isDirectory: true)
    }
    static var historyFile: URL {
        supportDirectory.appendingPathComponent("history.json")
    }

    init() {
        ensureDirectories()
        load()
        startMonitoring()
        didBecomeActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isAccessibilityGranted = AXIsProcessTrusted()
            }
        }
    }

    deinit {
        // Nonisolated deinit: invalidate timer without touching MainActor-isolated state beyond timer.
        timer?.invalidate()
        if let obs = didBecomeActiveObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - Directories

    private func ensureDirectories() {
        let fm = FileManager.default
        for dir in [Self.supportDirectory, Self.imagesDirectory] {
            if !fm.fileExists(atPath: dir.path) {
                try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            }
        }
    }

    // MARK: - Persistence

    func load() {
        guard let data = try? Data(contentsOf: Self.historyFile) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([ClipboardItem].self, from: data) {
            items = decoded
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: Self.historyFile, options: [.atomic])
    }

    // MARK: - Monitoring

    func startMonitoring() {
        guard !isObserving else { return }
        isObserving = true
        lastChangeCount = NSPasteboard.general.changeCount
        // Timer fires on the main run loop; hop to MainActor for isolated state access.
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if let t = timer { RunLoop.main.add(t, forMode: .common) }
    }

    func stopMonitoring() {
        timer?.invalidate(); timer = nil
        isObserving = false
    }

    func suppressMonitoring(for seconds: TimeInterval = 1.0) {
        suppressUntil = Date().addingTimeInterval(seconds)
    }

    private func tick() {
        if let until = suppressUntil, Date() < until { return }
        let pb = NSPasteboard.general
        let cc = pb.changeCount
        guard cc != lastChangeCount else { return }
        lastChangeCount = cc
        capture(from: pb)
    }

    private func capture(from pb: NSPasteboard) {
        if let image = NSImage(pasteboard: pb),
           let tiff = image.tiffRepresentation,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            let maybeString = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let isFilePathString = maybeString.map { $0.hasPrefix("/") && $0.contains(".") } ?? false
            if let s = maybeString, !s.isEmpty, !isFilePathString {
                addText(s)
                return
            }
            addImage(png: png, width: Int(rep.pixelsWide), height: Int(rep.pixelsHigh))
            return
        }
        if let s = pb.string(forType: .string) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            addText(s)
        }
    }

    // MARK: - Mutations

    private func addText(_ raw: String) {
        let text = raw.count > maxTextLength ? String(raw.prefix(maxTextLength)) : raw
        if let idx = items.firstIndex(where: { $0.text == text && $0.imageFileName == nil }) {
            var existing = items.remove(at: idx)
            existing.timestamp = Date()
            if existing.isPinned {
                items.insert(existing, at: 0)
            } else {
                let pinnedCount = items.filter { $0.isPinned }.count
                items.insert(existing, at: pinnedCount)
            }
            save()
            return
        }
        let pinnedCount = items.filter { $0.isPinned }.count
        let item = ClipboardItem(text: text, timestamp: Date(), isPinned: false)
        items.insert(item, at: pinnedCount)
        enforceLimit()
        save()
    }

    private func addImage(png: Data, width: Int, height: Int) {
        for (idx, existing) in items.enumerated() where existing.isImage {
            if let url = existing.imageURL, let d = try? Data(contentsOf: url), d == png {
                var moved = items.remove(at: idx)
                moved.timestamp = Date()
                if moved.isPinned {
                    items.insert(moved, at: 0)
                } else {
                    let pinnedCount = items.filter { $0.isPinned }.count
                    items.insert(moved, at: pinnedCount)
                }
                save()
                return
            }
        }
        let fileName = "\(UUID().uuidString).png"
        let url = Self.imagesDirectory.appendingPathComponent(fileName)
        do { try png.write(to: url, options: [.atomic]) } catch { return }
        let pinnedCount = items.filter { $0.isPinned }.count
        let item = ClipboardItem(imageFileName: fileName, imageWidth: width, imageHeight: height, timestamp: Date(), isPinned: false)
        items.insert(item, at: pinnedCount)
        enforceLimit()
        save()
    }

    private func enforceLimit() {
        guard items.count > maxItems else { return }
        let toRemove = items.count - maxItems
        var removed = 0
        var i = items.count - 1
        while i >= 0 && removed < toRemove {
            if !items[i].isPinned {
                let item = items.remove(at: i)
                if let url = item.imageURL { try? FileManager.default.removeItem(at: url) }
                removed += 1
            } else if items.filter({ !$0.isPinned }).isEmpty {
                let item = items.remove(at: i)
                if let url = item.imageURL { try? FileManager.default.removeItem(at: url) }
                removed += 1
            }
            i -= 1
        }
        while items.count > maxItems {
            if let last = items.last, let url = last.imageURL { try? FileManager.default.removeItem(at: url) }
            items.removeLast()
        }
    }

    func togglePin(_ item: ClipboardItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPinned.toggle()
        let pinned = items.filter { $0.isPinned }.sorted { $0.timestamp > $1.timestamp }
        let unpinned = items.filter { !$0.isPinned }.sorted { $0.timestamp > $1.timestamp }
        items = pinned + unpinned
        save()
    }

    func delete(_ item: ClipboardItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        let removed = items.remove(at: idx)
        if let url = removed.imageURL { try? FileManager.default.removeItem(at: url) }
        save()
    }

    func clearUnpinned() {
        var kept: [ClipboardItem] = []
        for it in items {
            if it.isPinned { kept.append(it) }
            else if let url = it.imageURL { try? FileManager.default.removeItem(at: url) }
        }
        items = kept
        save()
    }

    // MARK: - Paste

    func paste(_ item: ClipboardItem) {
        suppressMonitoring(for: 1.2)
        let pb = NSPasteboard.general
        pb.clearContents()
        if let t = item.text {
            pb.setString(t, forType: .string)
        } else if let url = item.imageURL, let data = try? Data(contentsOf: url), let img = NSImage(data: data) {
            pb.clearContents()
            pb.writeObjects([img])
            if let tiff = img.tiffRepresentation {
                pb.setData(tiff, forType: .tiff)
            }
        }
        if let idx = items.firstIndex(where: { $0.id == item.id }) {
            var moved = items.remove(at: idx)
            moved.timestamp = Date()
            if moved.isPinned {
                items.insert(moved, at: 0)
            } else {
                let pinnedCount = items.filter { $0.isPinned }.count
                items.insert(moved, at: pinnedCount)
            }
            save()
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            self.simulateCommandV()
        }
    }

    private func simulateCommandV() {
        guard let src = CGEventSource(stateID: .hidSystemState) else { return }
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: 0x09, keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
    }
}
