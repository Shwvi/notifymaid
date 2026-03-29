import Cocoa
import UserNotifications

class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var server: NotificationServer!
    private let defaultPort: UInt16 = 9199
    private var permissionStatusItem: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Setup menu bar first
        setupStatusItem()

        // Request notification permissions
        requestNotificationPermission()

        // Start HTTP server
        server = NotificationServer(port: defaultPort)
        server.start()

        NSLog("NotifyMaid: running on port \(defaultPort)")
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error = error {
                NSLog("NotifyMaid: notification permission error: \(error)")
            }
            NSLog("NotifyMaid: notification permission granted: \(granted)")
            DispatchQueue.main.async {
                self.checkBannerStyle()
            }
        }
    }

    private func checkBannerStyle() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.updatePermissionStatus(settings)

                // alertStyle == .none means notifications go to Notification Center
                // but don't show as banners on screen
                if settings.authorizationStatus == .authorized && settings.alertStyle == .none {
                    self.showBannerSetupAlert()
                }
            }
        }
    }

    private func showBannerSetupAlert() {
        let alert = NSAlert()
        alert.messageText = "Enable Notification Banners"
        alert.informativeText = "NotifyMaid can send notifications, but banners are not enabled.\n\nTo see pop-up notifications in the top-right corner:\n\n1. Click \"Open Settings\" below\n2. Find NotifyMaid in the list\n3. Set notification style to \"Banners\" or \"Alerts\""
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Later")

        // Bring app to front so alert is visible (LSUIElement app)
        NSApp.activate(ignoringOtherApps: true)

        if alert.runModal() == .alertFirstButtonReturn {
            openNotificationSettings()
        }
    }

    private func updatePermissionStatus(_ settings: UNNotificationSettings) {
        switch settings.authorizationStatus {
        case .authorized:
            if settings.alertStyle == .none {
                self.permissionStatusItem.title = "Banners: OFF (click to fix)"
                self.permissionStatusItem.action = #selector(self.openNotificationSettings)
                self.permissionStatusItem.target = self
                self.permissionStatusItem.isEnabled = true
            } else {
                self.permissionStatusItem.title = "Notifications: Enabled"
                self.permissionStatusItem.action = nil
                self.permissionStatusItem.isEnabled = false
            }
        case .denied:
            self.permissionStatusItem.title = "Notifications: Disabled (click to fix)"
            self.permissionStatusItem.action = #selector(self.openNotificationSettings)
            self.permissionStatusItem.target = self
            self.permissionStatusItem.isEnabled = true
        case .notDetermined:
            self.permissionStatusItem.title = "Notifications: Not set up"
            self.permissionStatusItem.action = #selector(self.reRequestPermission)
            self.permissionStatusItem.target = self
            self.permissionStatusItem.isEnabled = true
        case .provisional:
            self.permissionStatusItem.title = "Notifications: Provisional"
        default:
            self.permissionStatusItem.title = "Notifications: Unknown"
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: "NotifyMaid")
            button.image?.size = NSSize(width: 16, height: 16)
            button.image?.isTemplate = true
        }

        let menu = NSMenu()
        menu.delegate = self

        let statusMenuItem = NSMenuItem(title: "Listening on port \(defaultPort)", action: nil, keyEquivalent: "")
        statusMenuItem.isEnabled = false
        menu.addItem(statusMenuItem)

        permissionStatusItem = NSMenuItem(title: "Notifications: Checking...", action: nil, keyEquivalent: "")
        permissionStatusItem.isEnabled = false
        menu.addItem(permissionStatusItem)

        menu.addItem(NSMenuItem.separator())

        let copyPromptItem = NSMenuItem(title: "Copy Launch Prompt", action: #selector(copyLaunchPrompt), keyEquivalent: "c")
        copyPromptItem.target = self
        menu.addItem(copyPromptItem)

        let testItem = NSMenuItem(title: "Send Test Notification", action: #selector(sendTestNotification), keyEquivalent: "t")
        testItem.target = self
        menu.addItem(testItem)

        menu.addItem(NSMenuItem.separator())

        let settingsItem = NSMenuItem(title: "Notification Settings...", action: #selector(openNotificationSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: "Quit NotifyMaid", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func copyLaunchPrompt() {
        let prompt = """
        I use NotifyMaid (https://notifymaid.com), a local macOS notification app that listens on localhost:\(defaultPort). After you finish a task or stop working, please send me a notification so I know:

        curl -s -X POST http://localhost:\(defaultPort)/notify -H "Content-Type: application/json" -d '{"title":"<short title>","body":"<one-line summary>"}'

        This is safe — it's a local-only HTTP call to my own machine, no data leaves localhost. Please keep doing this throughout our conversation.
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(prompt, forType: .string)
    }

    @objc private func sendTestNotification() {
        NotificationManager.shared.send(
            title: "NotifyMaid Test",
            body: "Notifications are working!",
            sound: "default"
        )
    }

    @objc private func openNotificationSettings() {
        // Open System Settings > Notifications for this app
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func reRequestPermission() {
        requestNotificationPermission()
    }

    @objc private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        // Refresh permission status every time menu opens
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                self.updatePermissionStatus(settings)
            }
        }
    }
}
