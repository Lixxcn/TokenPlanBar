import SwiftUI
import AppKit

struct UsagePopoverView: View {
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            content
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 310)
        .onAppear { store.refreshIfStale() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: "bolt.circle.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("Token Plan")
                    .font(.headline)
                Text(store.snapshot?.subtitle ?? "用量监控")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if let status = store.snapshot?.statusDisplay {
                Text(status)
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let snapshot = store.snapshot {
            snapshotView(snapshot)
            if let error = store.errorMessage {
                warning(error)
            }
        } else if let error = store.errorMessage {
            problemView(error)
        } else {
            loadingView
        }
    }

    private func snapshotView(_ snapshot: TokenPlanSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(snapshot.usedPercentText)
                    .font(.system(size: 42, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("%")
                    .font(.title2.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("已使用额度")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.18))
                    Capsule()
                        .fill(usageColor(snapshot))
                        .frame(width: proxy.size.width * snapshot.clampedPercent / 100)
                }
            }
            .frame(height: 8)

            VStack(alignment: .leading, spacing: 6) {
                if let total = snapshot.totalCredits,
                   let remaining = snapshot.remainingCredits,
                   let used = snapshot.usedCredits {
                    row("已用 / 总额", "\(CreditFormat.string(used)) / \(CreditFormat.string(total)) Credits")
                    row("剩余", "\(CreditFormat.string(remaining)) Credits")
                } else if let remaining = snapshot.remainingCredits {
                    row("剩余", "\(CreditFormat.string(remaining)) Credits")
                } else if let remainingPercent = snapshot.remainingPercentText {
                    row("剩余额度", "\(remainingPercent)%")
                }
                if let addon = snapshot.addonRemaining, addon > 0 {
                    row("加购额度剩余", "\(CreditFormat.string(addon)) Credits")
                }
                if let label = snapshot.primaryDateLabel, let date = snapshot.primaryDate {
                    row(label, date)
                }
                if let label = snapshot.secondaryDateLabel, let date = snapshot.secondaryDate {
                    row(label, date)
                }
                if snapshot.autoRenew == false {
                    row("自动续费", "未开启")
                }
            }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.callout)
                .monospacedDigit()
        }
    }

    private func usageColor(_ snapshot: TokenPlanSnapshot) -> Color {
        if snapshot.usedPercent >= 95 { return .red }
        if snapshot.usedPercent >= 80 { return .orange }
        return .green
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
    }

    private func problemView(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("暂时拿不到用量")
                    .font(.callout.weight(.semibold))
            }
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
    }

    private var loadingView: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("正在获取用量…")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    store.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("立即刷新")
                .disabled(store.isRefreshing)

                if let updated = store.lastUpdatedText {
                    Text(updated)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("退出") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            HStack(alignment: .center, spacing: 8) {
                Toggle("登录时启动", isOn: Binding(
                    get: { store.launchAtLogin },
                    set: { store.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.checkbox)
                .controlSize(.small)
                .font(.caption)
                Spacer()
                if store.notificationsDenied {
                    Button("开启通知") {
                        store.requestNotificationAccess()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                    .help("达到 80% / 95% 时提醒。点击授权；若系统已拒绝过，会打开通知设置。")
                } else {
                    Text("80% / 95% 提醒")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = store.launchAgentError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
