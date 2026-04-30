import Foundation
@preconcurrency import AVFoundation
@preconcurrency import ScreenCaptureKit

public enum PermissionStatus: Sendable, Equatable {
    case notDetermined
    case denied
    case authorized
}

public enum PermissionsHelper {
    public static func microphoneStatus() -> PermissionStatus {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .authorized
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    @discardableResult
    public static func requestMicrophone() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Probe Screen Recording permission. The first call from an unauthorized
    /// app triggers macOS' standard prompt (the same one Loom / Zoom / etc.
    /// trigger). Returns `.authorized` only when `SCShareableContent.current`
    /// succeeds.
    public static func screenRecordingStatus() async -> PermissionStatus {
        do {
            _ = try await SCShareableContent.current
            return .authorized
        } catch {
            return .denied
        }
    }

    @discardableResult
    public static func requestScreenRecording() async -> Bool {
        do {
            _ = try await SCShareableContent.current
            return true
        } catch {
            return false
        }
    }
}
