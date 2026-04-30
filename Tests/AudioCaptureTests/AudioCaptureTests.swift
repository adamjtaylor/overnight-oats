import Testing
@testable import AudioCapture
import OvernightOatsCore

@Test func captureModeRequiresPermissionFlag() {
    #expect(CaptureMode.micOnly.requiresScreenRecordingPermission == false)
    #expect(CaptureMode.micAndSystem.requiresScreenRecordingPermission == true)
}
