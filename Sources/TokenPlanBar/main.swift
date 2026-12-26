import Foundation
import SwiftUI
import UserNotifications

if CommandLine.arguments.contains("--notification-status") {
    UNUserNotificationCenter.current().getNotificationSettings { settings in
        let status: String
        switch settings.authorizationStatus {
        case .notDetermined: status = "notDetermined"
        case .denied: status = "denied"
        case .authorized: status = "authorized"
        case .provisional: status = "provisional"
        @unknown default: status = "unknown(\(settings.authorizationStatus.rawValue))"
        }
        print("notification authorization: \(status)")
        exit(0)
    }
    dispatchMain()
} else if CommandLine.arguments.contains("--dump-snapshot") {
    // Headless helper for checking the CLI -> snapshot pipeline without any UI.
    Task {
        let result = await UsageStore.load()
        switch result {
        case .success(let snapshot):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(snapshot), let text = String(data: data, encoding: .utf8) {
                print(text)
            }
            exit(0)
        case .failure(let error):
            let message = error.errorDescription ?? "Unknown error"
            FileHandle.standardError.write(Data((message + "\n").utf8))
            exit(1)
        }
    }
    dispatchMain()
} else {
    TokenPlanApp.main()
}
