import LidSleepCore
import Testing

@Suite("SudoersPolicyParser")
struct SudoersPolicyParserTests {
    @Test("Matches sudo -n -l <command> output accurately")
    func matchesCommandCheckOutput() {
        let ok = ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 0\n", stderr: "")
        #expect(SudoersPolicyParser.matchesCommandCheckOutput(ok, expectedCommand: SudoersRuleBuilder.disableSleep0Command))

        let failed = ProcessOutput(exitCode: 1, stdout: "/usr/bin/pmset -a disablesleep 0\n", stderr: "sudo: a password is required")
        #expect(!SudoersPolicyParser.matchesCommandCheckOutput(failed, expectedCommand: SudoersRuleBuilder.disableSleep0Command))

        let wrongCommand = ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 1\n", stderr: "")
        #expect(!SudoersPolicyParser.matchesCommandCheckOutput(wrongCommand, expectedCommand: SudoersRuleBuilder.disableSleep0Command))
    }

    @Test("Accepts exact single-line scoped NOPASSWD rule")
    func exactScopedRule() {
        let output = """
        Matching Defaults entries for yangruijun on MacBook:
            env_reset, timestamp_timeout=5

        User yangruijun may run the following commands on MacBook:
            (ALL) ALL
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
        """
        #expect(SudoersPolicyParser.hasPasswordlessPmsetAccess(in: output))
    }

    @Test("Accepts wrapped multi-line and separate NOPASSWD rules")
    func wrappedAndSeparateRules() {
        let wrapped = """
        User yangruijun may run the following commands on MacBook:
            (root : wheel) NOSETENV: NOPASSWD: /usr/bin/pmset -a disablesleep 0,
                /usr/bin/pmset -a disablesleep 1
        """
        #expect(SudoersPolicyParser.hasPasswordlessPmsetAccess(in: wrapped))

        let separate = """
        User yangruijun may run the following commands on MacBook:
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 1
        """
        #expect(SudoersPolicyParser.hasPasswordlessPmsetAccess(in: separate))
    }

    @Test("Accepts global ALL NOPASSWD rule")
    func globalNoPasswdAll() {
        let output = """
        User yangruijun may run the following commands on MacBook:
            (ALL : ALL) NOPASSWD: ALL
        """
        #expect(SudoersPolicyParser.hasPasswordlessPmsetAccess(in: output))
    }

    @Test("Rejects cached-timestamp or unrelated NOPASSWD false positives")
    func rejectsFalsePositives() {
        let cachedOnly = """
        User yangruijun may run the following commands on MacBook:
            (ALL) ALL
        """
        #expect(!SudoersPolicyParser.hasPasswordlessPmsetAccess(in: cachedOnly))

        let unrelatedNoPasswd = """
        User yangruijun may run the following commands on MacBook:
            (ALL) ALL
            (root) NOPASSWD: /usr/bin/true
        """
        #expect(!SudoersPolicyParser.hasPasswordlessPmsetAccess(in: unrelatedNoPasswd))

        let onlyZeroAllowed = """
        User yangruijun may run the following commands on MacBook:
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0
        """
        #expect(!SudoersPolicyParser.hasPasswordlessPmsetAccess(in: onlyZeroAllowed))

        let passwdResetBeforeOne = """
        User yangruijun may run the following commands on MacBook:
            (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, PASSWD: /usr/bin/pmset -a disablesleep 1
        """
        #expect(!SudoersPolicyParser.hasPasswordlessPmsetAccess(in: passwdResetBeforeOne))

        let nonRootUser = """
        User yangruijun may run the following commands on MacBook:
            (nobody) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
        """
        #expect(!SudoersPolicyParser.hasPasswordlessPmsetAccess(in: nonRootUser))
    }
}
