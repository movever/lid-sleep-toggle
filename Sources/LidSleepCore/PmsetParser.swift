import Foundation

public enum PmsetParser: Sendable {
    /// Parses `SleepDisabled` (0 or 1) from `pmset -g` output.
    public static func parseSleepDisabled(from output: String) -> LidSleepState {
        let lines = output.components(separatedBy: .newlines)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let tokens = splitHorizontalWhitespace(trimmed)
            guard tokens.count >= 2, tokens[0] == "SleepDisabled" else {
                continue
            }

            switch tokens[1] {
            case "0":
                return .mode(.normal)
            case "1":
                return .mode(.preventSleep)
            default:
                return .unknown
            }
        }
        return .unknown
    }

    /// Parses AC Power and Battery Power `sleep` values (in minutes; 0 means disabled)
    /// from `pmset -g custom` output.
    public static func parsePowerSleepSummary(from output: String) -> PowerSleepSummary {
        enum Section {
            case none
            case battery
            case ac
            case other
        }

        var currentSection: Section = .none
        var acSleep: Int?
        var batterySleep: Int?

        let lines = output.components(separatedBy: .newlines)
        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if trimmed.hasSuffix(":") {
                let lowered = trimmed.lowercased()
                if lowered == "battery power:" {
                    currentSection = .battery
                } else if lowered == "ac power:" {
                    currentSection = .ac
                } else {
                    currentSection = .other
                }
                continue
            }

            let tokens = splitHorizontalWhitespace(trimmed)
            guard tokens.count >= 2, tokens[0] == "sleep" else {
                continue
            }

            guard let value = Int(tokens[1]), value >= 0 else {
                continue
            }

            switch currentSection {
            case .ac:
                acSleep = value
            case .battery:
                batterySleep = value
            case .none, .other:
                break
            }
        }

        return PowerSleepSummary(acSleepMinutes: acSleep, batterySleepMinutes: batterySleep)
    }

    private static func splitHorizontalWhitespace(_ line: String) -> [String] {
        line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }
}
