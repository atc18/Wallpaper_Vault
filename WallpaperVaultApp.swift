import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - App entry

@main
struct WallpaperVaultApp: App {
    @StateObject private var store = Store()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .frame(minWidth: 900, minHeight: 560)
        }
    }
}

// MARK: - Model

struct WallpaperBundle: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let url: URL
}

// MARK: - Storage (each bundle is a real folder on disk)

@MainActor
final class Store: ObservableObject {
    @Published var bundles: [WallpaperBundle] = []
    @Published var images: [URL] = []
    @Published var selectedName: String? {
        didSet { loadImages() }
    }
    @Published var errorMessage: String?

    let root: URL
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "webp", "bmp"]

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        root = base.appendingPathComponent("WallpaperVault/Bundles", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    var selectedBundle: WallpaperBundle? {
        bundles.first { $0.name == selectedName }
    }

    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        bundles = urls
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map { WallpaperBundle(name: $0.lastPathComponent, url: $0) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        if selectedName == nil || !bundles.contains(where: { $0.name == selectedName }) {
            selectedName = bundles.first?.name
        }
        loadImages()
    }

    func loadImages() {
        guard let bundle = selectedBundle else { images = []; return }
        images = Self.imageFiles(in: bundle.url)
    }

    static func imageFiles(in folder: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return urls
            .filter { imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    func count(in bundle: WallpaperBundle) -> Int {
        Self.imageFiles(in: bundle.url).count
    }

    // MARK: Bundles

    private func clean(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "/:\\")
        return name.components(separatedBy: bad).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func createBundle(named raw: String) {
        let name = clean(raw)
        guard !name.isEmpty else { return }
        let url = root.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: url.path) {
            errorMessage = "A bundle called \"\(name)\" already exists."
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            reload()
            selectedName = name
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rename(_ bundle: WallpaperBundle, to raw: String) {
        let name = clean(raw)
        guard !name.isEmpty, name != bundle.name else { return }
        let dest = root.appendingPathComponent(name, isDirectory: true)
        if FileManager.default.fileExists(atPath: dest.path) {
            errorMessage = "A bundle called \"\(name)\" already exists."
            return
        }
        do {
            try FileManager.default.moveItem(at: bundle.url, to: dest)
            selectedName = name
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ bundle: WallpaperBundle) {
        do {
            try FileManager.default.trashItem(at: bundle.url, resultingItemURL: nil)
            if selectedName == bundle.name { selectedName = nil }
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Images

    func importFiles(_ urls: [URL]) {
        guard let bundle = selectedBundle else {
            errorMessage = "Create or select a bundle first."
            return
        }
        var files: [URL] = []
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            if isDir.boolValue {
                files += Self.imageFiles(in: url)   // dropped a folder: take the images inside
            } else if Self.imageExtensions.contains(url.pathExtension.lowercased()) {
                files.append(url)
            }
        }
        for file in files {
            let dest = uniqueDestination(for: file.lastPathComponent, in: bundle.url)
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            do { try FileManager.default.copyItem(at: file, to: dest) }
            catch { errorMessage = error.localizedDescription }
        }
        loadImages()
        objectWillChange.send()
    }

    private func uniqueDestination(for filename: String, in folder: URL) -> URL {
        var dest = folder.appendingPathComponent(filename)
        let base = dest.deletingPathExtension().lastPathComponent
        let ext = dest.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext)
            n += 1
        }
        return dest
    }

    func deleteImage(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        loadImages()
        objectWillChange.send()
    }

    func setWallpaper(_ url: URL) {
        for screen in NSScreen.screens {
            do { try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: [:]) }
            catch { errorMessage = "Couldn't set wallpaper: \(error.localizedDescription)" }
        }
    }

    func setRandomWallpaper() {
        if let url = images.randomElement() { setWallpaper(url) }
    }
}

// MARK: - UI

@MainActor
final class UIState: ObservableObject {
    @Published var showingNew = false
    @Published var newName = ""
    @Published var renameTarget: WallpaperBundle?
    @Published var renameText = ""
    @Published var showingImporter = false
    @Published var dropTargeted = false
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @StateObject private var ui = UIState()

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            detail
        }
        .alert("New Bundle", isPresented: $ui.showingNew) {
            TextField("Name (e.g. Nature)", text: $ui.newName)
            Button("Create") { store.createBundle(named: ui.newName); ui.newName = "" }
            Button("Cancel", role: .cancel) { ui.newName = "" }
        }
        .alert("Rename Bundle", isPresented: Binding(
            get: { ui.renameTarget != nil },
            set: { if !$0 { ui.renameTarget = nil } })) {
            TextField("Name", text: $ui.renameText)
            Button("Rename") {
                if let t = ui.renameTarget { store.rename(t, to: ui.renameText) }
                ui.renameTarget = nil
            }
            Button("Cancel", role: .cancel) { ui.renameTarget = nil }
        }
        .alert("Heads up", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.errorMessage ?? "")
        }
        .fileImporter(isPresented: $ui.showingImporter,
                      allowedContentTypes: [.image],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.importFiles(urls) }
        }
    }

    // Sidebar: list of bundles
    private var sidebar: some View {
        List(selection: $store.selectedName) {
            Section("Bundles") {
                ForEach(store.bundles) { bundle in
                    HStack {
                        Label(bundle.name, systemImage: "folder")
                        Spacer()
                        Text("\(store.count(in: bundle))")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    }
                    .tag(bundle.name)
                    .contextMenu {
                        Button("Rename…") { ui.renameText = bundle.name; ui.renameTarget = bundle }
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([bundle.url]) }
                        Divider()
                        Button("Delete Bundle", role: .destructive) { store.delete(bundle) }
                    }
                }
            }
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        .toolbar {
            ToolbarItem {
                Button { ui.showingNew = true } label: { Label("New Bundle", systemImage: "folder.badge.plus") }
                    .help("Create a new bundle")
            }
        }
    }

    // Detail: grid of wallpapers in selected bundle
    @ViewBuilder
    private var detail: some View {
        if let bundle = store.selectedBundle {
            ScrollView {
                if store.images.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 48))
                        Text("This bundle is empty").font(.title3)
                        Text("Drag images here, or click Add Images.").foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 400)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16)], spacing: 16) {
                        ForEach(store.images, id: \.self) { url in
                            WallpaperCell(url: url)
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle(bundle.name)
            .navigationSubtitle("\(store.images.count) wallpapers")
            .overlay {
                if ui.dropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $ui.dropTargeted) { providers in
                for p in providers {
                    _ = p.loadObject(ofClass: URL.self) { url, _ in
                        if let url { Task { @MainActor in store.importFiles([url]) } }
                    }
                }
                return true
            }
            .toolbar {
                ToolbarItemGroup {
                    Button { ui.showingImporter = true } label: { Label("Add Images", systemImage: "plus") }
                        .help("Add images to this bundle")
                    Button { store.setRandomWallpaper() } label: { Label("Random", systemImage: "shuffle") }
                        .help("Set a random wallpaper from this bundle")
                        .disabled(store.images.isEmpty)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([bundle.url]) } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                }
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "folder.badge.plus").font(.system(size: 48))
                Text("No bundle selected").font(.title3)
                Button("Create your first bundle") { ui.showingNew = true }
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}

struct WallpaperCell: View {
    @EnvironmentObject var store: Store
    let url: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Thumb(url: url)
                .aspectRatio(16.0 / 10.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            Text(url.deletingPathExtension().lastPathComponent)
                .font(.caption)
                .lineLimit(1)
                .foregroundStyle(.secondary)
        }
        .onTapGesture(count: 2) { store.setWallpaper(url) }
        .contextMenu {
            Button("Set as Wallpaper") { store.setWallpaper(url) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            Divider()
            Button("Move to Trash", role: .destructive) { store.deleteImage(url) }
        }
    }
}

// Loads a small downsampled thumbnail so big wallpapers don't eat memory
@MainActor
final class ThumbLoader: ObservableObject {
    @Published var image: CGImage?
    func load(_ url: URL) async { image = await Thumb.load(url) }
}

struct Thumb: View {
    let url: URL
    @StateObject private var loader = ThumbLoader()

    var body: some View {
        ZStack {
            Color.gray.opacity(0.15)
            if let image = loader.image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else {
                ProgressView()
            }
        }
        .clipped()
        .task(id: url) { await loader.load(url) }
    }

    static func load(_ url: URL) async -> CGImage? {
        await Task.detached(priority: .utility) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let opts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 700,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        }.value
    }
}
