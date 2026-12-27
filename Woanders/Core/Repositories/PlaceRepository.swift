import Foundation
import Observation

/// Favorites, history and the active simulation, stored as one JSON file on this Mac.
@MainActor @Observable
final class PlaceRepository {
    static let historyLimit = 10

    private struct Content: Codable {
        var favorites: [Place] = []
        var history: [HistoryEntry] = []
        var active: ActiveSimulation?
    }

    private var content: Content
    private let fileURL: URL?

    var favorites: [Place] { content.favorites }
    var history: [HistoryEntry] { content.history }
    var active: ActiveSimulation? {
        get { content.active }
        set { content.active = newValue; save() }
    }

    static var defaultURL: URL {
        .applicationSupportDirectory.appending(path: "Woanders/places.json")
    }

    /// Pass nil to keep everything in memory.
    /// `isNewSession` marks a stored simulation as unconfirmed, nobody watched the iPhone meanwhile.
    init(fileURL: URL?, isNewSession: Bool = false) {
        self.fileURL = fileURL
        content = Content()
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return }
        if let stored = try? JSONDecoder().decode(Content.self, from: data) {
            content = stored
            if isNewSession { content.active?.isUnconfirmed = true }
        } else {
            // Keep an unreadable file instead of overwriting it with the next change.
            let backup = fileURL.deletingPathExtension().appendingPathExtension("\(UUID().uuidString).backup")
            try? FileManager.default.moveItem(at: fileURL, to: backup)
        }
    }

    func isFavorite(_ place: Place) -> Bool {
        content.favorites.contains { $0.isSameSpot(as: place) }
    }

    func toggleFavorite(_ place: Place) {
        if isFavorite(place) {
            content.favorites.removeAll { $0.isSameSpot(as: place) }
        } else {
            content.favorites.append(place)
        }
        save()
    }

    func renameFavorite(_ place: Place, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = content.favorites.firstIndex(where: { $0.id == place.id }) else { return }
        content.favorites[index].name = name
        save()
    }

    func addToHistory(_ place: Place, date: Date = .now) {
        content.history.removeAll { $0.place.isSameSpot(as: place) }
        content.history.insert(HistoryEntry(place: place, date: date), at: 0)
        content.history = Array(content.history.prefix(Self.historyLimit))
        save()
    }

    func removeFromHistory(_ entry: HistoryEntry) {
        content.history.removeAll { $0.id == entry.id }
        save()
    }

    func clearHistory() {
        content.history = []
        save()
    }

    private func save() {
        guard let fileURL else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(content).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Woanders could not save places: %@", error.localizedDescription)
        }
    }
}
