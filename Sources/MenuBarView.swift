import SwiftUI
import AppKit
import ServiceManagement

// MARK: - View Model (UI state stays in the observable model)
@MainActor
final class MenuBarViewModel: ObservableObject {
    @Published var hoveredID: UUID?
    @Published var searchText: String = ""
    @Published var filterTab: Int = 0 // 0 All 1 Pinned 2 Links 3 Images
    @Published var launchAtLogin: Bool = {
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
        return false
    }()

    func refreshLaunchStatus() {
        if #available(macOS 13.0, *) { launchAtLogin = SMAppService.mainApp.status == .enabled }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSSound.beep()
                refreshLaunchStatus()
            }
        }
    }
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

private let menuFilterTitles = ["All", "Pinned", "Links", "Images"]
private let menuIndigo = Color(hex: 0x6366F1)
private let menuViolet = Color(hex: 0x8B5CF6)
private let menuBrightIndigo = Color(hex: 0x818CF8)
private let menuSlate = Color(hex: 0x94A3B8)
private let menuWhite = Color(hex: 0xF8FAFC)
private let menuEmerald = Color(hex: 0x34D399)
private let menuSky = Color(hex: 0x38BDF8)
private let menuFuchsia = Color(hex: 0xE879F9)
private let menuAmber = Color(hex: 0xFBBF24)
private let menuRose = Color(hex: 0xFB7185)

private func mbIsLink(_ item: ClipboardItem) -> Bool {
    guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return false }
    return text.hasPrefix("http://") || text.hasPrefix("https://")
}

private func mbIsCodeLike(_ text: String) -> Bool {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = value.lowercased()
    if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return false }
    return ["cd ", "git ", "sudo ", "{", "func ", "import ", "./", "$ ", "> ", "brew ", "npm ", "let ", "var ", "class "].contains(where: { lower.hasPrefix($0) })
        || value.contains("`")
        || (value.contains(";") && value.contains("="))
}

private func mbExactHexColor(_ text: String) -> Color? {
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let regex = try? NSRegularExpression(pattern: "^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{3})$"),
          regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil else { return nil }
    let digits = String(value.dropFirst())
    let expanded = digits.count == 3 ? digits.map { String(repeating: String($0), count: 2) }.joined() : digits
    guard let hex = UInt(expanded, radix: 16) else { return nil }
    return Color(hex: hex)
}

struct MenuBarView: View {
    @ObservedObject var store: ClipboardStore
    @ObservedObject var viewModel: MenuBarViewModel
    var onSelect: (ClipboardItem) -> Void
    var onClosePopover: () -> Void

    init(store: ClipboardStore, viewModel: MenuBarViewModel = MenuBarViewModel(), onSelect: @escaping (ClipboardItem) -> Void, onClosePopover: @escaping () -> Void) {
        self.store = store
        self.viewModel = viewModel
        self.onSelect = onSelect
        self.onClosePopover = onClosePopover
    }

    private var filtered: [ClipboardItem] {
        var items = store.items
        let query = viewModel.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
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
        case 2: items = items.filter { mbIsLink($0) }
        case 3: items = items.filter { $0.isImage }
        default: break
        }
        return items
    }

    private var searchBinding: Binding<String> {
        Binding(get: { viewModel.searchText }, set: { viewModel.searchText = $0 })
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            menuDivider
            searchBar
            menuDivider

            if !store.isAccessibilityGranted {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(menuAmber).font(.system(size: 11))
                    Text("Enable Accessibility for auto-paste")
                        .font(.system(size: 11, weight: .medium)).foregroundColor(menuWhite)
                    Spacer(minLength: 4)
                    Button("Open Settings") { openAccessibility() }
                        .controlSize(.mini).buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 11).padding(.vertical, 8)
                .background(Color(hex: 0x282318))
                menuDivider
            }

            if filtered.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "tray")
                        .font(.system(size: 22, weight: .light)).foregroundColor(menuBrightIndigo.opacity(0.7))
                    Text(store.items.isEmpty ? "No clipboard history yet" : "No matches")
                        .font(.system(size: 12, weight: .medium)).foregroundColor(menuWhite)
                    if store.items.isEmpty {
                        Text("Copy text or images to see them here.")
                            .font(.system(size: 11)).foregroundColor(menuSlate)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .padding()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 4) {
                        ForEach(filtered) { item in
                            let isHovered = viewModel.hoveredID == item.id
                            MenuRow(item: item, isHovered: isHovered,
                                    onSelect: { onSelect(item) },
                                    onPin: { store.togglePin(item) },
                                    onDelete: { store.delete(item) })
                                .background(menuRowGlow(isActive: isHovered))
                                .overlay(alignment: .leading) {
                                    if isHovered {
                                        RoundedRectangle(cornerRadius: 1)
                                            .fill(menuBrightIndigo.opacity(0.75))
                                            .frame(width: 2)
                                            .padding(.vertical, 7)
                                            .shadow(color: menuBrightIndigo.opacity(0.45), radius: 5)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .onHover { hovering in viewModel.hoveredID = hovering ? item.id : nil }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
                .frame(height: min(380, max(120, CGFloat(filtered.count) * 56)))
            }

            menuDivider
            HStack(spacing: 12) {
                MenuKeyHint(key: "↑↓", title: "Move")
                MenuKeyHint(key: "⏎", title: "Paste")
                MenuKeyHint(key: "Esc", title: "Close")
                Spacer()
                Text("⌘⇧C")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(menuSlate.opacity(0.8))
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Color(hex: 0x141720))

            menuDivider
            HStack(spacing: 8) {
                Button(action: { store.clearUnpinned() }) {
                    HStack(spacing: 5) {
                        Image(systemName: "trash").font(.system(size: 10, weight: .medium))
                        Text("Clear").font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(store.items.filter { !$0.isPinned }.isEmpty ? menuSlate.opacity(0.45) : menuWhite)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x262B3D)))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0x475569).opacity(0.55), lineWidth: 0.6))
                }
                .disabled(store.items.filter { !$0.isPinned }.isEmpty)
                .buttonStyle(.plain)

                Spacer(minLength: 3)

                Toggle(isOn: Binding(
                    get: { viewModel.launchAtLogin },
                    set: { viewModel.setLaunchAtLogin($0) }
                )) { Text("Launch at Login").font(.system(size: 10)).foregroundColor(menuSlate) }
                    .toggleStyle(.switch).controlSize(.mini)

                Button(action: { NSApp.terminate(nil) }) {
                    Text("Quit").font(.system(size: 11, weight: .medium))
                        .foregroundColor(menuWhite)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color(hex: 0x262B3D)))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(hex: 0x475569).opacity(0.55), lineWidth: 0.6))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("q", modifiers: .command)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Color(hex: 0x191C26))
        }
        .frame(width: 400)
        .background(menuCanvas)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(hex: 0x64708A).opacity(0.34), lineWidth: 1))
        .shadow(color: .black.opacity(0.48), radius: 20, x: 0, y: 8)
        .onAppear { viewModel.refreshLaunchStatus() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(menuBrightIndigo)
            Text("MyClipboard").font(.system(size: 13, weight: .semibold)).foregroundColor(menuWhite)
            Text("\(filtered.count)")
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .foregroundColor(menuSlate)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Capsule().fill(Color(hex: 0x2A3042)))
                .overlay(Capsule().stroke(Color(hex: 0x475569).opacity(0.45), lineWidth: 0.5))
            Spacer(minLength: 5)
            HStack(spacing: 4) {
                ForEach(0..<menuFilterTitles.count, id: \.self) { idx in
                    Button(action: { viewModel.filterTab = idx }) {
                        Text(menuFilterTitles[idx])
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(viewModel.filterTab == idx ? .white : menuSlate)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background {
                                if viewModel.filterTab == idx {
                                    Capsule().fill(LinearGradient(colors: [menuIndigo, menuViolet], startPoint: .leading, endPoint: .trailing))
                                        .shadow(color: menuIndigo.opacity(0.32), radius: 5, x: 0, y: 2)
                                } else {
                                    Capsule().fill(Color(hex: 0x272C3A))
                                }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }
            Button(action: { onClosePopover() }) {
                Image(systemName: "xmark")
                    .foregroundColor(menuSlate).font(.system(size: 10, weight: .semibold))
                    .frame(width: 21, height: 21)
                    .background(Circle().fill(Color(hex: 0x272C3A)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(Color(hex: 0x1E2230))
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(menuBrightIndigo).font(.system(size: 12, weight: .semibold))
            TextField("Search clipboard…", text: searchBinding)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .regular))
                .foregroundColor(menuWhite)
            if !viewModel.searchText.isEmpty {
                Button(action: { viewModel.searchText = "" }) {
                    Image(systemName: "xmark.circle.fill").foregroundColor(menuSlate).font(.system(size: 12))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color(hex: 0x1E2230)))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(LinearGradient(colors: [menuIndigo.opacity(0.72), menuViolet.opacity(0.62)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Color(hex: 0x171A24))
    }

    private var menuCanvas: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(colors: [Color(hex: 0x0F1117), Color(hex: 0x161922)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .opacity(0.92)
        }
    }

    private var menuDivider: some View {
        Rectangle().fill(Color(hex: 0x475569).opacity(0.32)).frame(height: 1)
    }

    private func menuRowGlow(isActive: Bool) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(LinearGradient(
                colors: isActive ? [menuIndigo.opacity(0.22), menuViolet.opacity(0.10)] : [Color.clear, Color.clear],
                startPoint: .leading, endPoint: .trailing
            ))
            .overlay {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .stroke(isActive ? menuBrightIndigo.opacity(0.28) : Color.clear, lineWidth: 0.7)
            }
    }

    private func openAccessibility() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

private struct MenuKeyHint: View {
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
            Text(title).font(.system(size: 9.5)).foregroundColor(Color(hex: 0x94A3B8))
        }
    }
}

private struct MenuCategoryIcon: View {
    let item: ClipboardItem
    private var color: Color {
        if item.isImage { return menuFuchsia }
        if mbIsLink(item) { return menuSky }
        if let text = item.text, mbExactHexColor(text) != nil { return menuBrightIndigo }
        if let text = item.text, mbIsCodeLike(text) { return menuEmerald }
        return menuBrightIndigo
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(color.opacity(0.18))
                .frame(width: 30, height: 30)
            if let text = item.text, let swatch = mbExactHexColor(text), !item.isImage {
                Circle().fill(swatch)
                    .frame(width: 15, height: 15)
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                    .frame(width: 30, height: 30)
            } else if item.isImage, let url = item.imageURL, let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            } else {
                Image(systemName: item.isImage ? "photo.fill" : (mbIsLink(item) ? "link" : ((item.text.map(mbIsCodeLike) ?? false) ? "terminal.fill" : "doc.text.fill")))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(color)
                    .frame(width: 30, height: 30)
            }
            if mbIsLink(item) {
                Text("URL")
                    .font(.system(size: 6.5, weight: .heavy, design: .rounded))
                    .foregroundColor(Color(hex: 0x0F172A))
                    .padding(.horizontal, 3).padding(.vertical, 1)
                    .background(Capsule().fill(menuSky))
                    .overlay(Capsule().stroke(Color(hex: 0xE0F2FE), lineWidth: 0.5))
                    .offset(x: 5, y: 4)
            }
        }
        .frame(width: 30, height: 30)
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(color.opacity(0.24), lineWidth: 0.6))
    }
}

struct MenuRow: View {
    let item: ClipboardItem
    var isHovered: Bool
    var onSelect: () -> Void
    var onPin: () -> Void
    var onDelete: () -> Void

    private var isLink: Bool { mbIsLink(item) }
    private var isCode: Bool { item.text.map(mbIsCodeLike) ?? false }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            MenuCategoryIcon(item: item)
            VStack(alignment: .leading, spacing: 3) {
                if item.isImage {
                    Text("Image  \(item.imageWidth ?? 0) × \(item.imageHeight ?? 0)")
                        .font(.system(size: 12.5, weight: .medium)).foregroundColor(isHovered ? menuWhite : Color(hex: 0xE2E8F0)).lineLimit(1)
                } else {
                    Text(item.text ?? "")
                        .font(isCode ? .system(size: 11.5, weight: .medium, design: .monospaced) : .system(size: 12.5, weight: .medium))
                        .foregroundColor(isCode ? menuEmerald : (isHovered ? menuWhite : Color(hex: 0xE2E8F0)))
                        .lineLimit(2).truncationMode(.tail)
                }
                HStack(spacing: 5) {
                    Text(item.timestamp.relativeString).font(.system(size: 10)).foregroundColor(menuSlate.opacity(0.85))
                    Text("·").font(.system(size: 10)).foregroundColor(menuSlate.opacity(0.5))
                    if let text = item.text, !item.isImage {
                        Text("\(text.count) chars").font(.system(size: 10)).foregroundColor(menuSlate.opacity(0.78))
                    } else if item.isImage {
                        Text("Image").font(.system(size: 10)).foregroundColor(menuSlate.opacity(0.78))
                    }
                    if item.isPinned {
                        Text("★ Pinned")
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundColor(menuAmber)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Capsule().fill(menuAmber.opacity(0.14)))
                            .overlay(Capsule().stroke(menuAmber.opacity(0.28), lineWidth: 0.5))
                    }
                }
            }
            Spacer(minLength: 4)
            if isHovered {
                HStack(spacing: 3) {
                    Button(action: onPin) {
                        Image(systemName: item.isPinned ? "pin.slash.fill" : "pin.fill")
                            .font(.system(size: 10, weight: .semibold)).foregroundColor(menuAmber)
                            .frame(width: 23, height: 22)
                    }
                    .buttonStyle(.plain).help(item.isPinned ? "Unpin" : "Pin")
                    Button(action: onDelete) {
                        Image(systemName: "trash.fill")
                            .font(.system(size: 10, weight: .semibold)).foregroundColor(menuRose)
                            .frame(width: 23, height: 22)
                    }
                    .buttonStyle(.plain).help("Delete (⌘⌫)")
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
                .background(Capsule().fill(Color(hex: 0x202536)))
                .overlay(Capsule().stroke(Color(hex: 0x475569).opacity(0.52), lineWidth: 0.6))
            }
        }
        .padding(.vertical, 7).padding(.horizontal, 10)
        .contentShape(Rectangle())
        .onTapGesture { onSelect() }
    }
}
