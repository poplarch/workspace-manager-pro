import Foundation

/// Whether opening many files still needs the second confirmation dialog.
public enum BatchOpenConfirm: Equatable {
    case proceed
    case needsConfirmation
    /// The caller already confirmed, so a count above the threshold does not ask again.
    case alreadyConfirmed
}

public enum BatchOpen {
    public static let confirmThreshold = 8

    public static func confirmation(validCount: Int, skipBatchConfirm: Bool) -> BatchOpenConfirm {
        guard validCount > confirmThreshold else { return .proceed }
        return skipBatchConfirm ? .alreadyConfirmed : .needsConfirmation
    }
}
