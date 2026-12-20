import SwiftUI
import AppKit
import Combine

// MARK: - View Model (all interactive state stays in the observable model)
@MainActor
final class SpotlightViewModel: ObservableObject {
    @Published var query: String = ""
    @Published var selectedIndex: Int = 0
    @Published var filterTab: Int = 0 // 0 All 1 Pinned 2 Links 3 Images
    @Published var hoveredID: UUID?
    func resetSelection() { selectedIndex = 0 }
}

private extension Color {
    init(hex: UInt, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

private let spotlightFilterTitles = ["All", "Pinned", "Links", "Images"]
private let spIndigo = Color(hex: 0x6366F1)
private let spViolet = Color(hex: 0x8B5CF6)
private let spBrightIndigo = Color(hex: 0x818CF8)
private let spSlate = Color(hex: 0x94A3B8)
private let spWhite = Color(hex: 0xF8FAFC)
private let spEmerald = Color(hex: 0x34D399)
private let spSky = Color(hex: 0x38BDF8)
private let spFuchsia = Color(hex: 0xE879F9)
private let spAmber = Color(hex: 0xFBBF24)

private func spIsLink(_ item: ClipboardItem) -> Bool {
    guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
    return text.hasPrefix("http://") || text.hasPrefix("https://")
}

private func spIsCodeLike(_ text: String) -> Bool {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = value.lowercased()
    if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return false }
    return ["cd ", "git ", "sudo ", "{", "func ", "import ", "./", "$ ", "> ", "brew ", "npm ", "let ", "var ", "class "].contains(where: { lower.hasPrefix($0) })
        || value.contains("`")
        || (value.contains(";") && value.contains("="))
}

private func spExactHexColor(_ text: String) -> Color? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let regex = try? NSRegularExpression(pattern: "^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})$"),
          regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil else { return nil }
    let digits = String(value.dropFirst())
    let expanded = digits.count == 3 ? digits.map { String(repeating: String($0), count: 2) }.joined() : digits
    guard let hex = UInt(expanded, radix: 16) else { return nil }
    return Color(hex: hex)
}

struct SpotlightView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var viewModel: SpotlightViewModel
    var onPaste: (ClipboardItem) -> Void
    var onClose: () -> Void

    private var filtered: [ClipboardItem] {
        var items = store.items
        let query = viewModel.query.trimmingCharacters(in: .whitespaces)
        if !query.isEmpty {
            let lower = query.lowercased()
            items = items.filter { item in
                if let text = item.text { return text.lowercased().contains(lower) }
                if item.isImage { return "image".contains(lower) }
                return false
            }
        }
        switch viewModel.filterTab {
        case 1: items = items.filter { $0.isPinned }
        case 2: items = items.filter { spIsLink($0) }
        case 3: items = items.filter { $0.isImage }
        default: break
        }
        return items
    }

    private var selectedItem: ClipboardItem? {
        guard !filtered.isEmpty, viewModel.selectedIndex >= 0, viewModel.selectedIndex < filtered.count else { return nil }
        return filtered[viewModel.selectedIndex]
    }

    private var queryBinding: Binding<String> {
        Binding(
            get: { viewModel.query },
            set: { newValue in
                if viewModel.query != newValue {
                    viewModel.query = newValue
                    viewModel.selectedIndex = 0
                }
            }
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            if !store.isAccessibilityGranted {
                HStack(spacing: 9) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundColor(spAmber)
                    Text("Accessibility permission required for auto-paste.")
                        .font(.system(size: 12, weight: .medium)).foregroundColor(spWhite)
                    Spacer()
                    Button("Open Settings") { openAccessibilitySettings() }
                        .buttonStyle(.borderedProminent).controlSize(.small)
                    Button("Recheck") { store.isAccessibilityGranted = AXIsProcessTrusted() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(hex: 0x282318))
                .overlay(alignment: .bottom) { spotlightDivider }
            }

            header
            searchBar
            spotlightDivider

            if filtered.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 28, weight: .light)).foregroundColor(spBrightIndigo.opacity(0.7))
                    Text(store.items.isEmpty ? "Clipboard is empty" : "No matches")
                        .font(.system(size: 13, weight: .medium)).foregroundColor(spSlate)
                }
                .frame(maxWidth: .infinity, minHeight: 300)
                .padding()
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 4) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, item in
                                    let isSelected = idx == viewModel.selectedIndex
                                    let isHovered = viewModel.hoveredID == item.id
                                    let isActive = isSelected || isHovered
                                    SpotlightRow(item: item, isSelected: isSelected, isHovered: isHovered)
                                        .background(spotlightRowGlow(isActive: isActive))
                                        .overlay(alignment: .leading) {
                                            if isActive {
                                                RoundedRectangle(cornerRadius: 1)
                                                    .fill(spBrightIndigo.opacity(isSelected ? 0.86 : 0.56))
                                                    .frame(width: 2)
                                                    .padding(.vertical, 7)
                                                    .shadow(color: spBrightIndigo.opacity(0.55), radius: 5)
                                            }
                                        }
                                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                        .id(item.id)
                                        .onHover { hovering in viewModel.hoveredID = hovering ? item.id : nil }
                                        .onTapGesture { viewModel.selectedIndex = idx; pasteSelected() }
                                        .contextMenu {
                                            Button(item.isPinned ? "Unpin" : "Pin") { store.togglePin(item) }
                                            Button("Delete", role: .destructive) { store.delete(item) }
                                            Button("Copy Again") { onPaste(item) }
                                        }
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 8)
                        }
                        .onChange(of: viewModel.selectedIndex) { idx in
                            guard idx >= 0, idx < filtered.count else { return }
                            withAnimation(.easeOut(duration: 0.14)) { proxy.scrollTo(filtered[idx].id, anchor: .center) }
                        }
                    }
                    .frame(width: 374)

                    Rectangle().fill(Color(hex: 0x475569).opacity(0.32)).frame(width: 1)

                    VStack(spacing: 0) {
                        if let item = selectedItem {
                            Group {
                                if item.isImage, let url = item.imageURL, let image = NSImage(contentsOf: url) {
                                    VStack(spacing: 8) {
                                        Image(nsImage: image)
                                            .resizable().aspectRatio(contentMode: .fit)
                                            .frame(maxWidth: .infinity, maxHeight: 180)
                                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(spFuchsia.opacity(0.34), lineWidth: 0.8))
                                        Text("\(item.imageWidth ?? 0) × \(item.imageHeight ?? 0)  ·  \(item.imageFileName ?? "")")
                                            .font(.system(size: 10.5)).foregroundColor(spSlate).lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                                    .padding(12)
                                } else {
                                    ScrollView(.vertical, showsIndicators: false) {
                                        Text(item.text ?? "")
                                            .font(spIsCodeLike(item.text ?? "") ? .system(size: 11.5, weight: .regular, design: .monospaced) : .system(size: 12.5, weight: .regular))
                                            .foregroundColor(spIsCodeLike(item.text ?? "") ? spEmerald : Color(hex: 0xE2E8F0))
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .textSelection(.enabled)
                                            .padding(12)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            Rectangle().fill(Color(hex: 0x475569).opacity(0.32)).frame(height: 1)

                            VStack(spacing: 0) {
                                InspectorRow(label: "Type", value: inspectorType(for: item))
                                spotlightDivider
                                InspectorRow(label: "Characters", value: item.isImage ? "—" : "\(item.text?.count ?? 0)")
                                spotlightDivider
                                InspectorRow(label: "Copied", value: item.timestamp.relativeString)
                                if item.isPinned {
                                    spotlightDivider
                                    HStack {
                                        Text("Status").font(.system(size: 10.5, weight: .medium)).foregroundColor(spSlate)
                                        Spacer()
                                        Text("★ Pinned")
                                            .font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundColor(spAmber)
                                            .padding(.horizontal, 6).padding(.vertical, 3)
                                            .background(Capsule().fill(spAmber.opacity(0.15)))
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                }
                            }
                            .background(Color(hex: 0x191C26))
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "eye.slash").font(.system(size: 20)).foregroundColor(spSlate.opacity(0.55))
                                Text("No selection").font(.system(size: 12)).foregroundColor(spSlate)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                    }
                    .frame(width: 306)
                    .background(Color(hex: 0x171A24))
                }
                .frame(height: 300)
            }

            spotlightDivider
            HStack(spacing: 0) {
                Text("\(filtered.count) item\(filtered.count == 1 ? "" : "s")")
                    .font(.system(size: 11, weight: .medium)).foregroundColor(spSlate)
                Spacer()
                HStack(spacing: 10) {
                    HintLabel(key: "↑↓", title: "Navigate")
                    HintLabel(key: "⏎", title: "Paste")
                    HintLabel(key: "⌘⌫", title: "Delete")
                    HintLabel(key: "Esc", title: "Close")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Color(hex: 0x141720))
        }
        .frame(width: 680, height: 448)
        .background(spotlightCanvas)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0x64708A).opacity(0.34), lineWidth: 1))
        .shadow(color: .black.opacity(0.50), radius: 22, x: 0, y: 9)
        .onAppear { viewModel.selectedIndex = 0; store.isAccessibilityGranted = AXIsProcessTrusted() }
        .onReceive(NotificationCenter.default.publisher(for: .floatingPanelDidCancel)) { _ in onClose() }
        .background(KeyEventHandling(viewModel: viewModel, count: filtered.count, onEnter: { pasteSelected() }, onEscape: onClose))
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(spBrightIndigo)
            Text("MyClipboard").font(.system(size: 13, weight: .semibold)).foregroundColor(spWhite)
            Text("\(filtered.count)")
                .font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundColor(spSlate)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: 0x2A3042)))
                .overlay(Capsule().stroke(Color(hex: 0x475569).opacity(0.45), lineWidth: 0.5))
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                ForEach(0..<spotlightFilterTitles.count, id: \.self) { idx in
                    Button(action: { viewModel.filterTab = idx; viewModel.selectedIndex = 0 }) {
                        Text(spotlightFilterTitles[idx])
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(viewModel.filterTab == idx ? .white : spSlate)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background {
                                if viewModel.filterTab == idx {
                                    Capsule().fill(LinearGradient(colors: [spIndigo, spViolet], startPoint: .leading, endPoint: .trailing))
                                        .shadow(color: spIndigo.opacity(0.32), radius: 5, x: 0, y: 2)
                                } else {
                                    Capsule().fill(Color(hex: 0x272C3A))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("⇧⌘C")
                .font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundColor(Color(hex: 0xCBD5E1))
                .padding(.horizontal, 6).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(hex: 0x262B3D)))
                .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 4).fill(Color(hex: 0x475569).opacity(0.75)).frame(height: 0.5).padding(.horizontal, 1) }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color(hex: 0x1E2230))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(spBrightIndigo).font(.system(size: 12, weight: .semibold))
            TextField("Search clipboard…", text: queryBinding)
                .textFieldStyle(.plain).font(.system(size: 12.5, weight: .regular))
                .foregroundColor(spWhite)
                .onSubmit { if !filtered.isEmpty { pasteSelected() } }
            if !viewModel.query.isEmpty {
                Button(action: { viewModel.query = ""; viewModel.selectedIndex = 0 }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(spSlate).font(.system(size: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: 0x1E2230)))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(LinearGradient(colors: [spIndigo.opacity(0.72), spViolet.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(Color(hex: 0x171A24))
    }

    private var spotlightCanvas: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Color(hex: 0x0F1117), Color(hex: 0x161922)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.92)
        }
    }

    private var spotlightDivider: some View {
        Rectangle().fill(Color(hex: 0x475569).opacity(0.32)).frame(height: 1)
    }

    private func spotlightRowGlow(isActive: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(LinearGradient(
                colors: isActive ? [spIndigo.opacity(0.22), spViolet.opacity(0.10)] : [Color.clear, Color.clear],
                startPoint: .leading, endPoint: .trailing
            ))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isActive ? spBrightIndigo.opacity(0.30) : Color.clear, lineWidth: 0.7)
            }
    }

    private func inspectorType(for item: ClipboardItem) -> String {
        if item.isImage { return "Image" }
        if spIsLink(item) { return "Link" }
        if let text = item.text, spExactHexColor(text) != nil { return "Color" }
        if let text = item.text, spIsCodeLike(text) { return "Code" }
        return "Text"
    }

    private func pasteSelected() {
        guard !filtered.isEmpty, viewModel.selectedIndex >= 0, viewModel.selectedIndex < filtered.count else { return }
        onPaste(filtered[viewModel.selectedIndex])
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct InspectorRow: View {
    var label: String
    var value: String
    var body: some View {
        HStack {
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundColor(spSlate)
            Spacer()
            Text(value).font(.system(size: 10.5, weight: .semibold)).foregroundColor(Color(hex: 0xE2E8F0)).lineLimit(1)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
    }
}

private struct HintLabel: View {
    var key: String
    var title: String
    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                .foregroundColor(Color(hex: 0xCBD5E1))
                .padding(.horizontal, 5).padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color(hex: 0x262B3D)))
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x475569).opacity(0.75)).frame(height: 0.5).padding(.horizontal, 1)
                }
            Text(title).font(.system(size: 10.5)).foregroundColor(spSlate)
        }
    }
}

private struct SpotlightCategoryIcon: View {
    let item: ClipboardItem
    private var color: Color {
        if item.isImage { return spFuchsia }
        if spIsLink(item) { return spSky }
        if let text = item.text, spExactHexColor(text) != nil { return spBrightIndigo }
        if let text = item.text, spIsCodeLike(text) { return spEmerald }
        return spBrightIndigo
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.18)).frame(width: 30, height: 30)
            if let text = item.text, let swatch = spExactHexColor(text), !item.isImage {
                Circle().fill(swatch).frame(width: 15, height: 15)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                    .frame(width: 30, height: 30)
            } else if item.isImage, let url = item.imageURL, let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: item.isImage ? "photo.fill" : (spIsLink(item) ? "link" : ((item.text.map(spIsCodeLike) ?? false) ? "terminal.fill" : "doc.text.fill")))
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(color).frame(width: 30, height: 30)
            }
            if spIsLink(item) {
                Text("URL").font(.system(size: 6.5, weight: .heavy, design: .rounded))
                    .foregroundColor(Color(hex: 0x0F172A)).padding(.horizontal, 3).padding(.vertical, 1)
                    .background(Capsule().fill(spSky)).overlay(Capsule().stroke(Color(hex: 0xE0F2FE), lineWidth: 0.5))
                    .offset(x: 5, y: 4)
            }
        }
        .frame(width: 30, height: 30)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(color.opacity(0.24), lineWidth: 0.6))
    }
}

struct SpotlightRow: View {
    let item: ClipboardItem
    var isSelected: Bool
    var isHovered: Bool = false

    private var isLink: Bool { spIsLink(item) }
    private var isCode: Bool { item.text.map(spIsCodeLike) ?? false }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            SpotlightCategoryIcon(item: item)
            VStack(alignment: .leading, spacing: 3) {
                if item.isImage {
                    Text("Image  \(item.imageWidth ?? 0) × \(item.imageHeight ?? 0)")
                        .font(.system(size: 12.5, weight: .medium)).foregroundColor(isSelected || isHovered ? spWhite : Color(hex: 0xE2E8F0)).lineLimit(1)
                } else {
                    Text(item.text ?? "")
                        .font(isCode ? .system(size: 11.5, weight: .medium, design: .monospaced) : .system(size: 12.5, weight: .medium))
                        .foregroundColor(isCode ? spEmerald : (isSelected || isHovered ? spWhite : Color(hex: 0xE2E8F0)))
                        .lineLimit(2).truncationMode(.tail)
                }
                HStack(spacing: 5) {
                    Text(item.timestamp.relativeString).font(.system(size: 10)).foregroundColor(spSlate.opacity(0.88))
                    Text("·").font(.system(size: 10)).foregroundColor(spSlate.opacity(0.5))
                    if !item.isImage, let text = item.text {
                        Text("\(text.count) chars").font(.system(size: 10)).foregroundColor(spSlate.opacity(0.78))
                    } else if item.isImage {
                        Text("Image").font(.system(size: 10)).foregroundColor(spSlate.opacity(0.78))
                    }
                    if item.isPinned {
                        Text("★ Pinned")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundColor(spAmber)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(spAmber.opacity(0.14)))
                            .overlay(Capsule().stroke(spAmber.opacity(0.28), lineWidth: 0.5))
                    }
                }
            }
            Spacer(minLength: 6)
            if isSelected {
                Image(systemName: "return")
                    .foregroundColor(spSlate).font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 4)
                    .background(Capsule().fill(Color(hex: 0x262B3D)))
                    .overlay(Capsule().stroke(Color(hex: 0x475569).opacity(0.5), lineWidth: 0.5))
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 10)
        .contentShape(Rectangle())
    }
}

// MARK: - Key handling via NSView (no view-local state)

struct KeyEventHandling: NSViewRepresentable {
    @ObservedObject var viewModel: SpotlightViewModel
    var count: Int
    var onEnter: () -> Void
    var onEscape: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = KeyHandlingView()
        view.viewModel = viewModel
        view.countProvider = { [weak viewModel] in viewModel != nil ? count : 0 }
        view.onEnter = onEnter
        view.onEscape = onEscape
        view.updateCount(count)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        guard let view = nsView as? KeyHandlingView else { return }
        view.viewModel = viewModel
        view.onEnter = onEnter
        view.onEscape = onEscape
        view.updateCount(count)
    }
}

final class KeyHandlingView: NSView {
    weak var viewModel: SpotlightViewModel?
    var onEnter: (() -> Void)?
    var onEscape: (() -> Void)?
    var countProvider: (() -> Int)?
    private var currentCount: Int = 0

    func updateCount(_ count: Int) { currentCount = count }

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.makeFirstResponder(self)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 126:
            guard let model = viewModel else { return }
            model.selectedIndex = max(0, model.selectedIndex - 1)
        case 125:
            guard let model = viewModel else { return }
            model.selectedIndex = min(max(0, currentCount - 1), model.selectedIndex + 1)
        case 36, 76:
            onEnter?()
        case 53:
            onEscape?()
        default:
            super.keyDown(with: event)
        }
    }
}
