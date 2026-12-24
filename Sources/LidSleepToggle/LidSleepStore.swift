import AppKit
import Foundation
import LidSleepCore
import ServiceManagement
import SwiftUI

struct StatusBanner: Equatable {
    enum Kind: Equatable {
        case info
        case success
        case error
    }

    let kind: Kind
    let message: String
}

@MainActor
final class LidSleepStore: ObservableObject {
    @Published private(set) var lidSleepState: LidSleepState = .unknown
    @Published private(set) var powerSummary = PowerSleepSummary(acSleepMinutes: nil, batterySleepMinutes: nil)
    @Published private(set) var passwordlessStatus = PasswordlessAuthStatus(isConfigured: false, sudoersFileExists: false)
    @Published private(set) var isRefreshing = false
    @Published private(set) var isApplying = false
    @Published private(set) var busyMessage: String?
    @Published private(set) var banner: StatusBanner?
    @Published private(set) var launchAtLoginEnabled = false
    @Published private(set) var launchAtLoginNeedsApproval = false
    @Published private(set) var launchAtLoginHint: String?
    @Published private(set) var lastUpdatedAt: Date?

    private let service: LidSleepService
    private var wakeTask: Task<Void, Never>?
    private var lastAutoRefreshAt: Date = .distantPast

    init(service: LidSleepService = LidSleepService()) {
        self.service = service
        refreshLaunchAtLoginState()
        startObservingSystemWake()
        Task { [weak self] in
            await self?.refresh(clearBanner: false)
        }
    }

    deinit {
        wakeTask?.cancel()
    }

    var isBusy: Bool {
        isApplying || isRefreshing
    }

    var menuBarSymbolName: String {
        switch lidSleepState {
        case .mode(.preventSleep):
            return "cup.and.saucer.fill"
        case .mode(.normal):
            return "moon.zzz"
        case .unknown:
            return "questionmark.circle"
        }
    }

    var menuBarAccessibilityLabel: String {
        switch lidSleepState {
        case .mode(.preventSleep):
            return "合盖不睡眠已开启"
        case .mode(.normal):
            return "正常合盖睡眠"
        case .unknown:
            return "合盖睡眠状态未知"
        }
    }

    var statusTitle: String {
        switch lidSleepState {
        case .mode(.preventSleep):
            return "合盖不睡眠已开启"
        case .mode(.normal):
            return "正常合盖睡眠"
        case .unknown:
            return "状态未知"
        }
    }

    var statusSubtitle: String {
        switch lidSleepState {
        case .mode(.preventSleep):
            return "合上盖子后保持唤醒 · SleepDisabled = 1"
        case .mode(.normal):
            return "合上盖子后正常休眠 · SleepDisabled = 0"
        case .unknown:
            return "未能读取当前 SleepDisabled 设置"
        }
    }

    var primaryActionTitle: String {
        switch lidSleepState {
        case .mode(.preventSleep):
            return "关闭合盖不睡眠"
        case .mode(.normal):
            return "开启合盖不睡眠"
        case .unknown:
            return "重新读取状态"
        }
    }

    func dismissBanner() {
        banner = nil
    }

    func handlePopoverOpen() async {
        // Avoid redundant refreshes when both `.task` and `didBecomeKeyNotification` fire together.
        guard Date().timeIntervalSince(lastAutoRefreshAt) > 0.6 else { return }
        lastAutoRefreshAt = Date()
        await refresh(clearBanner: false)
    }

    func refresh(clearBanner: Bool = false) async {
        guard !isApplying, !isRefreshing else { return }

        isRefreshing = true
        if clearBanner {
            banner = nil
        }
        defer { isRefreshing = false }

        async let powerTask: Result<PowerStatusSnapshot, Error> = {
            do {
                return .success(try await self.service.fetchPowerStatus())
            } catch {
                return .failure(error)
            }
        }()
        async let authTask = service.checkPasswordlessAuthStatus()

        let powerResult = await powerTask
        let authStatus = await authTask

        passwordlessStatus = authStatus
        refreshLaunchAtLoginState()

        switch powerResult {
        case .success(let snapshot):
            lidSleepState = snapshot.lidSleepState
            powerSummary = snapshot.powerSummary
            lastUpdatedAt = snapshot.updatedAt
        case .failure(let error):
            lidSleepState = .unknown
            banner = StatusBanner(kind: .error, message: error.localizedDescription)
        }
    }

    func performPrimaryAction() async {
        guard !isApplying else { return }

        guard let currentMode = lidSleepState.mode else {
            await refresh(clearBanner: true)
            return
        }

        await applyMode(currentMode.toggled)
    }

    func applyMode(_ target: LidSleepMode) async {
        guard !isApplying else { return }

        isApplying = true
        busyMessage = passwordlessStatus.isConfigured ? "正在切换电源设置…" : "等待管理员授权…"
        banner = nil
        defer {
            isApplying = false
            busyMessage = nil
        }

        do {
            let snapshot = try await service.setLidSleepMode(
                target,
                preferPasswordless: passwordlessStatus.isConfigured
            )
            lidSleepState = snapshot.lidSleepState
            powerSummary = snapshot.powerSummary
            lastUpdatedAt = snapshot.updatedAt
            passwordlessStatus = await service.checkPasswordlessAuthStatus()
        } catch LidSleepError.userCancelled {
            banner = StatusBanner(kind: .info, message: "已取消授权")
        } catch let error as LidSleepError {
            banner = StatusBanner(kind: .error, message: error.localizedDescription)
            await syncAfterFailure()
        } catch {
            banner = StatusBanner(kind: .error, message: error.localizedDescription)
            await syncAfterFailure()
        }
    }

    func installPasswordlessAuth() async {
        guard !isApplying else { return }

        isApplying = true
        busyMessage = "等待管理员授权…"
        banner = nil
        defer {
            isApplying = false
            busyMessage = nil
        }

        do {
            let status = try await service.installPasswordlessAuth()
            passwordlessStatus = status
            banner = StatusBanner(kind: .success, message: "已开启免重复授权，后续切换不再弹窗")
        } catch LidSleepError.userCancelled {
            banner = StatusBanner(kind: .info, message: "已取消授权，仍可按次授权切换")
        } catch {
            banner = StatusBanner(kind: .error, message: error.localizedDescription)
            passwordlessStatus = await service.checkPasswordlessAuthStatus()
        }
    }

    func removePasswordlessAuth() async {
        guard !isApplying else { return }

        isApplying = true
        busyMessage = "等待管理员授权…"
        banner = nil
        defer {
            isApplying = false
            busyMessage = nil
        }

        do {
            let status = try await service.removePasswordlessAuth()
            passwordlessStatus = status
            banner = StatusBanner(kind: .info, message: "已移除免密授权规则")
        } catch LidSleepError.userCancelled {
            banner = StatusBanner(kind: .info, message: "已取消授权")
        } catch {
            banner = StatusBanner(kind: .error, message: error.localizedDescription)
            passwordlessStatus = await service.checkPasswordlessAuthStatus()
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginHint = nil
        let appService = SMAppService.mainApp

        do {
            if enabled {
                try appService.register()
            } else {
                try appService.unregister()
            }
            refreshLaunchAtLoginState()
            if launchAtLoginNeedsApproval {
                launchAtLoginHint = "请在“系统设置 → 通用 → 登录项”中允许此应用"
            }
        } catch {
            refreshLaunchAtLoginState()
            let bundlePath = Bundle.main.bundleURL.path
            if !bundlePath.hasPrefix("/Applications/") {
                launchAtLoginHint = "需安装到 /Applications 后才能开启登录时启动"
            } else {
                launchAtLoginHint = "登录时启动设置失败：\(error.localizedDescription)"
            }
        }
    }

    private func refreshLaunchAtLoginState() {
        let status = SMAppService.mainApp.status
        switch status {
        case .enabled:
            launchAtLoginEnabled = true
            launchAtLoginNeedsApproval = false
        case .requiresApproval:
            launchAtLoginEnabled = true
            launchAtLoginNeedsApproval = true
        case .notRegistered, .notFound:
            launchAtLoginEnabled = false
            launchAtLoginNeedsApproval = false
        @unknown default:
            launchAtLoginEnabled = false
            launchAtLoginNeedsApproval = false
        }
    }

    private func syncAfterFailure() async {
        if let snapshot = try? await service.fetchPowerStatus() {
            lidSleepState = snapshot.lidSleepState
            powerSummary = snapshot.powerSummary
            lastUpdatedAt = snapshot.updatedAt
        }
        passwordlessStatus = await service.checkPasswordlessAuthStatus()
    }

    private func startObservingSystemWake() {
        wakeTask = Task { [weak self] in
            let notifications = NSWorkspace.shared.notificationCenter.notifications(
                named: NSWorkspace.didWakeNotification
            )
            for await _ in notifications {
                guard !Task.isCancelled else { break }
                await self?.refresh(clearBanner: false)
            }
        }
    }
}
