import Foundation

public enum SudoersRuleBuilder: Sendable {
    public static let pmsetPath = "/usr/bin/pmset"
    public static let sudoPath = "/usr/bin/sudo"
    public static let osascriptPath = "/usr/bin/osascript"
    public static let visudoPath = "/usr/sbin/visudo"
    public static let installPath = "/usr/bin/install"
    public static let sudoersDirectoryPath = "/etc/sudoers.d"
    public static let sudoersFilePath = "/etc/sudoers.d/lid-sleep-toggle"

    public static let disableSleep0Command = "/usr/bin/pmset -a disablesleep 0"
    public static let disableSleep1Command = "/usr/bin/pmset -a disablesleep 1"

    public static let togglePrompt = "合盖不睡眠需要管理员权限以修改系统电源设置"
    public static let installSudoersPrompt = "合盖不睡眠需要一次管理员授权以配置免密切换规则（仅限 pmset disablesleep 0/1）"
    public static let removeSudoersPrompt = "合盖不睡眠需要管理员权限以移除免密授权规则"

    /// Validates a macOS username against `^[A-Za-z0-9._-]+$` and rejects unsafe edge values
    /// such as empty strings, `.`, `..`, leading `-`, or overly long strings.
    public static func validateUsername(_ username: String) throws -> String {
        guard !username.isEmpty, username.count <= 255 else {
            throw LidSleepError.invalidUsername(username)
        }
        guard username != ".", username != "..", !username.hasPrefix("-") else {
            throw LidSleepError.invalidUsername(username)
        }

        let isValid = username.unicodeScalars.allSatisfy { scalar in
            (scalar >= "A" && scalar <= "Z")
                || (scalar >= "a" && scalar <= "z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "."
                || scalar == "_"
                || scalar == "-"
        }
        guard isValid else {
            throw LidSleepError.invalidUsername(username)
        }
        return username
    }

    /// Generates the exact scoped sudoers rule line for a validated username.
    public static func sudoersRuleLine(for username: String) throws -> String {
        let validUser = try validateUsername(username)
        return "\(validUser) ALL=(root) NOPASSWD: \(disableSleep0Command), \(disableSleep1Command)"
    }

    /// Generates the complete `/etc/sudoers.d/lid-sleep-toggle` file content (including trailing newline).
    public static func sudoersFileContent(for username: String) throws -> String {
        let rule = try sudoersRuleLine(for: username)
        return """
        # Managed by LidSleepToggle (com.movever.LidSleepToggle)
        # Allows toggling macOS lid-close sleep without repeated password prompts.
        \(rule)

        """
    }

    /// Generates a POSIX `/bin/sh` script that writes the sudoers rule to a temp file,
    /// validates it with `visudo -cf`, atomically installs it as `root:wheel` mode `0440`,
    /// and always removes the temp file on exit.
    public static func installSudoersShellScript(for username: String) throws -> String {
        let content = try sudoersFileContent(for: username)
        let bodyWithoutTrailingNewline = content.hasSuffix("\n") ? String(content.dropLast()) : content
        return """
        set -eu
        tmp_file="$(/usr/bin/mktemp /tmp/lid-sleep-toggle-sudoers.XXXXXX)"
        cleanup() { /bin/rm -f "$tmp_file"; }
        trap cleanup EXIT
        /bin/cat <<'EOF' > "$tmp_file"
        \(bodyWithoutTrailingNewline)
        EOF
        /bin/chmod 0440 "$tmp_file"
        \(visudoPath) -cf "$tmp_file"
        \(installPath) -d -o root -g wheel -m 0755 \(sudoersDirectoryPath)
        \(installPath) -o root -g wheel -m 0440 "$tmp_file" \(sudoersFilePath)
        """
    }

    /// Generates a POSIX `/bin/sh` script that removes `/etc/sudoers.d/lid-sleep-toggle`.
    public static func removeSudoersShellScript() -> String {
        """
        set -eu
        /bin/rm -f \(sudoersFilePath)
        """
    }

    /// Escapes a string for safe inclusion inside an AppleScript double-quoted string literal.
    public static func escapeForAppleScriptString(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count + 16)
        for character in text {
            switch character {
            case "\\":
                result.append("\\\\")
            case "\"":
                result.append("\\\"")
            case "\n":
                result.append("\\n")
            case "\r":
                result.append("\\r")
            case "\t":
                result.append("\\t")
            default:
                result.append(character)
            }
        }
        return result
    }

    /// Builds an AppleScript `do shell script ... with administrator privileges with prompt ...` statement.
    public static func privilegedAppleScript(shellCommand: String, prompt: String) -> String {
        let escapedCommand = escapeForAppleScriptString(shellCommand)
        let escapedPrompt = escapeForAppleScriptString(prompt)
        return "do shell script \"\(escapedCommand)\" with administrator privileges with prompt \"\(escapedPrompt)\""
    }

    /// Builds the fallback AppleScript to toggle `pmset -a disablesleep <0|1>` directly.
    public static func togglePmsetAppleScript(mode: LidSleepMode) -> String {
        let command = "\(pmsetPath) -a disablesleep \(mode.pmsetValue)"
        return privilegedAppleScript(shellCommand: command, prompt: togglePrompt)
    }

    /// Builds the one-time AppleScript to validate and install `/etc/sudoers.d/lid-sleep-toggle`.
    public static func installSudoersAppleScript(for username: String) throws -> String {
        let script = try installSudoersShellScript(for: username)
        return privilegedAppleScript(shellCommand: script, prompt: installSudoersPrompt)
    }

    /// Builds the AppleScript to remove `/etc/sudoers.d/lid-sleep-toggle`.
    public static func removeSudoersAppleScript() -> String {
        privilegedAppleScript(shellCommand: removeSudoersShellScript(), prompt: removeSudoersPrompt)
    }

    /// Detects whether an `osascript` failure represents the user cancelling the authorization dialog (`-128`).
    public static func isUserCancelledError(stderr: String, exitCode: Int32) -> Bool {
        guard exitCode != 0 else { return false }
        return isUserCancelledStderr(stderr)
    }

    /// Pure stderr detector for AppleScript user cancellation (`-128` or localized cancel text).
    public static func isUserCancelledStderr(_ stderr: String) -> Bool {
        if stderr.contains("(-128)") {
            return true
        }
        if stderr.range(of: #"(?<![0-9])-128(?![0-9])"#, options: .regularExpression) != nil {
            return true
        }
        let lowered = stderr.lowercased()
        if lowered.contains("user canceled") || lowered.contains("user cancelled") {
            return true
        }
        if stderr.contains("用户已取消") {
            return true
        }
        return false
    }

    /// Detects whether `sudo -n` failed because a password was required.
    public static func isSudoPasswordRequired(stderr: String, exitCode: Int32) -> Bool {
        guard exitCode != 0 else { return false }
        let lowered = stderr.lowercased()
        return lowered.contains("a password is required")
            || lowered.contains("no tty present")
            || stderr.contains("需要密码")
    }
}
