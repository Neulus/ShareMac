import AppKit

struct HistoryItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case image, video }
    var id = UUID()
    var date: Date
    var path: String
    var kind: Kind
    var width: Int
    var height: Int

    var url: URL { URL(fileURLWithPath: path) }
    var exists: Bool { FileManager.default.fileExists(atPath: path) }
}

/// Persistent list of saved captures and recordings.
@MainActor
final class History: ObservableObject {
    static let shared = History()
    @Published private(set) var items: [HistoryItem] = []

    private let storeURL: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("ShareMac", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("history.json")
    }()

    private init() {
        if let data = try? Data(contentsOf: storeURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            items = (try? decoder.decode([HistoryItem].self, from: data)) ?? []
        }
        items.removeAll { !$0.exists }
    }

    func add(url: URL, kind: HistoryItem.Kind, pixelSize: CGSize) {
        items.removeAll { $0.path == url.path }
        items.insert(HistoryItem(date: Date(), path: url.path, kind: kind,
                                 width: Int(pixelSize.width), height: Int(pixelSize.height)), at: 0)
        if items.count > 500 { items.removeLast(items.count - 500) }
        persist()
    }

    func remove(_ item: HistoryItem, trashFile: Bool) {
        items.removeAll { $0.id == item.id }
        if trashFile { try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil) }
        persist()
    }

    func clear() {
        items.removeAll()
        persist()
    }

    private func persist() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(items) { try? data.write(to: storeURL, options: .atomic) }
    }
}
