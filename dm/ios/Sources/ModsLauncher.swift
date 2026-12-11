// Mods (nxnative-auto): replacement game files the player adds from the launcher (Documents/mods/<name>/romfs/..., the usual Switch LayeredFS layout). Ported from
// raccoon-mortgage-simulator's Mods.swift, kept in a file of its own so the upstream launcher changes by two lines only (Launcher.swift: ModsRow in the main page, and
// ModStore.applyEnv at Play). The import and the per-mod check are the host's (dm/host/hle_mods.c, mods_zip.h, mods.h; mods_api.h through DmIOS-Bridging-Header.h).
// At Play the romfs folders of the mods that are on go in front of DM_ROMFS_OVERLAY, top of the list first, which the host's rom mount already reads (hle_fs.c); with none on
// the variable is left as main.m set it. No merged resource size table (RSTB): a mod's own copy of the table is served like any other file of it, as Switch mod loaders do.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ModStore: ObservableObject {
    struct Mod: Identifiable, Equatable {
        let id: String            // its folder's name
        var on: Bool
        var valid: Bool           // it has a romfs folder (and a name the ':'-separated list can carry)
        var files = 0
        var bytes: Int64 = 0
        var note = ""
        var warn = false
    }
    static let shared = ModStore()
    static var dir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("mods", isDirectory: true) }
    private static let orderKey = "dm.mods.order", offKey = "dm.mods.off"
    /// DM_ROMFS_OVERLAY as main.m left it (the app's own mod folders, an env file's), taken once: Play pressed again does not stack the mods twice
    private static let baseOverlay: String? = getenv("DM_ROMFS_OVERLAY").map { String(cString: $0) }
    @Published private(set) var mods: [Mod] = []
    @Published private(set) var busy = false
    @Published var message: String?
    private var generation = 0
    var enabledCount: Int { mods.filter { $0.on && $0.valid }.count }
    init() { _ = Self.baseOverlay; mods = Self.scan() }

    /// The folders in Documents/mods (hidden ones are the import's work folders), in the saved order, then new ones by name; each on unless turned off
    static func scan() -> [Mod] {
        let fm = FileManager.default
        let names = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { n in
            var d: ObjCBool = false
            return !n.hasPrefix(".") && fm.fileExists(atPath: dir.appendingPathComponent(n).path, isDirectory: &d) && d.boolValue
        }
        let defaults = UserDefaults.standard
        let order = defaults.stringArray(forKey: orderKey) ?? [], off = Set(defaults.stringArray(forKey: offKey) ?? [])
        let listed = order.filter(names.contains) + names.filter { !order.contains($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return listed.map { n in
            var d: ObjCBool = false
            let romfs = fm.fileExists(atPath: dir.appendingPathComponent(n).appendingPathComponent("romfs").path, isDirectory: &d) && d.boolValue
            return Mod(id: n, on: !off.contains(n), valid: romfs && !n.contains(":"))
        }
    }

    /// At Play: the romfs folders of the mods that are on, top first, in front of the overlay main.m set. Unchanged when none is on
    @discardableResult static func applyEnv() -> Int {
        let _ = shared   // baseOverlay is taken before the first change
        let on = scan().filter { $0.on && $0.valid }.map { dir.appendingPathComponent($0.id).appendingPathComponent("romfs").path }
        let list = on + (baseOverlay.map { [$0] } ?? []).filter { !$0.isEmpty }
        if list.isEmpty { unsetenv("DM_ROMFS_OVERLAY") } else { setenv("DM_ROMFS_OVERLAY", list.joined(separator: ":"), 1) }
        fputs("launcher: \(on.count) mod(s) on\(on.isEmpty ? "" : ": " + on.joined(separator: ", "))\n", stderr)
        return on.count
    }

    func reload() {
        var list = Self.scan()
        for i in list.indices { if let old = mods.first(where: { $0.id == list[i].id }) { list[i].files = old.files; list[i].bytes = old.bytes; list[i].note = old.note; list[i].warn = old.warn } }
        mods = list; save(); check()
    }
    private func save() {
        UserDefaults.standard.set(mods.map(\.id), forKey: Self.orderKey)
        UserDefaults.standard.set(mods.filter { !$0.on }.map(\.id), forKey: Self.offKey)
    }
    func setOn(_ id: String, _ on: Bool) {
        guard let i = mods.firstIndex(where: { $0.id == id }) else { return }
        mods[i].on = on; save(); check()
    }
    func move(from: IndexSet, to: Int) { mods.move(fromOffsets: from, toOffset: to); save(); check() }
    func delete(_ id: String) {
        do { try FileManager.default.removeItem(at: Self.dir.appendingPathComponent(id)) } catch { message = "\(id) couldn't be deleted: \(error.localizedDescription)" }
        reload()
    }

    /// Each mod's files and size, what the host's check finds (dm_mods_check), and which of its files a mod above it that is on also has
    private func check() {
        generation += 1
        let gen = generation, list = mods
        DispatchQueue.global(qos: .utility).async {
            var seen: [String: String] = [:]   // file -> the first mod that is on and has it
            var out = list
            for i in out.indices {
                let m = out[i]
                guard m.valid else {
                    out[i].note = m.id.contains(":") ? "Its name has a colon (:). Rename the folder in the Files app." : "No romfs folder inside, so it isn't used. A mod's files go in a folder named romfs."
                    out[i].warn = true; continue
                }
                let romfs = Self.dir.appendingPathComponent(m.id).appendingPathComponent("romfs")
                var files: [String] = [], bytes: Int64 = 0
                if let e = FileManager.default.enumerator(atPath: romfs.path) {
                    while let rel = e.nextObject() as? String {
                        guard let a = e.fileAttributes, a[.type] as? FileAttributeType == .typeRegular, !rel.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { continue }
                        files.append(rel); bytes += (a[.size] as? NSNumber)?.int64Value ?? 0
                    }
                }
                var c = [Int32](repeating: 0, count: 6)
                romfs.path.withCString { dm_mods_check($0, &c) }
                var lines = ["\(files.count) file\(files.count == 1 ? "" : "s") · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"]
                var warn = false
                if c[1] > 0 && c[4] > 0 {
                    lines.append("\(c[1]) file\(c[1] == 1 ? " is" : "s are") bigger than the original\(c[1] == 1 ? "" : "s"). The mod's own size table is used.")
                } else if c[1] > 0 && c[5] != 0 {
                    lines.append("\(c[1]) file\(c[1] == 1 ? " is" : "s are") bigger than the original\(c[1] == 1 ? "" : "s"). If the game crashes loading \(c[1] == 1 ? "it" : "them"), turn this mod off.")
                    warn = true
                }
                if m.on {
                    var under: [String: Int] = [:]
                    for f in files { if let top = seen[f] { under[top, default: 0] += 1 } else { seen[f] = m.id } }
                    for (top, n) in under.sorted(by: { $0.key < $1.key }) { lines.append("\(n) of its files are also in \(top), higher in the list, so \(top)'s are used.") }
                }
                out[i].files = files.count; out[i].bytes = bytes; out[i].note = lines.joined(separator: "\n"); out[i].warn = warn
            }
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                for o in out { if let i = self.mods.firstIndex(where: { $0.id == o.id }) { self.mods[i].files = o.files; self.mods[i].bytes = o.bytes; self.mods[i].note = o.note; self.mods[i].warn = o.warn } }
            }
        }
    }

    /// What the Files picker gave: .zip files or folders. Each is opened on the picker's callback (a copy in the app's Inbox, or a folder in place), then read by
    /// dm_mods_import, which takes a folder as it is. No NSFileCoordinator: an app run inside LiveContainer lacks the identity it needs
    func importItems(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let fm = FileManager.default
        let picked: [(url: URL, scoped: Bool)] = urls.map { ($0, $0.startAccessingSecurityScopedResource()) }
        busy = true; message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var added: [String] = [], notes: [String] = []
            for p in picked {
                var d: ObjCBool = false
                let folder = fm.fileExists(atPath: p.url.path, isDirectory: &d) && d.boolValue
                let r = Self.importZip(p.url.path, name: folder ? p.url.lastPathComponent : p.url.deletingPathExtension().lastPathComponent)
                added += r.added
                if !r.msg.isEmpty { notes.append(urls.count > 1 ? "\(p.url.lastPathComponent): \(r.msg)" : r.msg) }
                if p.scoped { p.url.stopAccessingSecurityScopedResource() }
                if p.url.path.contains("-Inbox/") || p.url.path.hasPrefix(fm.temporaryDirectory.path) { try? fm.removeItem(at: p.url) }   // the picker's copy
            }
            DispatchQueue.main.async { self.finish(added: added, notes: notes) }
        }
    }
    /// .zip files copied straight into the mods folder with the Files app: imported when the page opens, then removed; one that can't be is renamed <name>.not-imported
    func importDropped() {
        guard !busy else { return }
        let fm = FileManager.default
        let files = ((try? fm.contentsOfDirectory(atPath: Self.dir.path)) ?? []).filter { n in
            var d: ObjCBool = false
            return !n.hasPrefix(".") && !n.hasSuffix(".not-imported") && fm.fileExists(atPath: Self.dir.appendingPathComponent(n).path, isDirectory: &d) && !d.boolValue
        }
        guard !files.isEmpty else { return }
        busy = true; message = nil
        DispatchQueue.global(qos: .userInitiated).async {
            var added: [String] = [], notes: [String] = []
            for f in files {
                let u = Self.dir.appendingPathComponent(f)
                let r = Self.importZip(u.path, name: u.deletingPathExtension().lastPathComponent)
                added += r.added
                if r.count > 0 { try? fm.removeItem(at: u) } else { try? fm.moveItem(at: u, to: u.appendingPathExtension("not-imported")) }
                if !r.msg.isEmpty { notes.append("\(f): \(r.msg)") }
            }
            DispatchQueue.main.async { self.finish(added: added, notes: notes) }
        }
    }
    private func finish(added: [String], notes: [String]) {
        busy = false
        if !added.isEmpty {   // new mods go to the top, on
            let order = UserDefaults.standard.stringArray(forKey: Self.orderKey) ?? []
            UserDefaults.standard.set(added + order.filter { !added.contains($0) }, forKey: Self.orderKey)
        }
        message = ((added.isEmpty ? [] : ["Added \(added.joined(separator: ", "))."]) + notes).joined(separator: " ")
        reload()
    }
    private static func importZip(_ path: String, name: String) -> (count: Int, msg: String, added: [String]) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var msg = [CChar](repeating: 0, count: 1024), added = [CChar](repeating: 0, count: 4096)
        let n = dm_mods_import(path, dir.path, name, &msg, msg.count, &added, added.count)
        fputs("launcher: mods: import \(path): \(n) added: \(String(cString: msg))\n", stderr)
        return (Int(n), String(cString: msg), String(cString: added).split(separator: "\n").map(String.init))
    }
}

/// The launcher's Mods row (a card in the main page): how many are on, and the Mods sheet on a tap
struct ModsRow: View {
    @ObservedObject private var store = ModStore.shared
    @State private var open = false
    var body: some View {
        Box(inset: false) {
            Button { open = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "puzzlepiece.extension").foregroundStyle(store.enabledCount > 0 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 20)
                    Text("Mods")
                    Spacer(minLength: 8)
                    Text(store.mods.isEmpty ? "None" : "\(store.enabledCount) of \(store.mods.count) on").foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(.tertiary).accessibilityHidden(true)
                }
                .padding(.horizontal, 10).padding(.vertical, 8).frame(minHeight: 40)
                .contentShape(.rect)
            }
            .buttonStyle(PressRow())
            .accessibilityHint("Opens the mods: add a .zip or a folder, turn them on or off, change their order")
        }
        .sheet(isPresented: $open) { ModsSheet(store: store) }
    }
}

/// Add a .zip or a folder, the installed mods with a switch each, their order (top wins) and delete
private struct ModsSheet: View {
    @ObservedObject var store: ModStore
    @Environment(\.dismiss) private var dismiss
    @State private var picking: ModPicker.Kind?
    @State private var deleting: ModStore.Mod?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { picking = .file } label: {
                        Label { VStack(alignment: .leading, spacing: 2) { Text("Add mod (.zip)"); Text("A .zip file from Files").font(.caption).foregroundStyle(.secondary) } }
                              icon: { Image(systemName: "square.and.arrow.down") }
                    }
                    Button { picking = .folder } label: {
                        Label { VStack(alignment: .leading, spacing: 2) { Text("Add mod folder"); Text("A folder with romfs inside").font(.caption).foregroundStyle(.secondary) } }
                              icon: { Image(systemName: "folder") }
                    }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if store.busy { HStack(spacing: 6) { ProgressView(); Text("Importing…") } }
                        if let m = store.message, !m.isEmpty { Text(m).foregroundStyle(.tint) }
                        Text("Mods use the Switch layout: <name>/romfs/… Only game-file mods work here; code (exefs) mods have to be built into the app.")
                    }
                }
                .disabled(store.busy)
                if !store.mods.isEmpty {
                    Section {
                        ForEach(store.mods) { mod in
                            ModItem(mod: mod, on: Binding(get: { mod.on }, set: { store.setOn(mod.id, $0) }))
                                .swipeActions { Button(role: .destructive) { deleting = mod } label: { Label("Delete", systemImage: "trash") } }
                        }
                        .onMove { store.move(from: $0, to: $1) }
                    } header: {
                        Text("Installed · top of the list wins")
                    } footer: {
                        Text("When two mods change the same file, the higher one is used. Mods load when you press Play; turn them all off to play the game as it is.")
                    }
                }
            }
            .navigationTitle("Mods")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if store.mods.count > 1 { ToolbarItem(placement: .topBarLeading) { EditButton() } }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { store.reload(); store.importDropped() }
        .sheet(item: $picking) { kind in
            ModPicker(kind: kind, onPick: { urls in picking = nil; store.importItems(urls) }, onCancel: { picking = nil }).ignoresSafeArea()
        }
        .confirmationDialog(deleting.map { "Delete \($0.id)?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) { if let d = deleting { store.delete(d.id) }; deleting = nil }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }
}

private struct ModItem: View {
    let mod: ModStore.Mod
    @Binding var on: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(mod.id).lineLimit(2)
                if !mod.note.isEmpty { Text(mod.note).font(.caption).foregroundStyle(mod.warn ? Color.orange : Color.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: $on).labelsHidden().disabled(!mod.valid)
        }
        .padding(.vertical, 2)
    }
}

/// Files. A .zip as a copy (the system copies it into the app first, which an app inside LiveContainer needs); a folder opened in place where the system allows it
private struct ModPicker: UIViewControllerRepresentable {
    enum Kind: String, Identifiable { case file, folder; var id: String { rawValue } }
    let kind: Kind
    let onPick: ([URL]) -> Void
    let onCancel: () -> Void
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = kind == .folder
            ? UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
            : UIDocumentPickerViewController(forOpeningContentTypes: [.zip, .archive, .data], asCopy: true)
        picker.allowsMultipleSelection = false
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick, onCancel: onCancel) }
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: ([URL]) -> Void
        let onCancel: () -> Void
        init(onPick: @escaping ([URL]) -> Void, onCancel: @escaping () -> Void) { self.onPick = onPick; self.onCancel = onCancel }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { onPick(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { onCancel() }
    }
}
