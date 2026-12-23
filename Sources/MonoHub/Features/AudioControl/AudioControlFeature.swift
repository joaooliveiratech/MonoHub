import Foundation

@MainActor
enum AudioControlFeature: FeatureModule {
    private static let clientID = "audioControlFeature"

    static func activate() {
        AudioDeviceManager.shared.startMonitoring(client: clientID)
        AudioVolumeManager.shared.startMonitoring(client: clientID)
        AudioProcessVolumeManager.shared.startMonitoring(client: clientID)
        AudioProfileManager.shared.startMonitoring()
        PushToTalkManager.shared.start()
        AudioEqualizerEngine.shared.syncDSPState()
    }

    static func deactivate() {
        PushToTalkManager.shared.stop()
        AudioAutoDuckingManager.shared.stop()
        AudioProfileManager.shared.stopMonitoring()
        MultiOutputManager.shared.stopMultiOutput(restorePreviousOutput: true)
        AudioEqualizerEngine.shared.teardownGlobalTap()
        AudioProcessVolumeManager.shared.teardownAllTaps()
        AudioProcessVolumeManager.shared.stopMonitoring(client: clientID)
        AudioVolumeManager.shared.stopMonitoring(client: clientID)
        AudioDeviceManager.shared.stopMonitoring(client: clientID)
    }
}
