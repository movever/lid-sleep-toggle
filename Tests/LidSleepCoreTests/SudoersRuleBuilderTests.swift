import Foundation
import LidSleepCore
import Testing

@Suite("SudoersRuleBuilder")
struct SudoersRuleBuilderTests {
    @Test("Accepts safe POSIX usernames", arguments: [
        "yangruijun",
        "john.doe",
        "user_01",
        "Mac-User.2026_a",
        "a",
    ])
    func validUsernames(username: String) throws {
        #expect(try SudoersRuleBuilder.validateUsername(username) == username)
    }

    @Test("Rejects unsafe or invalid usernames", arguments: [
        "",
        ".",
        "..",
        "-leadingdash",
        "user name",
        "user;rm",
        "user\nroot ALL=(ALL) NOPASSWD: ALL",
        "user\"quote",
        "user'quote",
        "$(whoami)",
        "`id`",
        "root/admin",
        "user*",
        "用户名",
        String(repeating: "a", count: 256),
    ])
    func invalidUsernames(username: String) {
        #expect(throws: LidSleepError.invalidUsername(username)) {
            _ = try SudoersRuleBuilder.validateUsername(username)
        }
    }

    @Test("Generates exact scoped sudoers rule without wildcards")
    func sudoersRuleLineFormat() throws {
        let line = try SudoersRuleBuilder.sudoersRuleLine(for: "yangruijun")
        #expect(
            line == "yangruijun ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1"
        )
        #expect(!line.contains("*"))
    }

    @Test("Generates sudoers file content ending with newline")
    func sudoersFileContentHasTrailingNewline() throws {
        let content = try SudoersRuleBuilder.sudoersFileContent(for: "yangruijun")
        #expect(content.hasSuffix("\n"))
        #expect(content.contains("yangruijun ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1\n"))
    }

    @Test("Generates safe visudo-validated install script and valid POSIX sh syntax")
    func installScriptStructureAndSyntax() throws {
        let script = try SudoersRuleBuilder.installSudoersShellScript(for: "yangruijun")
        #expect(script.contains("/usr/bin/mktemp"))
        #expect(script.contains("trap cleanup EXIT"))
        #expect(script.contains("/usr/sbin/visudo -cf \"$tmp_file\""))
        #expect(script.contains("/usr/bin/install -o root -g wheel -m 0440 \"$tmp_file\" /etc/sudoers.d/lid-sleep-toggle"))

        // Syntax-check generated shell script with `/bin/sh -n` (read-only, does not execute).
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-n", "-c", script]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    @Test("Generates clean remove script")
    func removeScriptStructure() {
        let script = SudoersRuleBuilder.removeSudoersShellScript()
        #expect(script.contains("/bin/rm -f /etc/sudoers.d/lid-sleep-toggle"))
    }

    @Test("Escapes quotes, backslashes, and control whitespace for AppleScript strings")
    func escapeForAppleScript() {
        let raw = "echo \"a\\b\"\nline2\tcol"
        let escaped = SudoersRuleBuilder.escapeForAppleScriptString(raw)
        #expect(escaped == #"echo \"a\\b\"\nline2\tcol"#)
    }

    @Test("Formats toggle AppleScript command and Chinese prompt")
    func toggleAppleScriptFormatting() {
        let onScript = SudoersRuleBuilder.togglePmsetAppleScript(mode: .preventSleep)
        #expect(
            onScript == #"do shell script "/usr/bin/pmset -a disablesleep 1" with administrator privileges with prompt "合盖不睡眠需要管理员权限以修改系统电源设置""#
        )

        let offScript = SudoersRuleBuilder.togglePmsetAppleScript(mode: .normal)
        #expect(
            offScript == #"do shell script "/usr/bin/pmset -a disablesleep 0" with administrator privileges with prompt "合盖不睡眠需要管理员权限以修改系统电源设置""#
        )
    }

    @Test("Detects AppleScript user cancel -128 across locales")
    func detectUserCancel() {
        #expect(SudoersRuleBuilder.isUserCancelledError(stderr: "execution error: User canceled. (-128)", exitCode: 1))
        #expect(SudoersRuleBuilder.isUserCancelledError(stderr: "0:86: execution error: 用户已取消。 (-128)", exitCode: 1))
        #expect(SudoersRuleBuilder.isUserCancelledError(stderr: "error -128 occurred", exitCode: 1))
        #expect(!SudoersRuleBuilder.isUserCancelledError(stderr: "execution error: User canceled. (-128)", exitCode: 0))
        #expect(!SudoersRuleBuilder.isUserCancelledError(stderr: "error -1280 occurred", exitCode: 1))
        #expect(!SudoersRuleBuilder.isUserCancelledError(stderr: "permission denied", exitCode: 1))
    }

    @Test("Detects sudo -n password required errors")
    func detectSudoPasswordRequired() {
        #expect(SudoersRuleBuilder.isSudoPasswordRequired(stderr: "sudo: a password is required\n", exitCode: 1))
        #expect(SudoersRuleBuilder.isSudoPasswordRequired(stderr: "sudo: no tty present and no askpass program specified", exitCode: 1))
        #expect(!SudoersRuleBuilder.isSudoPasswordRequired(stderr: "sudo: a password is required", exitCode: 0))
        #expect(!SudoersRuleBuilder.isSudoPasswordRequired(stderr: "pmset: invalid option", exitCode: 1))
    }
}
