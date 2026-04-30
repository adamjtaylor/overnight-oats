import Foundation

public enum CaptureMode: String, Codable, Sendable, CaseIterable, Hashable {
    case micOnly
    case micAndSystem

    public var requiresScreenRecordingPermission: Bool {
        self == .micAndSystem
    }

    public var humanLabel: String {
        switch self {
        case .micOnly: return "Mic only"
        case .micAndSystem: return "Mic + system audio"
        }
    }
}
