import Foundation

/// Finds visualizers on disk: the bundled ones and the user's folders in Application Support.
nonisolated enum VisualizerCatalog {
    /// The built-in shaders, in the order the cycle starts with.
    static let builtInOrder = ["phosphor-bars", "scope", "twin-vu", "lava-lull"]

    static var bundledShadertoy: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Visualizers/Shadertoy", isDirectory: true)
    }

    static var bundledMilkDrop: URL? {
        Bundle.main.resourceURL?.appendingPathComponent("Visualizers/MilkDrop", isDirectory: true)
    }

    /// Everything installed: bundled shaders, user shaders, then (if wanted) MilkDrop presets.
    static func scan(includeMilkDrop: Bool) -> [VisualizerItem] {
        var items: [VisualizerItem] = []
        if let folder = bundledShadertoy { items += shadertoy(in: folder, origin: .bundled) }
        items += shadertoy(in: AppPaths.userShadertoy, origin: .user)
        if includeMilkDrop {
            let roots = [bundledMilkDrop, AppPaths.userMilkDrop].compactMap(\.self)
            if let folder = bundledMilkDrop { items += milkDrop(in: folder, origin: .bundled, textureRoots: roots) }
            items += milkDrop(in: AppPaths.userMilkDrop, origin: .user, textureRoots: roots)
        }
        return items
    }

    // MARK: Shadertoy

    /// Every `name.glsl` that isn't a pass file (`.bufferA.glsl`, `.common.glsl`, ...).
    static func shadertoy(in folder: URL, origin: VisualizerItem.Origin) -> [VisualizerItem] {
        let files = contents(of: folder).filter { $0.pathExtension == "glsl" && !isPassFile($0) }
        let items = files.map { image -> VisualizerItem in
            let stem = image.deletingPathExtension().lastPathComponent
            let sidecarURL = folder.appendingPathComponent(stem + ".json")
            let hasSidecar = FileManager.default.fileExists(atPath: sidecarURL.path)
            let sidecar = hasSidecar ? (try? ShadertoySidecar.decode(Data(contentsOf: sidecarURL))) : nil
            let bufferA = bufferAFile(stem: stem, folder: folder, sidecar: sidecar)
            let files = ShadertoyFiles(image: image, sidecar: hasSidecar ? sidecarURL : nil, bufferA: bufferA)
            return VisualizerItem(id: "shadertoy/\(origin.rawValue)/\(stem)",
                                  title: sidecar?.title ?? title(fromStem: stem),
                                  author: sidecar?.author,
                                  kind: .shadertoy(files),
                                  origin: origin,
                                  modified: latestModification(files.all))
        }
        return items.sorted { a, b in
            let ia = builtInOrder.firstIndex(of: stem(of: a)) ?? .max
            let ib = builtInOrder.firstIndex(of: stem(of: b)) ?? .max
            if origin == .bundled, ia != ib { return ia < ib }
            return a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }

    /// Buffer A comes from the sidecar's `bufferA.file`, or else `name.bufferA.glsl` if it exists.
    private static func bufferAFile(stem: String, folder: URL, sidecar: ShadertoySidecar?) -> URL? {
        if let file = sidecar?.bufferA?.file { return folder.appendingPathComponent(file) }
        let conventional = folder.appendingPathComponent(stem + ".bufferA.glsl")
        return FileManager.default.fileExists(atPath: conventional.path) ? conventional : nil
    }

    static func isPassFile(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent
        return name.contains(".")
    }

    /// "phosphor-bars" → "Phosphor Bars".
    static func title(fromStem stem: String) -> String {
        stem.split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }

    private static func stem(of item: VisualizerItem) -> String {
        guard case .shadertoy(let files) = item.kind else { return "" }
        return files.image.deletingPathExtension().lastPathComponent
    }

    // MARK: MilkDrop

    /// Every `.milk` file under `folder`, any depth. "Author - Title.milk" splits into both.
    static func milkDrop(in folder: URL, origin: VisualizerItem.Origin, textureRoots: [URL]) -> [VisualizerItem] {
        guard let enumerator = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]) else { return [] }
        var items: [VisualizerItem] = []
        // The enumerator hands back resolved paths (/private/var for /var), so compare resolved ones.
        let base = folder.resolvingSymlinksInPath().pathComponents
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "milk" {
            let name = url.deletingPathExtension().lastPathComponent
            let (author, title) = splitAuthor(name)
            let components = url.resolvingSymlinksInPath().pathComponents
            let relative = components.starts(with: base)
                ? components.dropFirst(base.count).joined(separator: "/")
                : url.lastPathComponent
            items.append(VisualizerItem(
                id: "milkdrop/\(origin.rawValue)/\(relative)",
                title: title,
                author: author,
                kind: .milkDrop(preset: url, textureFolders: [url.deletingLastPathComponent()] + textureRoots),
                origin: origin,
                modified: latestModification([url])))
        }
        return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func splitAuthor(_ name: String) -> (author: String?, title: String) {
        guard let range = name.range(of: " - ") else { return (nil, name) }
        let author = String(name[..<range.lowerBound])
        let title = String(name[range.upperBound...])
        return title.isEmpty ? (nil, name) : (author, title)
    }

    // MARK: Files

    private static func contents(of folder: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles])) ?? []
    }

    static func latestModification(_ urls: [URL]) -> Date {
        urls.compactMap {
            try? FileManager.default.attributesOfItem(atPath: $0.path)[.modificationDate] as? Date
        }.max() ?? .distantPast
    }
}
