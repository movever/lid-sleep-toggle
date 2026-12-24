import Foundation

public struct LidSleepService: Sendable {
    private let runner: any ProcessRunning
    private let fileChecker: any FileChecking
    private let usernameProvider: @Sendable () -> String

    public init(
        runner: any ProcessRunning = LiveProcessRunner(),
        fileChecker: any FileChecking = LiveFileChecker(),
        usernameProvider: @escaping @Sendable () -> String = { NSUserName() }
    ) {
        self.runner = runner
        self.fileChecker = fileChecker
        self.usernameProvider = usernameProvider
    }

    /// Reads current `SleepDisabled` state (`pmset -g`) and AC/Battery sleep settings (`pmset -g custom`).
    public func fetchPowerStatus() async throws -> PowerStatusSnapshot {
        let pmsetURL = URL(fileURLWithPath: SudoersRuleBuilder.pmsetPath)
        async let generalTask = runner.run(executableURL: pmsetURL, arguments: ["-g"])
        async let customTask = try? runner.run(executableURL: pmsetURL, arguments: ["-g", "custom"])

        let generalOutput = try await generalTask
        guard generalOutput.exitCode == 0 else {
            throw LidSleepError.commandFailed(
                command: "\(SudoersRuleBuilder.pmsetPath) -g",
                exitCode: generalOutput.exitCode,
                stderr: generalOutput.stderr
            )
        }

        let lidSleepState = PmsetParser.parseSleepDisabled(from: generalOutput.stdout)
        let customOutput = await customTask
        let summary: PowerSleepSummary
        if let customOutput, customOutput.exitCode == 0 {
            summary = PmsetParser.parsePowerSleepSummary(from: customOutput.stdout)
        } else {
            summary = PowerSleepSummary(acSleepMinutes: nil, batterySleepMinutes: nil)
        }

        return PowerStatusSnapshot(
            lidSleepState: lidSleepState,
            powerSummary: summary,
            updatedAt: Date()
        )
    }

    /// Read-only check verifying whether passwordless `sudo -n` is active for BOTH exact `pmset` commands.
    public func checkPasswordlessAuthStatus() async -> PasswordlessAuthStatus {
        let sudoersExists = fileChecker.fileExists(atPath: SudoersRuleBuilder.sudoersFilePath)
        let sudoURL = URL(fileURLWithPath: SudoersRuleBuilder.sudoPath)

        async let check0Task = try? runner.run(
            executableURL: sudoURL,
            arguments: ["-n", "-l", SudoersRuleBuilder.pmsetPath, "-a", "disablesleep", "0"]
        )
        async let check1Task = try? runner.run(
            executableURL: sudoURL,
            arguments: ["-n", "-l", SudoersRuleBuilder.pmsetPath, "-a", "disablesleep", "1"]
        )

        guard let check0 = await check0Task,
              let check1 = await check1Task,
              SudoersPolicyParser.matchesCommandCheckOutput(
                  check0,
                  expectedCommand: SudoersRuleBuilder.disableSleep0Command
              ),
              SudoersPolicyParser.matchesCommandCheckOutput(
                  check1,
                  expectedCommand: SudoersRuleBuilder.disableSleep1Command
              )
        else {
            return PasswordlessAuthStatus(isConfigured: false, sudoersFileExists: sudoersExists)
        }

        // Confirm via `sudo -n -l` that the matching policy actually carries `NOPASSWD:`
        // rather than a temporary cached sudo timestamp or unrelated NOPASSWD rule.
        guard let listOutput = try? await runner.run(executableURL: sudoURL, arguments: ["-n", "-l"]),
              listOutput.exitCode == 0,
              SudoersPolicyParser.hasPasswordlessPmsetAccess(in: listOutput.stdout)
        else {
            return PasswordlessAuthStatus(isConfigured: false, sudoersFileExists: sudoersExists)
        }

        return PasswordlessAuthStatus(isConfigured: true, sudoersFileExists: sudoersExists)
    }

    /// Applies `pmset -a disablesleep <0|1>`, using passwordless `sudo -n` when configured
    /// (with automatic fallback to `osascript` admin auth if sudo asks for a password),
    /// then re-reads `pmset -g` to verify the actual system state.
    public func setLidSleepMode(_ target: LidSleepMode, preferPasswordless: Bool) async throws -> PowerStatusSnapshot {
        var usedPasswordless = false

        if preferPasswordless {
            let sudoURL = URL(fileURLWithPath: SudoersRuleBuilder.sudoPath)
            let output = try await runner.run(
                executableURL: sudoURL,
                arguments: ["-n", SudoersRuleBuilder.pmsetPath, "-a", "disablesleep", target.pmsetValue]
            )
            if output.exitCode == 0 {
                usedPasswordless = true
            } else if !SudoersRuleBuilder.isSudoPasswordRequired(stderr: output.stderr, exitCode: output.exitCode) {
                throw LidSleepError.commandFailed(
                    command: "\(SudoersRuleBuilder.sudoPath) -n \(SudoersRuleBuilder.pmsetPath) -a disablesleep \(target.pmsetValue)",
                    exitCode: output.exitCode,
                    stderr: output.stderr
                )
            }
        }

        if !usedPasswordless {
            let script = SudoersRuleBuilder.togglePmsetAppleScript(mode: target)
            try await runPrivilegedAppleScript(script, commandLabel: "osascript (pmset disablesleep \(target.pmsetValue))")
        }

        // Always re-read live `pmset -g` state to verify the change took effect.
        let verifiedSnapshot = try await fetchPowerStatus()
        guard verifiedSnapshot.lidSleepState == .mode(target) else {
            throw LidSleepError.verificationMismatch(expected: target, actual: verifiedSnapshot.lidSleepState)
        }
        return verifiedSnapshot
    }

    /// Runs a single macOS administrator authorization dialog to validate and install
    /// `/etc/sudoers.d/lid-sleep-toggle`, then verifies passwordless access.
    public func installPasswordlessAuth() async throws -> PasswordlessAuthStatus {
        let username = usernameProvider()
        let script = try SudoersRuleBuilder.installSudoersAppleScript(for: username)
        try await runPrivilegedAppleScript(script, commandLabel: "osascript (install sudoers)")

        let status = await checkPasswordlessAuthStatus()
        guard status.isConfigured else {
            throw LidSleepError.sudoersVerificationFailed("sudo -n -l 未检测到生效的 NOPASSWD 规则")
        }
        return status
    }

    /// Runs a macOS administrator authorization dialog to delete `/etc/sudoers.d/lid-sleep-toggle`.
    public func removePasswordlessAuth() async throws -> PasswordlessAuthStatus {
        let script = SudoersRuleBuilder.removeSudoersAppleScript()
        try await runPrivilegedAppleScript(script, commandLabel: "osascript (remove sudoers)")
        return await checkPasswordlessAuthStatus()
    }

    private func runPrivilegedAppleScript(_ script: String, commandLabel: String) async throws {
        let osascriptURL = URL(fileURLWithPath: SudoersRuleBuilder.osascriptPath)
        let output = try await runner.run(executableURL: osascriptURL, arguments: ["-e", script])
        guard output.exitCode == 0 else {
            if SudoersRuleBuilder.isUserCancelledError(stderr: output.stderr, exitCode: output.exitCode) {
                throw LidSleepError.userCancelled
            }
            throw LidSleepError.commandFailed(
                command: commandLabel,
                exitCode: output.exitCode,
                stderr: output.stderr
            )
        }
    }
}
