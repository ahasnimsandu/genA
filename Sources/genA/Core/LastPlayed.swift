import Foundation

/// A tiny marker written whenever a title starts. It gives genA a resumable
/// "last played" record and makes launch-with-file checks observable.
enum LastPlayed {
    private static var markerURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("genA", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("last-played.json")
    }

    static func record(_ item: MediaItem) {
        let payload: [String: Any] = [
            "path": item.path,
            "title": item.title,
            "kind": item.kind.rawValue,
            "at": ISO8601DateFormatter().string(from: Date())
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) else {
            return
        }
        try? data.write(to: markerURL, options: [.atomic])
    }

    static func read() -> [String: Any]? {
        guard let data = try? Data(contentsOf: markerURL),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }
}
