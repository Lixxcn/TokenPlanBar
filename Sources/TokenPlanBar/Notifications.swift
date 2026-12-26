import Foundation
import UserNotifications
import AppKit
import os

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()
    private let logger = Logger(subsystem: "com.lixx.TokenPlanBar", category: "notifications")

    /// Read on the main thread. True only after the user has granted notifications.
    private(set) var isAuthorized = false
    /// Called on the main thread when the authorization result is known/changes.
    var authorizationChanged: ((Bool) -> Void)?

    /// Checks the current permission without prompting. The UI offers an
    /// explicit "开启通知" button when permission is still missing; asking at
    /// app launch while the app is in the background was unreliable.
    func setup() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.handle(settings.authorizationStatus)
            }
        }
    }

    /// Invoked from the in-app "开启通知" button. Prompts when the system still
    /// allows it (activating the app so the prompt is attached to it), and
    /// otherwise opens the Notifications pane of System Settings.
    func requestOrOpenSettings() {
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                switch settings.authorizationStatus {
                case .notDetermined:
                    NSApp.activate(ignoringOtherApps: true)
                    self?.requestAuthorization()
                case .denied:
                    self?.openNotificationSettings()
                case .authorized, .provisional:
                    self?.isAuthorized = true
                    self?.authorizationChanged?(true)
                @unknown default:
                    self?.requestAuthorization()
                }
            }
        }
    }

    private func handle(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional:
            isAuthorized = true
            authorizationChanged?(true)
        case .denied, .notDetermined:
            isAuthorized = false
            authorizationChanged?(false)
        @unknown default:
            isAuthorized = false
            authorizationChanged?(false)
        }
    }

    private func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, error in
            if let error {
                self?.logger.error("authorization request error: \(error.localizedDescription, privacy: .public)")
            }
            DispatchQueue.main.async {
                self?.logger.info("authorization granted=\(granted, privacy: .public)")
                self?.isAuthorized = granted
                self?.authorizationChanged?(granted)
            }
        }
    }

    private func openNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func notify(level: Int, snapshot: TokenPlanSnapshot) {
        let content = UNMutableNotificationContent()
        let percent = Int(snapshot.usedPercent.rounded())
        let remaining = snapshot.remainingCredits.map { "，剩余 \(CreditFormat.string($0)) Credits" } ?? ""
        if level >= 95 {
            content.title = "Token Plan 额度即将用尽"
            content.body = "已使用 \(percent)%\(remaining)。"
        } else {
            content.title = "Token Plan 用量提醒"
            content.body = "已使用 \(percent)%\(remaining)，注意控制用量。"
        }
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "tokenplan-threshold-\(level)-\(Int(Date().timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { [weak self] error in
            if let error {
                self?.logger.error("delivery error: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}
