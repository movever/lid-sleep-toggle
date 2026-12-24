import Foundation

public enum LidSleepMode: Int, Sendable, Equatable, Hashable {
    /// `SleepDisabled = 0`: macOS sleeps normally when the lid closes.
    case normal = 0
    /// `SleepDisabled = 1`: macOS stays awake when the lid closes.
    case preventSleep = 1

    public var toggled: LidSleepMode {
        switch self {
        case .normal: .preventSleep
        case .preventSleep: .normal
        }
    }

    public var pmsetValue: String {
        String(rawValue)
    }
}

public enum LidSleepState: Sendable, Equatable, Hashable {
    case mode(LidSleepMode)
    case unknown

    public var mode: LidSleepMode? {
        switch self {
        case .mode(let mode): mode
        case .unknown: nil
        }
    }

    public var isSleepDisabled: Bool? {
        switch self {
        case .mode(.preventSleep): true
        case .mode(.normal): false
        case .unknown: nil
        }
    }
}

public struct PowerSleepSummary: Sendable, Equatable, Hashable {
    public let acSleepMinutes: Int?
    public let batterySleepMinutes: Int?

    public init(acSleepMinutes: Int?, batterySleepMinutes: Int?) {
        self.acSleepMinutes = acSleepMinutes
        self.batterySleepMinutes = batterySleepMinutes
    }

    public static func formatSleepMinutes(_ minutes: Int?) -> String {
        guard let minutes else {
            return "未知"
        }
        return minutes == 0 ? "关闭" : "\(minutes) 分钟"
    }

    public var acDisplayText: String {
        Self.formatSleepMinutes(acSleepMinutes)
    }

    public var batteryDisplayText: String {
        Self.formatSleepMinutes(batterySleepMinutes)
    }
}

public struct PowerStatusSnapshot: Sendable, Equatable {
    public let lidSleepState: LidSleepState
    public let powerSummary: PowerSleepSummary
    public let updatedAt: Date

    public init(
        lidSleepState: LidSleepState,
        powerSummary: PowerSleepSummary,
        updatedAt: Date = Date()
    ) {
        self.lidSleepState = lidSleepState
        self.powerSummary = powerSummary
        self.updatedAt = updatedAt
    }
}

public struct PasswordlessAuthStatus: Sendable, Equatable {
    public let isConfigured: Bool
    public let sudoersFileExists: Bool

    public init(isConfigured: Bool, sudoersFileExists: Bool) {
        self.isConfigured = isConfigured
        self.sudoersFileExists = sudoersFileExists
    }
}

public enum LidSleepError: Error, Sendable, Equatable, LocalizedError {
    case userCancelled
    case invalidUsername(String)
    case commandFailed(command: String, exitCode: Int32, stderr: String)
    case verificationMismatch(expected: LidSleepMode, actual: LidSleepState)
    case sudoersVerificationFailed(String)
    case processLaunchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .userCancelled:
            return "已取消授权"
        case .invalidUsername(let username):
            return "当前用户名格式不安全，无法生成 sudoers 规则：\(username)"
        case .commandFailed(_, let exitCode, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "命令执行失败（退出码 \(exitCode)）"
            }
            return "操作失败（退出码 \(exitCode)）：\(trimmed)"
        case .verificationMismatch(let expected, let actual):
            let expectedText = expected == .preventSleep ? "1（开启）" : "0（关闭）"
            let actualText: String = switch actual {
            case .mode(.preventSleep): "1（开启）"
            case .mode(.normal): "0（关闭）"
            case .unknown: "未知"
            }
            return "状态校验不一致：期望 SleepDisabled = \(expectedText)，实际为 \(actualText)"
        case .sudoersVerificationFailed(let detail):
            return "免密规则已写入，但校验未通过：\(detail)"
        case .processLaunchFailed(let detail):
            return "无法启动系统命令：\(detail)"
        }
    }
}
