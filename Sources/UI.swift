import SwiftUI

struct PanelView: View {
    @ObservedObject var store: ClipStore
    @ObservedObject var updater = Updater.shared
    var onPick: (ClipItem) -> Void
    var onClose: () -> Void
    var onShowSettingsMenu: () -> Void

    @State private var query = ""
    @State private var selection: UUID?
    @FocusState private var focused: Bool

    private func match(_ i: ClipItem) -> Bool {
        query.isEmpty || i.title.localizedCaseInsensitiveContains(query)
    }
    private var pinned: [ClipItem] { store.pinned.filter(match) }
    private var recent: [ClipItem] { store.recent.filter(match) }
    private var visible: [ClipItem] { pinned + recent }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search clipboard…", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { if let s = selected { onPick(s) } }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
                    .onKeyPress(.escape) { onClose(); return .handled }
                if let rel = updater.availableRelease, !updater.isUpdating {
                    Button {
                        updater.downloadAndInstall(rel, userInitiated: true)
                    } label: {
                        Text("↑ v\(rel.version)")
                            .font(.caption2.bold())
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.green.opacity(0.22), in: Capsule())
                            .foregroundStyle(.green)
                    }
                    .buttonStyle(.plain)
                    .help("Install Clippy v\(rel.version) update")
                }
                Text("📌 \(store.pinned.count)/\(ClipStore.maxPins)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            Divider()

            if visible.isEmpty {
                Spacer()
                Text(store.items.isEmpty ? "Copy something and it will show up here." : "No matches.")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            if !pinned.isEmpty { header("Pinned"); ForEach(pinned) { row($0) } }
                            if !recent.isEmpty { header("Recent"); ForEach(recent) { row($0) } }
                        }
                        .padding(8)
                    }
                    .onChange(of: selection) { _, new in if let new { proxy.scrollTo(new) } }
                }
            }

            Divider()
            HStack(spacing: 10) {
                Text("↩ paste   ↑↓ navigate   esc close")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear history") { store.clearUnpinned() }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(action: onShowSettingsMenu) {
                    Image(systemName: "gearshape")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clippy Settings & Updates")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
        }
        .frame(width: 440, height: 580)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .bottom) {
            if let t = store.toast {
                Text(t)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.82), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.bottom, 44)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: store.toast)
        .onAppear { focused = true; selection = visible.first?.id }
        .onChange(of: query) { _, _ in selection = visible.first?.id }
        .onExitCommand(perform: onClose)
    }

    private var selected: ClipItem? { visible.first { $0.id == selection } ?? visible.first }

    private func move(_ d: Int) {
        guard !visible.isEmpty else { return }
        let i = visible.firstIndex { $0.id == selection } ?? 0
        selection = visible[max(0, min(visible.count - 1, i + d))].id
    }

    private func header(_ s: String) -> some View {
        Text(s.uppercased())
            .font(.caption2.bold())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 6)
            .padding(.bottom, 2)
    }

    private func row(_ item: ClipItem) -> some View {
        RowView(item: item, store: store, selected: item.id == selection) { onPick(item) }.id(item.id)
    }
}

struct RowView: View {
    let item: ClipItem
    let store: ClipStore
    let selected: Bool
    let pick: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            leading.frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(.system(size: 13))
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 4) {
                    Text(label)
                    Text("·")
                    Text(item.date, style: .relative)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            VStack(spacing: 6) {
                Button { store.togglePin(item) } label: {
                    Image(systemName: item.pinned ? "pin.fill" : "pin")
                        .foregroundStyle(item.pinned ? Color.orange : .secondary)
                }
                .help(item.pinned ? "Unpin" : "Pin")
                if hover || selected {
                    Button { store.delete(item) } label: { Image(systemName: "xmark") }.help("Delete")
                }
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .background(selected ? Color.accentColor.opacity(0.25) : (hover ? Color.primary.opacity(0.07) : .clear))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .contentShape(Rectangle())
        .onTapGesture(perform: pick)
        .onHover { hover = $0 }
    }

    private var label: String {
        let kind: String
        switch item.kind {
        case .text: kind = "Text"
        case .image: kind = "Image"
        case .files: kind = "Files"
        case .other: kind = "Other"
        }
        let fmts = item.reps.first?.count ?? 0
        return "\(kind) · \(fmts) format\(fmts == 1 ? "" : "s") · \(ByteCountFormatter.string(fromByteCount: Int64(item.bytes), countStyle: .file))"
    }

    @ViewBuilder private var leading: some View {
        if let img = NSImage(contentsOf: store.thumbURL(item)) {
            Image(nsImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            let name: String = {
                switch item.kind {
                case .text: return "text.alignleft"
                case .image: return "photo"
                case .files: return "doc.on.doc"
                case .other: return "questionmark.square"
                }
            }()
            Image(systemName: name)
                .font(.system(size: 22))
                .foregroundStyle(.secondary)
        }
    }
}
