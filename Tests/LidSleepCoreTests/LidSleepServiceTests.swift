import Foundation
import LidSleepCore
import Testing

private actor MockProcessRunner: ProcessRunning {
    struct Invocation: Sendable, Equatable {
        let path: String
        let arguments: [String]
    }

    private(set) var invocations: [Invocation] = []
    private let handler: @Sendable (Invocation) throws -> ProcessOutput

    init(handler: @escaping @Sendable (Invocation) throws -> ProcessOutput) {
        self.handler = handler
    }

    func run(executableURL: URL, arguments: [String]) async throws -> ProcessOutput {
        let invocation = Invocation(path: executableURL.path, arguments: arguments)
        invocations.append(invocation)
        return try handler(invocation)
    }
}

private struct MockFileChecker: FileChecking, Sendable {
    let existingPaths: Set<String>

    func fileExists(atPath path: String) -> Bool {
        existingPaths.contains(path)
    }
}

@Suite("LidSleepService")
struct LidSleepServiceTests {
    private static let pmsetGDisabled1 = """
    System-wide power settings:
     SleepDisabled\t\t1
    """

    private static let pmsetGDisabled0 = """
    System-wide power settings:
     SleepDisabled\t\t0
    """

    private static let pmsetCustom = """
    Battery Power:
     sleep                1
    AC Power:
     sleep                0
    """

    private static let sudoListWithRule = """
    User yangruijun may run the following commands on MacBook:
        (ALL) ALL
        (root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
    """

    @Test("Fetches pmset -g and pmset -g custom snapshot")
    func fetchPowerStatus() async throws {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.pmsetPath && invocation.arguments == ["-g"] {
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetGDisabled1, stderr: "")
            }
            if invocation.path == SudoersRuleBuilder.pmsetPath && invocation.arguments == ["-g", "custom"] {
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetCustom, stderr: "")
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
        }

        let service = LidSleepService(runner: runner, fileChecker: MockFileChecker(existingPaths: []))
        let snapshot = try await service.fetchPowerStatus()
        #expect(snapshot.lidSleepState == .mode(.preventSleep))
        #expect(snapshot.powerSummary.acSleepMinutes == 0)
        #expect(snapshot.powerSummary.batterySleepMinutes == 1)
    }

    @Test("Detects active passwordless sudoers policy")
    func checkPasswordlessConfigured() async {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.sudoPath {
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 0\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 1\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l"] {
                    return ProcessOutput(exitCode: 0, stdout: Self.sudoListWithRule, stderr: "")
                }
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
        }

        let service = LidSleepService(
            runner: runner,
            fileChecker: MockFileChecker(existingPaths: [SudoersRuleBuilder.sudoersFilePath])
        )
        let status = await service.checkPasswordlessAuthStatus()
        #expect(status == PasswordlessAuthStatus(isConfigured: true, sudoersFileExists: true))
    }

    @Test("Toggles via sudo -n without osascript when passwordless is configured, then verifies")
    func toggleViaPasswordlessSudo() async throws {
        let runner = MockProcessRunner { invocation in
            switch (invocation.path, invocation.arguments) {
            case (SudoersRuleBuilder.sudoPath, ["-n", "/usr/bin/pmset", "-a", "disablesleep", "0"]):
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            case (SudoersRuleBuilder.pmsetPath, ["-g"]):
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetGDisabled0, stderr: "")
            case (SudoersRuleBuilder.pmsetPath, ["-g", "custom"]):
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetCustom, stderr: "")
            default:
                return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
            }
        }

        let service = LidSleepService(runner: runner, fileChecker: MockFileChecker(existingPaths: []))
        let snapshot = try await service.setLidSleepMode(.normal, preferPasswordless: true)
        #expect(snapshot.lidSleepState == .mode(.normal))

        let invocations = await runner.invocations
        #expect(invocations.contains { $0.path == SudoersRuleBuilder.sudoPath })
        #expect(!invocations.contains { $0.path == SudoersRuleBuilder.osascriptPath })
    }

    @Test("Falls back to osascript when sudo -n requires password and handles user cancel -128")
    func fallbackToOsascriptAndCancel() async {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.sudoPath {
                return ProcessOutput(exitCode: 1, stdout: "", stderr: "sudo: a password is required\n")
            }
            if invocation.path == SudoersRuleBuilder.osascriptPath {
                return ProcessOutput(exitCode: 1, stdout: "", stderr: "execution error: User canceled. (-128)\n")
            }
            return ProcessOutput(exitCode: 0, stdout: Self.pmsetGDisabled1, stderr: "")
        }

        let service = LidSleepService(runner: runner, fileChecker: MockFileChecker(existingPaths: []))
        await #expect(throws: LidSleepError.userCancelled) {
            _ = try await service.setLidSleepMode(.normal, preferPasswordless: true)
        }
    }

    @Test("Reports verification mismatch when pmset -g does not match requested target")
    func verificationMismatch() async {
        let runner = MockProcessRunner { invocation in
            switch (invocation.path, invocation.arguments) {
            case (SudoersRuleBuilder.osascriptPath, _):
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            case (SudoersRuleBuilder.pmsetPath, ["-g"]):
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetGDisabled0, stderr: "")
            case (SudoersRuleBuilder.pmsetPath, ["-g", "custom"]):
                return ProcessOutput(exitCode: 0, stdout: Self.pmsetCustom, stderr: "")
            default:
                return ProcessOutput(exitCode: 1, stdout: "", stderr: "")
            }
        }

        let service = LidSleepService(runner: runner, fileChecker: MockFileChecker(existingPaths: []))
        await #expect(throws: LidSleepError.verificationMismatch(expected: .preventSleep, actual: .mode(.normal))) {
            _ = try await service.setLidSleepMode(.preventSleep, preferPasswordless: false)
        }
    }

    @Test("Installs scoped sudoers rule via osascript and verifies passwordless status")
    func installPasswordlessAuth() async throws {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.osascriptPath {
                let script = invocation.arguments.last ?? ""
                #expect(script.contains("visudo -cf"))
                #expect(script.contains("/etc/sudoers.d/lid-sleep-toggle"))
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            }
            if invocation.path == SudoersRuleBuilder.sudoPath {
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 0\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 1\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l"] {
                    return ProcessOutput(exitCode: 0, stdout: Self.sudoListWithRule, stderr: "")
                }
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
        }

        let service = LidSleepService(
            runner: runner,
            fileChecker: MockFileChecker(existingPaths: [SudoersRuleBuilder.sudoersFilePath]),
            usernameProvider: { "yangruijun" }
        )
        let status = try await service.installPasswordlessAuth()
        #expect(status == PasswordlessAuthStatus(isConfigured: true, sudoersFileExists: true))
    }

    @Test("Removes sudoers rule via osascript and returns updated status")
    func removePasswordlessAuth() async throws {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.osascriptPath {
                let script = invocation.arguments.last ?? ""
                #expect(script.contains("/bin/rm -f /etc/sudoers.d/lid-sleep-toggle"))
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "sudo: a password is required")
        }

        let service = LidSleepService(
            runner: runner,
            fileChecker: MockFileChecker(existingPaths: []),
            usernameProvider: { "yangruijun" }
        )
        let status = try await service.removePasswordlessAuth()
        #expect(status == PasswordlessAuthStatus(isConfigured: false, sudoersFileExists: false))
    }

    @Test("Rejects cached sudo timestamp when sudo -n -l lacks NOPASSWD rule")
    func checkPasswordlessRejectsCachedTimestamp() async {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.sudoPath {
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "0"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 0\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l", "/usr/bin/pmset", "-a", "disablesleep", "1"] {
                    return ProcessOutput(exitCode: 0, stdout: "/usr/bin/pmset -a disablesleep 1\n", stderr: "")
                }
                if invocation.arguments == ["-n", "-l"] {
                    return ProcessOutput(
                        exitCode: 0,
                        stdout: "User yangruijun may run the following commands on MacBook:\n    (ALL) ALL\n",
                        stderr: ""
                    )
                }
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "unexpected")
        }

        let service = LidSleepService(runner: runner, fileChecker: MockFileChecker(existingPaths: []))
        let status = await service.checkPasswordlessAuthStatus()
        #expect(status == PasswordlessAuthStatus(isConfigured: false, sudoersFileExists: false))
    }

    @Test("Throws sudoersVerificationFailed if post-install sudo -n -l check still fails")
    func installPasswordlessVerificationFailure() async {
        let runner = MockProcessRunner { invocation in
            if invocation.path == SudoersRuleBuilder.osascriptPath {
                return ProcessOutput(exitCode: 0, stdout: "", stderr: "")
            }
            return ProcessOutput(exitCode: 1, stdout: "", stderr: "sudo: a password is required\n")
        }

        let service = LidSleepService(
            runner: runner,
            fileChecker: MockFileChecker(existingPaths: [SudoersRuleBuilder.sudoersFilePath]),
            usernameProvider: { "yangruijun" }
        )

        await #expect(throws: LidSleepError.self) {
            _ = try await service.installPasswordlessAuth()
        }
    }

    @Test("Read-only live check against real macOS pmset and sudo -n -l")
    func liveReadOnlySmokeCheck() async throws {
        let service = LidSleepService()
        let snapshot = try await service.fetchPowerStatus()
        // On real macOS laptops/desktops, pmset -g succeeds and returns a valid snapshot.
        #expect(snapshot.lidSleepState == .mode(.normal) || snapshot.lidSleepState == .mode(.preventSleep) || snapshot.lidSleepState == .unknown)
        #expect(snapshot.powerSummary.acSleepMinutes != nil)

        // Ensure non-interactive sudo check returns cleanly without hanging or prompting.
        let authStatus = await service.checkPasswordlessAuthStatus()
        _ = authStatus
    }
}
