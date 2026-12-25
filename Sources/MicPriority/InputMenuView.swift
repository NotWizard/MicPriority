import AppKit
import CoreAudio
import MicPriorityCore
import SwiftUI

// Use the back-deployed property wrapper when the SDK also offers a State macro.
private typealias HoverState = SwiftUI.State<Bool>
private typealias DropRankState = SwiftUI.State<Int?>

struct InputMenuView: View {
    static let panelWidth: CGFloat = 344
    private static let moreMenuLabelSpace = NSImage(size: NSSize(width: 48, height: 22))

    @ObservedObject var controller: InputController
    @ObservedObject var updater: AppUpdater
    @Environment(\.colorScheme) private var colorScheme
    @HoverState private var isMoreHovered = false
    @DropRankState private var dropRank: Int? = nil

    private var theme: PopoverTheme { PopoverTheme(colorScheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            topBar
            currentInputCard
            prioritySection
            if !controller.otherInputs.isEmpty {
                otherInputsSection
            } else if controller.snapshotAvailable && controller.snapshot.inputs.isEmpty {
                Text("未检测到输入设备")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .popoverCard(theme)
            }
            footer
        }
        .padding(14)
        .frame(width: Self.panelWidth)
        .onExitCommand { NSApp.keyWindow?.close() }
    }

    private var topBar: some View {
        HStack {
            Text("麦克风优先级").font(.system(size: 13, weight: .semibold))
            Spacer()
            HStack(spacing: 6) {
                Text("自动切换").font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Toggle("自动切换", isOn: Binding(get: { controller.preferences.automaticEnabled },
                                                 set: controller.setAutomatic))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .tint(theme.accentSolid)
                    .disabled(controller.preferences.priorities.isEmpty || controller.configurationBlocked)
                    .accessibilityLabel("自动切换")
                    .fixedSize()
            }
        }
        .padding(.horizontal, 2)
    }

    private var currentInputCard: some View {
        let uid = controller.snapshotAvailable ? controller.snapshot.defaultUID : nil
        let input = uid.flatMap { controller.input($0) }
        let isAvailable = input?.isAvailable == true
        let rank = uid.flatMap { uid in controller.preferences.priorities.firstIndex { $0.uid == uid } }.map { $0 + 1 }

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: deviceSymbolName(for: input, uid: uid ?? ""))
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isAvailable ? Color.white : Color.secondary)
                    .frame(width: 32, height: 32)
                    .background {
                        Circle().fill(isAvailable ? theme.accentSolid : theme.iconNeutralFill)
                            .shadow(color: isAvailable ? .black.opacity(0.18) : .clear, radius: 2, x: 0, y: 1)
                    }
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("当前系统输入").font(.system(size: 10.5, weight: .medium)).foregroundStyle(.secondary)
                    Text(controller.currentName).font(.system(size: 13.5, weight: .semibold)).lineLimit(2)
                        .help(controller.currentName).textSelection(.enabled)
                }
            }
            hairline.padding(.top, 8).padding(.bottom, 7)
            currentStatus(rank: rank)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .popoverCard(theme)
    }

    @ViewBuilder
    private func currentStatus(rank: Int?) -> some View {
        if let issue = controller.issue {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11))
                    .accessibilityHidden(true)
                Text(issue).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                if !controller.snapshotAvailable || !controller.snapshot.monitoringIssues.isEmpty {
                    Spacer(minLength: 0)
                    Button("重新检测", action: controller.refresh).controlSize(.mini).fixedSize()
                }
            }
            .foregroundStyle(Color(nsColor: .systemRed))
        } else if let temporary = controller.temporary {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let minutes = max(1, Int(ceil(temporary.expiresAt.timeIntervalSince(context.date) / 60)))
                HStack(spacing: 6) {
                    statusPill("临时 · 剩 \(minutes) 分", accented: true) {
                        Image(systemName: "clock").font(.system(size: 9.5, weight: .semibold))
                    }
                    Spacer(minLength: 6)
                    // Keep both localized strings at their natural single-line width.
                    statusHint("点击首选恢复自动").fixedSize(horizontal: true, vertical: false)
                }
            }
        } else if controller.isSwitching {
            statusLine(hint: controller.lastReason) {
                statusPill("切换中", accented: true) { ProgressView().controlSize(.mini) }
            }
        } else if !controller.preferences.automaticEnabled {
            statusLine(hint: rank.map { "第 \($0) 优先级" } ?? "手动模式") {
                statusPill("自动切换已暂停", accented: false) { statusDot(Color.secondary) }
            }
        } else if let rank {
            statusLine(hint: "自动托管中") {
                statusPill("第 \(rank) 优先级", accented: true) { statusDot(theme.accentSolid) }
            }
        } else {
            statusLine(hint: controller.lastReason) {
                statusPill(controller.snapshotAvailable ? "其他输入" : "检测中", accented: false) { EmptyView() }
            }
        }
    }

    private func statusLine<Pill: View>(hint: String, @ViewBuilder pill: () -> Pill) -> some View {
        HStack(spacing: 6) {
            pill()
            Spacer(minLength: 6)
            statusHint(hint)
        }
    }

    private func statusHint(_ text: String) -> some View {
        Text(text).font(.system(size: 10.5)).foregroundStyle(.secondary)
            .lineLimit(1).truncationMode(.tail)
    }

    private func statusPill<Icon: View>(_ text: String, accented: Bool, @ViewBuilder icon: () -> Icon) -> some View {
        HStack(spacing: 4) {
            icon().accessibilityHidden(true)
            Text(text).font(.system(size: 10.5, weight: .medium)).monospacedDigit()
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(accented ? theme.accentText : Color.secondary)
        .padding(.horizontal, 8)
        .padding(.vertical, 2.5)
        .background(accented ? theme.accentPillFill : theme.pillNeutralFill, in: Capsule())
    }

    private func statusDot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 5, height: 5)
    }

    private var prioritySection: some View {
        let count = controller.preferences.priorities.count
        return VStack(alignment: .leading, spacing: 6) {
            sectionHeader("优先级",
                          hint: dropRank.map { "松开后排第 \($0) 位" } ?? (count > 1 ? "拖动调整顺序" : nil),
                          highlighted: dropRank != nil)
            if count == 0 {
                Text("将常用麦克风加入列表，内置麦克风建议放在最后兜底。")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .popoverCard(theme)
            } else {
                PriorityTable(controller: controller, dropRank: $dropRank)
                    .frame(height: min(250, CGFloat(count) * PriorityTable.rowHeight))
                    .padding(4)
                    .popoverCard(theme)
            }
        }
    }

    private var otherInputsSection: some View {
        let inputs = controller.otherInputs
        return VStack(alignment: .leading, spacing: 6) {
            sectionHeader("其他输入", hint: "\(inputs.count) 个未排序")
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(inputs) { input in
                        OtherInputRow(controller: controller, input: input)
                    }
                }
            }
            .frame(height: min(184, CGFloat(inputs.count) * 48))
            .padding(4)
            .popoverCard(theme)
        }
    }

    private func sectionHeader(_ title: String, hint: String?, highlighted: Bool = false) -> some View {
        HStack {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let hint {
                Text(hint).font(.system(size: 10.5, weight: highlighted ? .semibold : .regular))
                    .foregroundStyle(highlighted ? AnyShapeStyle(theme.accentText) : AnyShapeStyle(.tertiary))
            }
        }
        .padding(.horizontal, 4)
    }

    private var hairline: some View {
        Rectangle().fill(theme.hairlineDivider).frame(height: 0.5).accessibilityHidden(true)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            hairline
            HStack {
                Toggle("登录时启动", isOn: Binding(get: { controller.loginEnabled }, set: controller.setLoginEnabled))
                    .toggleStyle(CompactCheckToggleStyle())
                Spacer()
                moreMenu
            }
            .padding(.top, 2)
            if updater.isBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text(updater.status).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("取消", action: updater.cancel).controlSize(.mini)
                }
                .padding(.horizontal, 6)
            }
            if controller.loginStatus == .requiresApproval {
                Button("登录启动等待系统批准 · 打开设置", action: controller.openLoginSettings)
                    .buttonStyle(.link).font(.caption)
                    .padding(.horizontal, 6)
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("重新检测输入", action: controller.refresh)
            Button("复制诊断信息", action: controller.copyDiagnostics)
            if controller.configurationBlocked {
                Button("备份并重置配置", action: controller.resetConfiguration)
            }
            Divider()
            Button("检查更新…", action: updater.check).disabled(updater.isBusy)
            Button("使用说明…", action: showHelp)
            Button("关于 MicPriority…", action: BrandArtwork.showAbout)
            Divider()
            Button("退出 MicPriority") { NSApp.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(nsImage: Self.moreMenuLabelSpace)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .controlSize(.mini)
        .fixedSize()
        .overlay {
            // The native menu bridge moves label images to the leading edge.
            HStack(spacing: 4) {
                Text("更多").font(.system(size: 11.5))
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .footerChip(theme, isHovered: isMoreHovered)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityLabel("更多")
        .onHover { isMoreHovered = $0 }
    }

    private func showHelp() {
        let alert = NSAlert()
        alert.icon = BrandArtwork.appIcon
        alert.messageText = "按顺序自动选择麦克风"
        alert.informativeText = "将常用输入加入列表并拖动排序，再打开自动切换。设备离线后保留原位置，恢复稳定后自动切回。\n\n开启自动切换时，点击其他设备可临时使用 \(controller.temporaryMinutes) 分钟；点击最高可用优先级即可结束临时使用；关闭自动切换时只执行一次手动切换。\n\n会议和录音软件需要选择系统默认输入。DJI Mic Mini 系列支持读取发射器连接状态；没有可用发射器时自动使用下一优先级。猛玛（Hollyland/MOMA）接收器会检查发射器是否在线。MiRemoteV 2ch 需要 SayAll 运行且小米遥控器已连接。其他接收器可能只能判断 USB 是否在线。主动静音和长时间安静不会触发切换。"
        alert.addButton(withTitle: "知道了")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

struct PriorityRow: View {
    // Mouse clicks on the grip/rank are inert. The trailing menu handles its own clicks.
    static let selectionInset: CGFloat = 6 + 8 + 7 + 14 + 7
    static let menuInset: CGFloat = 6 + 22 + 7

    @ObservedObject var controller: InputController
    let uid: String
    let index: Int
    var isPreview = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @HoverState private var isHovered = false

    var body: some View {
        let theme = PopoverTheme(colorScheme)
        let device = InputRowPresentation(controller: controller, uid: uid, rank: index + 1)

        HStack(spacing: 7) {
            DragGripIcon()
                .foregroundStyle(.secondary)
                .opacity(isPreview || isHovered ? 0.78 : 0.24)
                .help("拖动调整优先级")
                .accessibilityHidden(true)
            Group {
                if isPreview {
                    // AppKit can cache a drag image while autoscrolling. Only the
                    // live list and header show a destination rank.
                    Image(systemName: "arrow.up.and.down")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accentText)
                } else {
                    Text("\(index + 1)")
                        .font(.system(size: 11, weight: device.isCurrent ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(device.isCurrent ? AnyShapeStyle(theme.accentText) :
                                            device.canSelect ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                }
            }
            .frame(width: 14)
            .accessibilityHidden(true)
            InputSelectionButton(controller: controller, device: device)
            if isPreview {
                Image(systemName: "ellipsis").frame(width: 22, height: 22).foregroundStyle(.secondary)
            } else {
                rowMenu(device.name)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .popoverRow(theme, current: device.isCurrent, hovered: isHovered && device.canSelect)
        .background {
            if isPreview {
                RoundedRectangle(cornerRadius: 8).fill(colorScheme == .dark ? Color(white: 0.21) : .white)
            }
        }
        .overlay {
            if isPreview {
                RoundedRectangle(cornerRadius: 8).strokeBorder(theme.accentSolid.opacity(0.65))
            }
        }
        .padding(.vertical, 1)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: isHovered)
    }

    private func rowMenu(_ name: String) -> some View {
        Menu {
            Button("上移") { controller.move(uid, by: -1) }.disabled(index == 0)
            Button("下移") { controller.move(uid, by: 1) }
                .disabled(index == controller.preferences.priorities.count - 1)
            Divider()
            Button("移出优先级") { controller.remove(uid) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                .frame(width: 22, height: 22)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .controlSize(.mini)
        .frame(width: 22, height: 22)
        .opacity(isHovered ? 0.92 : 0.28)
        .accessibilityLabel("\(name)的排序与移除操作")
        .disabled(controller.configurationBlocked)
    }
}

private struct OtherInputRow: View {
    @ObservedObject var controller: InputController
    let input: AudioInput
    @Environment(\.colorScheme) private var colorScheme
    @HoverState private var isHovered = false
    @HoverState private var isJoinHovered = false

    var body: some View {
        let theme = PopoverTheme(colorScheme)
        let device = InputRowPresentation(controller: controller, uid: input.uid, rank: nil)
        let canJoin = controller.snapshotAvailable && input.canBeDefault == true && !controller.configurationBlocked
        let highlightJoin = canJoin && isJoinHovered

        HStack(spacing: 7) {
            InputSelectionButton(controller: controller, device: device)
            Button { controller.add(input) } label: {
                HStack(spacing: 3) {
                    Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                    Text("加入").font(.system(size: 11, weight: .medium))
                }
                .foregroundStyle(highlightJoin ? theme.accentText : Color.primary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(highlightJoin ? theme.accentPillFill : theme.pillNeutralFill, in: Capsule())
                .overlay { Capsule().strokeBorder(highlightJoin ? theme.accentBorder : theme.cardBorder, lineWidth: 0.5) }
                .contentShape(Capsule())
                .fixedSize()
            }
            .buttonStyle(.plain)
            .disabled(!canJoin)
            .accessibilityLabel("将\(input.name)加入优先级")
            .onHover { isJoinHovered = $0 }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .frame(height: 46)
        .popoverRow(theme, current: device.isCurrent, hovered: isHovered && device.canSelect)
        .onHover { isHovered = $0 }
    }
}

private struct InputRowPresentation {
    let uid: String
    let rank: Int?
    let name: String
    let detail: String
    let symbol: String
    let isCurrent: Bool
    let canSelect: Bool
    let status: DeviceStatus

    @MainActor
    init(controller: InputController, uid: String, rank: Int?) {
        let input = controller.input(uid)
        let state = controller.stateText(uid)
        self.uid = uid
        self.rank = rank
        name = controller.name(uid)
        detail = rank == nil ? input.map { "\(state) · \(controller.transportText($0))" } ?? state : state
        symbol = deviceSymbolName(for: input, uid: uid)
        isCurrent = controller.snapshotAvailable && controller.snapshot.defaultUID == uid
        canSelect = controller.snapshotAvailable && !controller.isSwitching && input?.isAvailable == true && !controller.configurationBlocked
        if controller.snapshotAvailable, let input, input.alive == true {
            // The controller's status includes routing exclusions even when HAL reports a live device.
            status = state == "在线" ? .online : .warning
        } else {
            status = .offline
        }
    }
}

private struct InputSelectionButton: View {
    @ObservedObject var controller: InputController
    let device: InputRowPresentation
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let theme = PopoverTheme(colorScheme)
        Button { controller.select(device.uid) } label: {
            deviceLabel(theme)
                .opacity(device.canSelect ? 1 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!device.canSelect)
        .overlay {
            // Availability and the confirmed route are facts, even when selection is disabled.
            if !device.canSelect {
                deviceLabel(theme).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .help(device.canSelect ? "\(device.name)\n\(device.detail)\n\(selectionHelp)" : "\(device.name)\n\(device.detail)")
        .accessibilityLabel((device.rank.map { "第 \($0) 优先级，" } ?? "") + device.name)
        .accessibilityValue(device.isCurrent ? "\(device.detail)，当前系统输入" : device.detail)
    }

    private func deviceLabel(_ theme: PopoverTheme) -> some View {
        HStack(spacing: 8) {
            Image(systemName: device.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(device.isCurrent ? AnyShapeStyle(theme.accentText) :
                                    device.canSelect ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                .frame(width: 26, height: 26)
                .background(device.isCurrent ? theme.accentPillFill : theme.iconNeutralFill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.name)
                    .font(.system(size: 12.5, weight: device.isCurrent ? .semibold : .medium))
                    .foregroundStyle(device.canSelect ? Color.primary : Color.secondary.opacity(0.65))
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(theme.statusColor(device.status)).frame(width: 5.5, height: 5.5)
                        .accessibilityHidden(true)
                    Text(device.detail).font(.system(size: 10.5)).foregroundStyle(.secondary)
                        .opacity(device.canSelect ? 1 : 0.85).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if device.isCurrent {
                Image(systemName: "checkmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(theme.accentSolid, in: Circle())
                    .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var selectionHelp: String {
        guard controller.preferences.automaticEnabled else { return "点击切换系统输入" }
        return device.uid == controller.preferredAvailableUID
            ? "点击按优先级自动选择" : "点击临时使用 \(controller.temporaryMinutes) 分钟"
    }
}

private struct CompactCheckToggleStyle: ToggleStyle {
    @Environment(\.colorScheme) private var colorScheme
    @HoverState private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        let theme = PopoverTheme(colorScheme)
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(configuration.isOn ? theme.accentSolid : theme.pillNeutralFill)
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(.white)
                        } else {
                            RoundedRectangle(cornerRadius: 4).strokeBorder(Color.secondary.opacity(0.48), lineWidth: 0.5)
                        }
                    }
                    .frame(width: 14, height: 14)
                configuration.label.font(.system(size: 11.5))
            }
            .footerChip(theme, isHovered: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.checkbox)
        }
    }
}

private struct DragGripIcon: View {
    var body: some View {
        VStack(spacing: 2) {
            ForEach(0..<3) { _ in
                HStack(spacing: 2) {
                    Circle().frame(width: 2, height: 2)
                    Circle().frame(width: 2, height: 2)
                }
            }
        }
        .frame(width: 8, height: 12)
    }
}

private func deviceSymbolName(for input: AudioInput?, uid: String) -> String {
    if uid == MiRemoteAvailability.uid { return "waveform" }
    switch input?.transport {
    case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
    case kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate: return "waveform"
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "wave.3.right"
    case kAudioDeviceTransportTypeUSB: return "mic"
    default: return "mic"
    }
}

private enum DeviceStatus {
    case online, warning, offline
}

private struct PopoverTheme {
    private let dark: Bool

    init(_ scheme: ColorScheme) { dark = scheme == .dark }

    let accentSolid = Color(nsColor: .systemBlue)
    var accentText: Color { dark ? Color(red: 0.39, green: 0.71, blue: 1) : Color(red: 0, green: 0.40, blue: 0.84) }
    var accentSoftFill: Color { accentSolid.opacity(dark ? 0.16 : 0.10) }
    var accentSoftHoverFill: Color { accentSolid.opacity(dark ? 0.22 : 0.15) }
    var accentBorder: Color { accentSolid.opacity(dark ? 0.36 : 0.26) }
    var accentPillFill: Color { accentSolid.opacity(dark ? 0.20 : 0.12) }
    var cardFill: Color { .white.opacity(dark ? 0.055 : 0.76) }
    var cardBorder: Color { dark ? .white.opacity(0.085) : .black.opacity(0.075) }
    var rowHoverFill: Color { dark ? .white.opacity(0.075) : .black.opacity(0.05) }
    var hairlineDivider: Color { dark ? .white.opacity(0.08) : .black.opacity(0.07) }
    var iconNeutralFill: Color { dark ? .white.opacity(0.085) : .black.opacity(0.06) }
    var pillNeutralFill: Color { dark ? .white.opacity(0.08) : .black.opacity(0.055) }

    func statusColor(_ status: DeviceStatus) -> Color {
        switch status {
        case .online:
            return dark ? Color(red: 0.20, green: 0.84, blue: 0.29) : Color(red: 0.16, green: 0.80, blue: 0.25)
        case .warning:
            return dark ? Color(red: 1, green: 0.84, blue: 0.04) : Color(red: 0.85, green: 0.47, blue: 0.02)
        case .offline:
            return dark ? .white.opacity(0.26) : .black.opacity(0.22)
        }
    }
}

private extension View {
    func popoverCard(_ theme: PopoverTheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return background(theme.cardFill, in: shape)
            .overlay { shape.strokeBorder(theme.cardBorder, lineWidth: 0.5).allowsHitTesting(false) }
    }

    func popoverRow(_ theme: PopoverTheme, current: Bool, hovered: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        let fill = current ? (hovered ? theme.accentSoftHoverFill : theme.accentSoftFill) : (hovered ? theme.rowHoverFill : .clear)
        return background(fill, in: shape)
            .overlay { shape.strokeBorder(current ? theme.accentBorder : .clear, lineWidth: 0.5).allowsHitTesting(false) }
            .contentShape(Rectangle())
    }

    func footerChip(_ theme: PopoverTheme, isHovered: Bool) -> some View {
        padding(.horizontal, 6).padding(.vertical, 4)
            .background(isHovered ? theme.rowHoverFill : .clear, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
    }
}
