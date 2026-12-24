import AppKit
import LidSleepCore
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var store: LidSleepStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerSection
            primaryActionButton

            if let banner = store.banner {
                bannerView(banner)
            }

            Divider()
            passwordlessAuthSection

            Divider()
            powerSummarySection

            Divider()
            launchAtLoginSection

            Divider()
            footerSection
        }
        .padding(14)
        .frame(width: 296)
        .task {
            await store.handlePopoverOpen()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task {
                await store.handlePopoverOpen()
            }
        }
    }

    private var headerSection: some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(statusAccentColor.opacity(0.16))
                    .frame(width: 36, height: 36)
                Image(systemName: store.menuBarSymbolName)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(statusAccentColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusAccentColor)
                        .frame(width: 7, height: 7)
                    Text(store.statusTitle)
                        .font(.headline)
                        .lineLimit(1)
                }
                Text(store.statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 0)
        }
    }

    private var primaryActionButton: some View {
        Button {
            Task {
                await store.performPrimaryAction()
            }
        } label: {
            HStack(spacing: 8) {
                if store.isApplying {
                    ProgressView()
                        .controlSize(.small)
                    Text(store.busyMessage ?? "正在处理…")
                } else {
                    Image(systemName: primaryActionIconName)
                    Text(store.primaryActionTitle)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(primaryActionTint)
        .controlSize(.large)
        .disabled(store.isApplying)
    }

    private func bannerView(_ banner: StatusBanner) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: bannerIconName(for: banner.kind))
                .font(.caption)
                .foregroundStyle(bannerColor(for: banner.kind))
                .padding(.top, 2)

            Text(banner.message)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button {
                store.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("关闭提示")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(bannerColor(for: banner.kind).opacity(0.11))
        )
    }

    private var passwordlessAuthSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if store.passwordlessStatus.isConfigured {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                    Text("已开启免重复授权")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if store.passwordlessStatus.sudoersFileExists {
                        Button("移除免密授权") {
                            Task {
                                await store.removePasswordlessAuth()
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .disabled(store.isApplying)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.shield")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                        Text("未开启免重复授权")
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        if store.passwordlessStatus.sudoersFileExists {
                            Button("移除免密授权") {
                                Task {
                                    await store.removePasswordlessAuth()
                                }
                            }
                            .buttonStyle(.plain)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .disabled(store.isApplying)
                        }
                    }

                    Text("仅授权当前用户免密执行 pmset disablesleep 0/1，无常驻后台进程。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        Task {
                            await store.installPasswordlessAuth()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                            Text("授权一次，后续免密切换")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(store.isApplying)
                }
                .padding(10)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.secondary.opacity(0.08))
                )
            }
        }
    }

    private var powerSummarySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("系统自动睡眠设置")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let updatedAt = store.lastUpdatedAt {
                    Text(updatedAt, format: .dateTime.hour().minute().second())
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }

            powerRow(
                icon: "bolt.fill",
                label: "插电自动睡眠",
                value: store.powerSummary.acDisplayText
            )
            powerRow(
                icon: "battery.100",
                label: "电池自动睡眠",
                value: store.powerSummary.batteryDisplayText
            )
        }
    }

    private func powerRow(icon: String, label: String, value: String) -> some View {
        HStack {
            Label(label, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.medium))
                .monospacedDigit()
        }
    }

    private var launchAtLoginSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(
                "登录时启动",
                isOn: Binding(
                    get: { store.launchAtLoginEnabled },
                    set: { store.setLaunchAtLogin($0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.subheadline)
            .disabled(store.isApplying)

            if let hint = store.launchAtLoginHint {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if store.launchAtLoginNeedsApproval {
                Text("请在“系统设置 → 通用 → 登录项”中允许此应用")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footerSection: some View {
        HStack {
            Button {
                Task {
                    await store.refresh(clearBanner: true)
                }
            } label: {
                HStack(spacing: 5) {
                    if store.isRefreshing {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text("刷新")
                }
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(store.isBusy)

            Spacer()

            Button("退出") {
                NSApp.terminate(nil)
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .keyboardShortcut("q", modifiers: .command)
        }
    }

    private var statusAccentColor: Color {
        switch store.lidSleepState {
        case .mode(.preventSleep):
            return .orange
        case .mode(.normal):
            return .accentColor
        case .unknown:
            return .secondary
        }
    }

    private var primaryActionIconName: String {
        switch store.lidSleepState {
        case .mode(.preventSleep):
            return "moon.zzz"
        case .mode(.normal):
            return "cup.and.saucer.fill"
        case .unknown:
            return "arrow.clockwise"
        }
    }

    private var primaryActionTint: Color {
        switch store.lidSleepState {
        case .mode(.preventSleep):
            return .secondary
        case .mode(.normal):
            return .accentColor
        case .unknown:
            return .accentColor
        }
    }

    private func bannerIconName(for kind: StatusBanner.Kind) -> String {
        switch kind {
        case .info:
            return "info.circle.fill"
        case .success:
            return "checkmark.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    private func bannerColor(for kind: StatusBanner.Kind) -> Color {
        switch kind {
        case .info:
            return .accentColor
        case .success:
            return .green
        case .error:
            return .red
        }
    }
}
