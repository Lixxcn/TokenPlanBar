import Foundation
import CoreFoundation

struct TokenPlanSnapshot: Codable, Equatable {
    let planName: String
    let editionLabel: String?
    let status: String?
    let usedPercent: Double
    let remainingPercent: Double?
    let primaryDateLabel: String?
    let primaryDate: String?
    let secondaryDateLabel: String?
    let secondaryDate: String?
    let autoRenew: Bool?
    let totalCredits: Double?
    let remainingCredits: Double?
    let addonRemaining: Double?
    let fetchedAt: Date

    var clampedPercent: Double { min(max(usedPercent, 0), 100) }

    var usedPercentText: String { formatPercent(usedPercent) }
    var remainingPercentText: String? { remainingPercent.map(formatPercent) }

    var usedCredits: Double? {
        guard let totalCredits, let remainingCredits else { return nil }
        return max(0, totalCredits - remainingCredits)
    }

    var subtitle: String {
        [planName, editionLabel].compactMap { $0 }.joined(separator: " · ")
    }

    var statusDisplay: String? {
        guard let status = status?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty else { return nil }
        switch status.lowercased() {
        case "valid", "active", "normal": return "生效中"
        case "expired": return "已过期"
        default: return status
        }
    }
}

func formatPercent(_ value: Double) -> String {
    let rounded = (value * 10).rounded() / 10
    if abs(rounded - rounded.rounded()) < 0.05 {
        return String(Int(rounded.rounded()))
    }
    return String(format: "%.1f", rounded)
}

enum FetchError: LocalizedError, Equatable {
    case cliNotFound
    case notLoggedIn
    case notSubscribed
    case timeout
    case cliFailed(String)
    case parse(String)
    case unknown(String)

    var errorDescription: String? {
        switch self {
        case .cliNotFound:
            return "找不到 qianwen 命令行工具。请确认已安装（npm install -g @qianwenai/qianwen-cli），或设置环境变量 QIANWEN_CLI 指向它的完整路径。"
        case .notLoggedIn:
            return "qianwen 登录已过期。请在终端运行 qianwen auth login 完成登录，然后点刷新。"
        case .notSubscribed:
            return "当前 qianwen 账号没有找到生效中的 Token Plan。"
        case .timeout:
            return "查询超时，请检查网络后重试。"
        case .cliFailed(let message):
            return "查询失败：\(message)"
        case .parse(let message):
            return "数据解析失败：\(message)"
        case .unknown(let message):
            return "未知错误：\(message)"
        }
    }
}

enum CreditFormat {
    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        return formatter
    }()

    static func string(_ value: Double) -> String {
        formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
    }
}

/// Turns the JSON from `qianwen subscription tokenplan status` into the
/// snapshot the UI uses.
///
/// The CLI currently reports individual and team plans in separate
/// `individual` / `team` objects. The individual plan carries the usage
/// percentage and reset time in `monthlyCredits` (and `tiers`); the older
/// top-level `seatSummary` / `period` shape is still accepted as a fallback
/// for team plans and older CLI builds.
enum SnapshotBuilder {
    static func build(statusData: Data, fetchedAt: Date) throws -> TokenPlanSnapshot {
        guard let root = try? JSONSerialization.jsonObject(with: statusData) as? [String: Any] else {
            throw FetchError.parse("订阅状态不是合法的 JSON")
        }

        if let individual = root["individual"] as? [String: Any], isSubscribed(individual) {
            return try buildIndividual(individual, fetchedAt: fetchedAt)
        }
        if let team = root["team"] as? [String: Any], isSubscribed(team) {
            return try buildTeam(team, root: root, fetchedAt: fetchedAt)
        }

        // Older CLI builds exposed only the team-shaped top-level fields.
        if let seatSummary = root["seatSummary"] as? [String: Any],
           let total = seatSummary["total"] as? [String: Any],
           (number(total["seats"]) ?? 0) > 0 || (number(total["totalValue"]) ?? 0) > 0 {
            return try buildTeam(root, root: root, fetchedAt: fetchedAt)
        }

        throw FetchError.notSubscribed
    }

    private static func isSubscribed(_ dict: [String: Any]) -> Bool {
        if let status = (dict["status"] as? String)?.lowercased() {
            if ["not_subscribed", "expired", "cancelled", "canceled", "invalid", "none", "inactive", ""].contains(status) {
                return false
            }
            return true
        }
        return dict["name"] != nil || dict["usedPct"] != nil || dict["seatSummary"] != nil
    }

    private static func buildIndividual(_ dict: [String: Any], fetchedAt: Date) throws -> TokenPlanSnapshot {
        let name = text(dict["name"]) ?? text(dict["specCode"]) ?? "个人版"
        let status = text(dict["status"])

        let monthly = dict["monthlyCredits"] as? [String: Any]
        let tiers = dict["tiers"] as? [[String: Any]] ?? []
        let monthlyTier = tiers.first {
            (text($0["windowType"])?.lowercased() == "monthly") && number($0["usedPct"]) != nil
        } ?? tiers.first { number($0["usedPct"]) != nil }

        var usedPercent = number(monthly?["usedPct"]) ?? number(monthlyTier?["usedPct"])
        let explicitRemaining = number(monthly?["remainingPct"]) ?? number(monthlyTier?["remainingPct"])
        if usedPercent == nil, let explicitRemaining {
            usedPercent = 100 - explicitRemaining
        }
        guard let percent = usedPercent else {
            throw FetchError.parse("套餐数据里没有已用百分比")
        }
        let remainingPercent = explicitRemaining ?? (100 - percent)

        let resetRaw = text(monthly?["resetTime"]) ?? text(monthlyTier?["resetAt"])
        let resetDisplay = formatDateTime(resetRaw)

        let period = dict["period"] as? [String: Any]
        let expiryRaw = text(period?["end"])
        let expiryDisplay = formatDateOnly(expiryRaw)

        let autoRenew = (dict["autoRenew"] as? [String: Any])?["enabled"] as? Bool
            ?? (dict["confirmedAutoRenew"] as? [String: Any])?["enabled"] as? Bool

        return TokenPlanSnapshot(
            planName: name,
            editionLabel: "个人版",
            status: status,
            usedPercent: percent,
            remainingPercent: remainingPercent,
            primaryDateLabel: resetDisplay == nil ? nil : "额度重置",
            primaryDate: resetDisplay,
            secondaryDateLabel: expiryDisplay == nil ? nil : "套餐到期",
            secondaryDate: expiryDisplay,
            autoRenew: autoRenew,
            totalCredits: nil,
            remainingCredits: nil,
            addonRemaining: nil,
            fetchedAt: fetchedAt
        )
    }

    private static func buildTeam(_ team: [String: Any], root: [String: Any], fetchedAt: Date) throws -> TokenPlanSnapshot {
        let seatSummary = (team["seatSummary"] as? [String: Any]) ?? (root["seatSummary"] as? [String: Any])

        var totalCredits: Double?
        var remainingCredits: Double?
        if let total = seatSummary?["total"] as? [String: Any] {
            let value = number(total["totalValue"])
            let surplus = number(total["surplusValue"])
            if let value, value > 0 {
                totalCredits = value
                remainingCredits = surplus
            }
        }

        var usedPercent: Double?
        var remainingPercent: Double?
        if let totalCredits, let remainingCredits {
            usedPercent = (totalCredits - remainingCredits) / totalCredits * 100
            remainingPercent = remainingCredits / totalCredits * 100
        }

        // Team plans may only expose weekly / five-hour windows.
        for key in ["weeklyCredits", "fiveHourCredits"] {
            if usedPercent != nil { break }
            if let window = team[key] as? [String: Any],
               let used = number(window["used"]),
               let total = number(window["total"]),
               total > 0 {
                let percent = used / total * 100
                usedPercent = percent
                remainingPercent = 100 - percent
            }
        }

        if usedPercent == nil, let percent = number(team["usedPct"]) {
            usedPercent = percent
            remainingPercent = 100 - percent
        }
        guard let percent = usedPercent else {
            throw FetchError.parse("团队套餐数据里没有已用百分比")
        }

        let period = (team["period"] as? [String: Any]) ?? (root["period"] as? [String: Any])
        let autoRenew = (team["autoRenew"] as? [String: Any])?["enabled"] as? Bool
            ?? (root["autoRenew"] as? [String: Any])?["enabled"] as? Bool
        let periodEnd = text(period?["end"])
        var nextFlush: String?
        if let groups = seatSummary?["groups"] as? [[String: Any]] {
            nextFlush = groups.compactMap { text($0["nextCycleFlushTime"]) }.min()
        }

        // A next-cycle flush only means a reset when auto-renew is on. With
        // renewal off, period.end is the expiry date; with an unknown renewal
        // state the date is shown as a cycle date, not a promised reset.
        let primaryLabel: String
        let primaryRaw: String?
        switch autoRenew {
        case .some(true):
            primaryLabel = "下次重置"
            primaryRaw = nextFlush ?? periodEnd
        case .some(false):
            primaryLabel = "到期日"
            primaryRaw = periodEnd
        case .none:
            primaryLabel = "周期日期"
            primaryRaw = periodEnd
        }
        let primaryDisplay = formatDateOnly(primaryRaw)

        let teamName = text(team["name"]) ?? text(root["product"]) ?? "Token Plan"
        let edition = teamName.lowercased().contains("team") ? nil : "团队版"

        return TokenPlanSnapshot(
            planName: teamName,
            editionLabel: edition,
            status: text(team["status"]),
            usedPercent: percent,
            remainingPercent: remainingPercent,
            primaryDateLabel: primaryDisplay == nil ? nil : primaryLabel,
            primaryDate: primaryDisplay,
            secondaryDateLabel: nil,
            secondaryDate: nil,
            autoRenew: autoRenew,
            totalCredits: totalCredits,
            remainingCredits: remainingCredits,
            addonRemaining: nil,
            fetchedAt: fetchedAt
        )
    }

    // MARK: - JSON helpers

    private static func number(_ value: Any?) -> Double? {
        guard let value else { return nil }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            return number.doubleValue
        }
        if let string = value as? String {
            return Double(string)
        }
        return nil
    }

    private static func text(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else { return nil }
        return string
    }

    // MARK: - Dates

    private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    private static let dateOnlyFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日"
        return formatter
    }()

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        return isoFractional.date(from: raw) ?? iso.date(from: raw)
    }

    private static func formatDateTime(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard let date = parseDate(raw) else { return raw }
        return dateTimeFormatter.string(from: date)
    }

    private static func formatDateOnly(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        guard let date = parseDate(raw) else { return raw }
        return dateOnlyFormatter.string(from: date)
    }
}
