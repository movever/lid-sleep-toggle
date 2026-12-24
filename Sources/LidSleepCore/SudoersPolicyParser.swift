import Foundation

public enum SudoersPolicyParser: Sendable {
    private static let knownTags: Set<String> = [
        "NOPASSWD", "PASSWD",
        "SETENV", "NOSETENV",
        "EXEC", "NOEXEC",
        "FOLLOW", "NOFOLLOW",
        "LOG_INPUT", "NOLOG_INPUT",
        "LOG_OUTPUT", "NOLOG_OUTPUT",
        "MAIL", "NOMAIL",
        "INTERCEPT", "NOINTERCEPT",
    ]

    /// Verifies that `sudo -n -l <command>` succeeded and printed the expected command path & args.
    public static func matchesCommandCheckOutput(_ output: ProcessOutput, expectedCommand: String) -> Bool {
        guard output.exitCode == 0 else { return false }
        let normalizedExpected = normalizeSpaces(expectedCommand)
        let lines = output.stdout
            .components(separatedBy: .newlines)
            .map { normalizeSpaces($0) }
            .filter { !$0.isEmpty }
        return lines.contains(normalizedExpected)
    }

    /// Parses full `sudo -n -l` output and verifies that `NOPASSWD` root rules permit BOTH
    /// `/usr/bin/pmset -a disablesleep 0` and `/usr/bin/pmset -a disablesleep 1` (or `ALL`).
    ///
    /// Inspecting `NOPASSWD:` explicitly prevents false positives from:
    /// 1) a temporary cached `sudo` timestamp (e.g. from running `sudo` in Terminal recently), or
    /// 2) an unrelated `NOPASSWD:` entry combined with macOS's default `%admin ALL=(ALL) ALL`.
    public static func hasPasswordlessPmsetAccess(in sudoListOutput: String) -> Bool {
        let ruleLines = extractRuleLines(from: sudoListOutput)
        var allows0 = false
        var allows1 = false

        let target0 = normalizeSpaces(SudoersRuleBuilder.disableSleep0Command)
        let target1 = normalizeSpaces(SudoersRuleBuilder.disableSleep1Command)

        for ruleLine in ruleLines {
            guard let (runAs, commandList) = splitRunAsAndCommands(ruleLine),
                  runAsPermitsRoot(runAs)
            else {
                continue
            }

            var isNoPasswd = false
            let specs = commandList.split(separator: ",", omittingEmptySubsequences: false)
            for rawSpec in specs {
                let (updatedNoPasswd, command) = parseCommandSpec(String(rawSpec), inheritingNoPasswd: isNoPasswd)
                isNoPasswd = updatedNoPasswd
                guard isNoPasswd else { continue }

                let normalizedCommand = normalizeSpaces(command)
                if normalizedCommand == "ALL" {
                    allows0 = true
                    allows1 = true
                } else if normalizedCommand == target0 {
                    allows0 = true
                } else if normalizedCommand == target1 {
                    allows1 = true
                }

                if allows0 && allows1 {
                    return true
                }
            }
        }

        return allows0 && allows1
    }

    private static func extractRuleLines(from output: String) -> [String] {
        var rules: [String] = []
        var activeRule: String?

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if let active = activeRule {
                    rules.append(active)
                    activeRule = nil
                }
                continue
            }

            if trimmed.hasPrefix("(") {
                if let active = activeRule {
                    rules.append(active)
                }
                activeRule = trimmed
            } else if activeRule != nil, rawLine.first == " " || rawLine.first == "\t" {
                // Continuation line of a wrapped sudoers rule entry.
                activeRule?.append(" ")
                activeRule?.append(trimmed)
            } else {
                if let active = activeRule {
                    rules.append(active)
                    activeRule = nil
                }
            }
        }

        if let active = activeRule {
            rules.append(active)
        }
        return rules
    }

    private static func splitRunAsAndCommands(_ ruleLine: String) -> (runAs: String, commands: String)? {
        guard ruleLine.hasPrefix("("),
              let closeParen = ruleLine.firstIndex(of: ")")
        else {
            return nil
        }

        let start = ruleLine.index(after: ruleLine.startIndex)
        let runAs = String(ruleLine[start..<closeParen]).trimmingCharacters(in: .whitespaces)
        let afterParen = ruleLine.index(after: closeParen)
        let commands = String(ruleLine[afterParen...]).trimmingCharacters(in: .whitespaces)
        return (runAs, commands)
    }

    private static func runAsPermitsRoot(_ runAs: String) -> Bool {
        // Format is `users` or `users : groups` (e.g. `root`, `ALL`, `ALL : ALL`, `root : wheel`).
        let userPart = runAs.split(separator: ":", maxSplits: 1).first.map(String.init) ?? runAs
        let users = userPart
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return users.contains("root") || users.contains("ALL")
    }

    private static func parseCommandSpec(_ rawSpec: String, inheritingNoPasswd: Bool) -> (isNoPasswd: Bool, command: String) {
        var remaining = rawSpec.trimmingCharacters(in: .whitespaces)
        var isNoPasswd = inheritingNoPasswd

        while true {
            guard let colonIndex = remaining.firstIndex(of: ":") else {
                break
            }
            let prefix = String(remaining[..<colonIndex]).trimmingCharacters(in: .whitespaces)
            // Recognize standard uppercase sudoers tags (e.g. NOPASSWD, PASSWD, NOSETENV)
            // and stop once the prefix contains spaces or path separators.
            guard !prefix.isEmpty,
                  !prefix.contains(" "),
                  !prefix.contains("/"),
                  knownTags.contains(prefix)
            else {
                break
            }

            if prefix == "NOPASSWD" {
                isNoPasswd = true
            } else if prefix == "PASSWD" {
                isNoPasswd = false
            }

            let nextIndex = remaining.index(after: colonIndex)
            remaining = String(remaining[nextIndex...]).trimmingCharacters(in: .whitespaces)
        }

        return (isNoPasswd, remaining)
    }

    private static func normalizeSpaces(_ text: String) -> String {
        text.split(whereSeparator: { $0 == " " || $0 == "\t" })
            .map(String.init)
            .joined(separator: " ")
    }
}
