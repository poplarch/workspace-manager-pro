import WorkspaceManagerCore

struct ChatModelChoice: Identifiable, Hashable {
    var provider: AIProvider
    var modelId: String
    var displayName: String
    var usageCount: Int
    var isPinned: Bool

    var id: String { "\(provider.rawValue)|\(modelId)" }

    func label(showProvider: Bool) -> String {
        showProvider ? "\(provider.displayName) · \(displayName)" : displayName
    }
}

// Main-thread owned ObservableObject; all @Published mutations run on MainActor / DispatchQueue.main.async.
