import Combine
import Foundation

@MainActor
final class ProfileManager: ObservableObject {
    @Published private(set) var profiles: [CODMProfile] = []
    @Published var activeProfileID: UUID?

    private let storage: LocalStorage

    init(storage: LocalStorage) {
        self.storage = storage
    }

    var activeProfile: CODMProfile? {
        profiles.first(where: { $0.id == activeProfileID }) ?? profiles.first
    }

    func load() async {
        do {
            let state = try await storage.load()
            profiles = state.profiles
            activeProfileID = state.activeProfileID ?? state.profiles.first?.id
            if profiles.isEmpty {
                let profile = CODMProfile.viktorMultiplayerDefault()
                profiles = [profile]
                activeProfileID = profile.id
                try await persist(into: state)
            }
        } catch {
            let profile = CODMProfile.viktorMultiplayerDefault()
            profiles = [profile]
            activeProfileID = profile.id
        }
    }

    func applyViktorMultiplayerPreset() async {
        var profile = activeProfile ?? CODMProfile.viktorMultiplayerDefault()
        let preset = CODMProfile.viktorMultiplayerDefault(name: profile.name == "Profil principal" ? "Profil MJ par défaut (Viktor)" : profile.name)
        profile.playMode = .multiplayer
        profile.multiplayer = preset.multiplayer
        profile.accelerationMode = preset.accelerationMode
        profile.accelerationValue = preset.accelerationValue
        profile.associateSensitivityWithResolution = preset.associateSensitivityWithResolution
        profile.sensitivityChangeTiming = preset.sensitivityChangeTiming
        profile.gyroscopeEnabled = false
        profile.notes = preset.notes
        if profile.name == "Profil principal" || profile.name.isEmpty {
            profile.name = "Profil MJ par défaut (Viktor)"
        }
        await upsert(profile)
    }

    func upsert(_ profile: CODMProfile) async {
        var next = profile
        next.updatedAt = Date()
        if let index = profiles.firstIndex(where: { $0.id == next.id }) {
            profiles[index] = next
        } else {
            profiles.append(next)
        }
        if activeProfileID == nil {
            activeProfileID = next.id
        }
        await persistCurrent()
    }

    func delete(id: UUID) async {
        profiles.removeAll { $0.id == id }
        if activeProfileID == id {
            activeProfileID = profiles.first?.id
        }
        await persistCurrent()
    }

    func select(id: UUID) async {
        activeProfileID = id
        await persistCurrent()
    }

    func compareActive(with other: CODMProfile) -> ProfileComparison? {
        guard let activeProfile else { return nil }
        return ProfileComparer.compare(activeProfile, other, mode: activeProfile.playMode)
    }

    private func persistCurrent() async {
        do {
            let state = try await storage.load()
            try await persist(into: state)
        } catch {
            try? await persist(into: .empty)
        }
    }

    private func persist(into state: PersistedAppState) async throws {
        var next = state
        next.profiles = profiles
        next.activeProfileID = activeProfileID
        try await storage.save(next)
    }
}
