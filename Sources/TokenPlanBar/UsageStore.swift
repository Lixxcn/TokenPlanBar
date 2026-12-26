import Foundation
import AppKit
import Combine
import os

@MainActor
final class UsageStore: ObservableObject {
    static let shared = UsageStore()
    private let logger = Logger(subsystem: "com.lixx.TokenPlanBar", category: "usage")

    @Published private(set) var snapshot: TokenPlanSnapshot?
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRefreshing = false
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var notificationsDenied = false
    @Published private(set) var launchAgentError: String?

    private var loopTask: Task<Void, Never>?
    private var lastAttempt: Date?
    private let refreshInterval: TimeInterval = 600
    private let notificationLevelKey = "lastNotifiedLevel"

    private init() {
        launchAtLogin = LaunchAgent.isEnabled
    }

    var menuBarTitle: String {
        if let snapshot { return "TP \(Int(snapshot.usedPercent.rounded()))%" }
        if errorMessage != nil { return "TP !" }
        return "TP …"
    }

    var lastUpdatedText: String? {
        guard let date = snapshot?.fetchedAt else { return nil }
        return "更新于 " + Self.timeFormatter.string(from: date)
    }

    func start() {
        guard loopTask == nil else { return }

        NotificationManager.shared.authorizationChanged = { [weak self] granted in
            Task { @MainActor [weak self] in
                self?.notificationsDenied = !granted
                if granted { self?.evaluateNotificationsIfNeeded() }
            }
        }
        NotificationManager.shared.setup()

        refresh()

        loopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(600) * 1_000_000_000)
                if Task.isCancelled { break }
                guard let self else { break }
                self.refresh()
            }
        }
    }

    func refreshIfStale() {
        if let lastAttempt, Date().timeIntervalSince(lastAttempt) < 60 { return }
        refresh()
    }

    /// Used only by the offscreen preview helper (scripts/preview_main.swift).
    func setSnapshotForPreview(_ snapshot: TokenPlanSnapshot) {
        self.snapshot = snapshot
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        lastAttempt = Date()

        Task { [weak self] in
            let result = await Self.load()
            guard let self else { return }
            self.isRefreshing = false
            switch result {
            case .success(let newSnapshot):
                self.snapshot = newSnapshot
                self.errorMessage = nil
                let title = self.menuBarTitle
                self.logger.info("refresh ok usedPercent=\(newSnapshot.usedPercent, privacy: .public) menuBarTitle=\(title, privacy: .public)")
                self.evaluateNotificationsIfNeeded()
            case .failure(let error):
                let message = error.errorDescription ?? "刷新失败"
                self.errorMessage = message
                self.logger.error("refresh failed: \(message, privacy: .public)")
            }
        }
    }

    func requestNotificationAccess() {
        NotificationManager.shared.requestOrOpenSettings()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard enabled != launchAtLogin else { return }
        do {
            try LaunchAgent.setEnabled(enabled)
            launchAtLogin = LaunchAgent.isEnabled
            launchAgentError = nil
        } catch {
            launchAtLogin = LaunchAgent.isEnabled
            launchAgentError = "设置登录时启动失败：\(error.localizedDescription)"
        }
    }

    private func evaluateNotificationsIfNeeded() {
        guard let snapshot else { return }
        let level: Int
        if snapshot.usedPercent >= 95 {
            level = 95
        } else if snapshot.usedPercent >= 80 {
            level = 80
        } else {
            level = 0
        }

        let defaults = UserDefaults.standard
        let last = defaults.integer(forKey: notificationLevelKey)

        // Quota went back down (new cycle / top-up): re-arm the alerts.
        if level < last {
            defaults.set(level, forKey: notificationLevelKey)
            return
        }
        guard level > last, level >= 80 else { return }

        // Keep the level unset until notifications are actually allowed, so the
        // alert is not silently lost while the permission prompt is pending.
        guard NotificationManager.shared.isAuthorized else { return }
        NotificationManager.shared.notify(level: level, snapshot: snapshot)
        defaults.set(level, forKey: notificationLevelKey)
    }

    nonisolated static func load() async -> Result<TokenPlanSnapshot, FetchError> {
        let status: CLIResult
        do {
            // The individual Token Plan is reported under "individual" by this
            // command; "usage summary" still says token_plan.subscribed = false
            // for it, so subscription status is the authoritative source here.
            status = try await QianwenCLI.run(
                ["subscription", "tokenplan", "status", "--format", "json"],
                timeout: 60
            )
        } catch let error as FetchError {
            return .failure(error)
        } catch {
            return .failure(.unknown(error.localizedDescription))
        }

        if status.exitCode != 0 {
            // A partial payload can still be usable even when the command exits
            // non-zero (some sub-calls failed); otherwise surface the error.
            if let partial = try? SnapshotBuilder.build(statusData: status.stdout, fetchedAt: Date()) {
                return .success(partial)
            }
            return .failure(.from(result: status))
        }

        do {
            let snapshot = try SnapshotBuilder.build(statusData: status.stdout, fetchedAt: Date())
            return .success(snapshot)
        } catch let error as FetchError {
            return .failure(error)
        } catch {
            return .failure(.parse(error.localizedDescription))
        }
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()
}
