import LidSleepCore
import Testing

@Suite("PmsetParser")
struct PmsetParserTests {
    @Test("Parses SleepDisabled = 1 with tabs and surrounding lines")
    func parseSleepDisabledOne() {
        let sample = """
        System-wide power settings:
         SleepDisabled\t\t1
        Currently in use:
         Sleep On Power Button 1
         sleep                0 (sleep prevented by powerd)
        """
        #expect(PmsetParser.parseSleepDisabled(from: sample) == .mode(.preventSleep))
    }

    @Test("Parses SleepDisabled = 0 with spaces")
    func parseSleepDisabledZero() {
        let sample = """
        System-wide power settings:
         SleepDisabled    0
        """
        #expect(PmsetParser.parseSleepDisabled(from: sample) == .mode(.normal))
    }

    @Test("Handles CRLF and extra trailing comments on SleepDisabled line")
    func parseSleepDisabledWithExtraFields() {
        let sample = "System-wide power settings:\r\n   SleepDisabled   1   (forced)\r\n"
        #expect(PmsetParser.parseSleepDisabled(from: sample) == .mode(.preventSleep))
    }

    @Test("Returns unknown when SleepDisabled is missing, invalid, or only a partial key match", arguments: [
        "",
        "System-wide power settings:\n sleep 1\n",
        "SleepDisabled 2\n",
        "SleepDisabled abc\n",
        "SleepDisabled\n",
        "MySleepDisabled 1\n",
    ])
    func parseSleepDisabledUnknownCases(input: String) {
        #expect(PmsetParser.parseSleepDisabled(from: input) == .unknown)
    }

    @Test("Parses AC Power and Battery Power sleep from pmset -g custom")
    func parsePowerCustomRealOutput() {
        let sample = """
        Battery Power:
         Sleep On Power Button 1
         lowpowermode         0
         ttyskeepawake        1
         hibernatemode        3
         hibernatefile        /var/vm/sleepimage
         displaysleep         10
         womp                 0
         networkoversleep     0
         sleep                1
         lessbright           1
         disksleep            10
        AC Power:
         Sleep On Power Button 1
         lowpowermode         0
         ttyskeepawake        1
         hibernatemode        3
         hibernatefile        /var/vm/sleepimage
         displaysleep         0
         womp                 1
         networkoversleep     0
         sleep                0
         disksleep            10
        """

        let summary = PmsetParser.parsePowerSleepSummary(from: sample)
        #expect(summary.batterySleepMinutes == 1)
        #expect(summary.acSleepMinutes == 0)
        #expect(summary.batteryDisplayText == "1 分钟")
        #expect(summary.acDisplayText == "关闭")
    }

    @Test("Ignores trailing comments, unrelated sections, and sleep-like keys")
    func parsePowerCustomEdgeCases() {
        let sample = """
        UPS Power:
         sleep                99
        AC Power:
         displaysleep         15
         disksleep            10
         networkoversleep     0
         sleep                12 (sleep prevented by powerd)
        Battery Power:
         displaysleep         5
        """

        let summary = PmsetParser.parsePowerSleepSummary(from: sample)
        #expect(summary.acSleepMinutes == 12)
        #expect(summary.batterySleepMinutes == nil)
        #expect(summary.acDisplayText == "12 分钟")
        #expect(summary.batteryDisplayText == "未知")
    }
}
