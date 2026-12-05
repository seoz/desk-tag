import Foundation

@MainActor
final class SpaceStore: ObservableObject {
    @Published private(set) var metadataByKey: [String: SpaceMetadata] = [:]

    private let defaults = UserDefaults.standard
    private let storageKey = "DeskTag.spaceMetadata.v1"

    init() {
        load()
    }

    func customName(for space: SpaceInfo) -> String? {
        let trimmed = metadataByKey[space.id]?.trimmedName ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    func displayName(for space: SpaceInfo) -> String {
        customName(for: space) ?? space.defaultLabel
    }

    func color(for space: SpaceInfo) -> SpaceColor {
        metadataByKey[space.id]?.color ?? .none
    }

    func rawName(for spaceKey: String) -> String {
        metadataByKey[spaceKey]?.name ?? ""
    }

    func setName(_ name: String, for spaceKey: String, trim: Bool = false) {
        var entry = metadataByKey[spaceKey] ?? SpaceMetadata()
        entry.name = trim ? name.trimmingCharacters(in: .whitespacesAndNewlines) : name
        if entry.trimmedName.isEmpty && entry.color == .none && entry.name.isEmpty {
            metadataByKey.removeValue(forKey: spaceKey)
        } else {
            metadataByKey[spaceKey] = entry
        }
        save()
    }

    func setColor(_ color: SpaceColor, for spaceKey: String) {
        var entry = metadataByKey[spaceKey] ?? SpaceMetadata()
        entry.color = color
        if entry.isEmpty {
            metadataByKey.removeValue(forKey: spaceKey)
        } else {
            metadataByKey[spaceKey] = entry
        }
        save()
    }

    func clearMetadata(for spaceKey: String) {
        metadataByKey.removeValue(forKey: spaceKey)
        save()
    }

    func pruneUnused(activeKeys: Set<String>) -> Int {
        let staleKeys = Set(metadataByKey.keys).subtracting(activeKeys)
        for key in staleKeys {
            metadataByKey.removeValue(forKey: key)
        }
        if !staleKeys.isEmpty {
            save()
        }
        return staleKeys.count
    }

    func resetAll() {
        metadataByKey.removeAll()
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([String: SpaceMetadata].self, from: data) else {
            return
        }
        metadataByKey = decoded
    }

    private func save() {
        if let data = try? JSONEncoder().encode(metadataByKey) {
            defaults.set(data, forKey: storageKey)
        }
    }
}
