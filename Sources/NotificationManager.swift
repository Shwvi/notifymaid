import Foundation
import UserNotifications
import AppKit

class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func send(title: String, body: String, sound: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body

        // Map sound names to system sounds
        if sound != "none" {
            if sound == "default" {
                content.sound = .default
            } else {
                // macOS system sounds: Hero, Glass, Ping, Pop, Purr, Morse,
                // Sosumi, Submarine, Blow, Bottle, Frog, Funk, Tink, Basso
                let soundName = sound.prefix(1).uppercased() + sound.dropFirst().lowercased()
                content.sound = UNNotificationSound(named: UNNotificationSoundName(rawValue: soundName))
            }
        }

        // Also play the sound immediately via NSSound for reliability
        if sound != "none" {
            DispatchQueue.main.async {
                let soundName = sound == "default" ? "Blow" : sound.prefix(1).uppercased() + sound.dropFirst().lowercased()
                NSSound(named: NSSound.Name(soundName))?.play()
            }
        }

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil // deliver immediately
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                NSLog("NotifyMaid: failed to send notification: \(error)")
            } else {
                NSLog("NotifyMaid: sent notification - \(title)")
            }
        }
    }

    // Show notification even when app is in foreground
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
