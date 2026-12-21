import Foundation

/// The orthophoto's tiles, kept on the phone (owner, 2026-12-19: «Can we also
/// keep more of the ortophoto map graphics in the cache? Still doesn't feel
/// smooth on zoom in and out»). MapKit keeps only what it is drawing; every
/// zoom out and back was a fresh round of downloads. Now a tile once fetched
/// is answered from memory (a large in-process cache) or from disk (Caches,
/// kept for weeks — МЗХ flies each area once a year), and only a new one
/// goes to the server.
///
/// The memory copy is let go when the map page closes (`releaseMemory`), so
/// it is used only while the map is open.
///
/// Keyed by z/x/y only: the photo is МЗХ's public imagery, the same whatever
/// the farm, so nothing of a person's is kept here.
actor OrthoTileCache {
    static let shared = OrthoTileCache()

    /// In memory: about a city's worth of 256 px JPEGs at field zooms.
    static let memoryBytes = 160 * 1024 * 1024
    /// On disk, trimmed oldest-first past this.
    static let diskBytes = 400 * 1024 * 1024
    /// A tile older than this is fetched again.
    static let maxAge: TimeInterval = 60 * 24 * 3600

    /// The folder's name carries a version, raised when the server's tiles
    /// change under the same z/x/y. v2: until #845 a tile straddling two
    /// years' flights was kept half white, and would have stayed so for
    /// `maxAge`.
    static let folderName = "ortho-tiles-v2"
    /// Folders of earlier versions, deleted on the first write.
    static let oldFolderNames = ["ortho-tiles-v1"]

    private let memory = NSCache<NSString, NSData>()
    private let directory: URL
    private let now: @Sendable () -> Date
    private var writesSinceTrim = 0
    private var removedOldFolders = false

    init(directory: URL? = nil, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent(Self.folderName, isDirectory: true)
        self.now = now
        memory.totalCostLimit = Self.memoryBytes
        memory.countLimit = 6000
    }

    static func key(z: Int, x: Int, y: Int) -> String { "\(z)-\(x)-\(y)" }

    /// The tile, from memory or a fresh enough file; nil to fetch it.
    func tile(_ key: String) -> Data? {
        if let hit = memory.object(forKey: key as NSString) { return hit as Data }
        let file = url(key)
        guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey]),
              let written = values.contentModificationDate,
              now().timeIntervalSince(written) < Self.maxAge,
              let data = try? Data(contentsOf: file) else { return nil }
        memory.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        return data
    }

    /// A tile the server sent: kept in both, the disk trimmed now and then.
    func store(_ data: Data, for key: String) {
        memory.setObject(data as NSData, forKey: key as NSString, cost: data.count)
        removeOldFolders()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: url(key), options: .atomic)
        writesSinceTrim += 1
        if writesSinceTrim >= 200 {
            writesSinceTrim = 0
            trim()
        }
    }

    /// Up to `diskBytes` of tiles nothing reads any more, once per launch.
    private func removeOldFolders() {
        guard !removedOldFolders else { return }
        removedOldFolders = true
        for name in Self.oldFolderNames {
            try? FileManager.default.removeItem(
                at: directory.deletingLastPathComponent().appendingPathComponent(name, isDirectory: true))
        }
    }

    /// Let the memory copy go (owner, 2026-12-19: memory only while the map
    /// page is open); the disk copy stays.
    func releaseMemory() {
        memory.removeAllObjects()
    }

    /// Oldest first, until the folder is under `diskBytes`.
    func trim() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)
        else { return }
        var entries = files.compactMap { file -> (URL, Date, Int)? in
            guard let v = try? file.resourceValues(forKeys: Set(keys)) else { return nil }
            return (file, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }
        var total = entries.reduce(0) { $0 + $1.2 }
        guard total > Self.diskBytes else { return }
        entries.sort { $0.1 < $1.1 }
        for (file, _, size) in entries where total > Self.diskBytes {
            try? FileManager.default.removeItem(at: file)
            total -= size
        }
    }

    private func url(_ key: String) -> URL { directory.appendingPathComponent(key + ".tile") }
}
