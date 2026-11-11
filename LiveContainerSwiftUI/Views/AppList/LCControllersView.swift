//
//  LCControllersView.swift
//  LiveContainerSwiftUI
//
//  手柄页：复刻 NX2Apple 壳 ControllersView 的结构、视觉与文案（主页手柄胶囊点开，
//  sheet 呈现）。组成：页题 + 关闭钮、已连接手柄卡（玩家号 / 名称 / 电量片）、
//  空状态卡、「按钮」分组（按键测试入口 → 实时按键测试）、「在手柄上」分工说明区。
//  未搬入的部分及原因见 PR #5 报告：按键映射（壳侧映射表由客体引擎消费，LC 宿主
//  没有对应落点；用户已拍板不做）。
//  手柄控制宿主界面的分工（与 NX2 壳同口径，输入层在 LCGameHomeView 的
//  LCGamepadNavHandler）：十字键 / 左摇杆移动、A 开始游戏、B 返回、X 游戏
//  设置、Y 手柄页。本页打开时 handler 切 panel 模式只路由 B：先经
//  LCControllerPanelBackBridge 问本页（测试子页开着先退回列表），再关本页。
//

import SwiftUI
import GameController

/// 手柄页的 B 键返回桥（主页 LCGameHomeView 持有并注入）：主页的手柄
/// 输入层在手柄页打开时切 panel 模式，B 先问本桥——手柄页注册的动作
/// 消费了（测试子页开着 → 退回手柄列表）就不再关页；没人消费，主页
/// 才关掉手柄页。本页已在手柄页内，Y 不经本桥、恒空操作。
final class LCControllerPanelBackBridge: ObservableObject {
    /// 返回 true = 本页已消费这次 B（调用方不要再关页）
    var backAction: (() -> Bool)?
}

struct LCControllersView: View {
    @ObservedObject var monitor: LCControllerMonitor
    /// 横屏侧面板呈现时的关闭回调（Phase 14，主页注入）：面板不是系统
    /// 呈现，dismiss 环境无效，关闭走此回调；nil = sheet 呈现，用
    /// dismiss 关闭，与原来一致。
    var onClose: (() -> Void)? = nil
    /// B 键返回桥（主页注入，见类注释）；nil 时 B 在本页无手柄落点，
    /// 与此前一致（关闭只走触控）。
    var backBridge: LCControllerPanelBackBridge? = nil
    @Environment(\.dismiss) private var dismiss
    /// 当前是否 floating 侧面板形态（宿主按当前形态现置）：整屏
    /// 形态下本页要自己垫顶部安全区（见 body 的 topContentPad），
    /// 面板形态恒不垫（面板贴右全高、顶部即其物理顶）
    @Environment(\.lcInSidePanel) private var inSidePanel
    @State private var showTest = false
    /// 电量订阅（LCBatteryObserver）：GCDeviceBattery 支持 KVO（苹果
    /// WWDC20 10614 给的机制），batteryLevel 一变就 bump revision 重读；
    /// 30 秒定时器保留作兜底（个别设备不发 KVO、充电等状态变化也不
    /// 一定伴随 level 变化），并周期性重对齐订阅集合。
    @StateObject private var batteryObserver = LCBatteryObserver()
    @State private var batteryTick = 0

    // NX 壳 ShellPalette 原值；自适应轮改动态色：深色变体与原值逐字
    // 一致，浅色变体与设置页 LCNXColor 同口径（页底 0.96 灰白、卡面
    // 白、奶油金棕、发丝线黑 0.08）。状态色两模式共用、不翻。
    private static let background = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.055, green: 0.055, blue: 0.06, alpha: 1)
            : UIColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1)
    })
    private static let surface = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.10, green: 0.10, blue: 0.11, alpha: 1)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    })
    private static let cream = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.94, blue: 0.84, alpha: 1)
            : UIColor(red: 0.66, green: 0.47, blue: 0.16, alpha: 1)
    })
    private static let ready = Color(red: 0.25, green: 0.84, blue: 0.47)
    private static let attention = Color(red: 1, green: 0.78, blue: 0.24)
    private static let hairline = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.08)
    })

    private struct RowInfo: Identifiable {
        let id: ObjectIdentifier
        let name: String
        let player: Int
        let batteryPercent: Int?
        let charging: Bool
    }

    private var rows: [RowInfo] {
        _ = batteryTick
        _ = batteryObserver.revision
        return monitor.controllers.enumerated().map { index, controller in
            let battery = Self.battery(of: controller)
            return RowInfo(
                id: ObjectIdentifier(controller),
                name: controller.vendorName ?? "lc.controllers.defaultName".loc,
                player: index + 1,
                batteryPercent: battery.percent,
                charging: battery.charging
            )
        }
    }

    /// 电量读法：state 为 unknown 视为不报告电量；state 已报但 level
    /// 仍为 0 同样视为未报告——苹果文档明示 batteryLevel 默认值就是
    /// 0.0（框架尚未从设备拿到真实电量报告时的占位），旧读法只查
    /// state、把这个占位 0 当真电量渲染成「0%」（还带低电量琥珀色），
    /// Joy-Con 类手柄经 GameController 的 level 长期停在默认值上，
    /// 于是恒显 0%。真实 0% 时手柄已断电断开、不会出现在列表里，
    /// 这一档不会误伤真没电。其余按比例取整（钳到 0–100）。
    /// charging 是 state 能确定的事实，level 未报告时也照实回传。
    private static func battery(of controller: GCController) -> (percent: Int?, charging: Bool) {
        if #available(iOS 17.0, *) {
            guard let battery = controller.battery, battery.batteryState != .unknown else {
                return (nil, false)
            }
            let charging = battery.batteryState == .charging
            guard battery.batteryLevel > 0 else {
                return (nil, charging)
            }
            let percent = Int((min(1, battery.batteryLevel) * 100).rounded())
            return (percent, charging)
        }
        return (nil, false)
    }

    /// 整屏形态的内容顶垫（Phase 26）：页面背景画满到物理顶、内容
    /// （标题行 / X / 按键测试子页的返回钮）在背景内侧下移一个窗
    /// 口顶部安全区，避开灵动岛。Phase 24 曾由宿主在内容外侧垫
    /// （连宿主页底色带与圆角线一起），Phase 26 改由页面自垫：
    /// 垫加在根 Group 上、背景修饰之前——背景按垫后的帧再
    /// ignoresSafeArea 画满整帧，顶部那条是页面自己的底色而非宿
    /// 主的。面板形态（inSidePanel）恒 0，现行面板内排布逐点不
    /// 变；数值取窗口真值、逐次求值现读，旋转后即为新方向的值。
    private var topContentPad: CGFloat {
        inSidePanel ? 0 : LCSidePanelSpec.windowTopSafeInset
    }

    var body: some View {
        Group {
            if showTest {
                LCControllerTestView(onBack: { showTest = false })
            } else {
                listPage
            }
        }
        .padding(.top, topContentPad)
        .background(Self.background.ignoresSafeArea())
        .foregroundStyle(.primary)
        .onAppear {
            // B 键返回桥注册：测试子页开着时 B 先退回本页列表（消费），
            // 列表态不消费、由主页关页。注销随页消失，避免主页拿着
            // 已失效页面的动作。
            let showTestBinding = $showTest
            backBridge?.backAction = {
                if showTestBinding.wrappedValue {
                    showTestBinding.wrappedValue = false
                    return true
                }
                return false
            }
        }
        .onDisappear {
            backBridge?.backAction = nil
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            batteryTick += 1
            batteryObserver.sync()
        }
    }

    // MARK: 列表页（NX ControllersView 本体）

    private var listPage: some View {
        // 横屏定宽与游戏设置页同一层：LCSettingsColumn 把 ScrollView 本体
        // 定宽 640 并居中（PR #10 在内容 VStack 上加 maxWidth、且外层照抄了
        // NX 的 .leading 对齐，真机列宽 ≈668pt 还靠左贴边、右侧留死黑；
        // 视口层定宽后列居中、宽度精确——见 LCSettingsColumn.swift）。
        LCSettingsColumn { _ in
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                HStack(alignment: .center) {
                    Text("lc.controllers.title".loc)
                        .font(.system(size: 26, weight: .heavy))
                        .tracking(-0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: 8)
                    Button {
                        if let onClose {
                            onClose()
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .modifier { content in
                                if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                                    content.glassEffect(.regular.interactive(), in: .circle)
                                } else {
                                    content.background(Color.primary.opacity(0.08), in: Circle())
                                }
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("lc.controllers.closeA11y".loc)
                }
                if rows.isEmpty {
                    emptyCard
                } else {
                    controllerCard
                }
                buttonsSection
                onControllerSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .lcHideScrollIndicators()
        }
    }

    private var emptyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(Self.cream)
                .padding(.bottom, 4)
            Text("lc.controllers.noneConnected".loc)
                .font(.system(size: 19, weight: .bold))
            Text("lc.controllers.noneConnectedDesc".loc)
                .font(.system(size: 14.5))
                .foregroundStyle(.primary.opacity(0.6))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(Self.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Self.hairline))
    }

    private var controllerCard: some View {
        VStack(spacing: 0) {
            ForEach(rows) { row in
                controllerRow(row)
                if row.id != rows.last?.id {
                    Rectangle()
                        .fill(Self.hairline)
                        .frame(height: 1)
                        .padding(.leading, 64)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Self.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Self.hairline))
    }

    private func controllerRow(_ row: RowInfo) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 20))
                .frame(width: 48, height: 48)
                .background(.primary.opacity(0.07), in: Circle())
                .foregroundStyle(.primary.opacity(0.9))
            VStack(alignment: .leading, spacing: 4) {
                Text("lc.controllers.playerN %lld".localizeWithFormat(row.player))
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(Self.cream.opacity(0.8))
                Text(row.name)
                    .font(.system(size: 16, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            batteryChip(row)
        }
        .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
    }

    /// 电量片（NX BatteryChip）：描边电池形 + 百分比，低电量琥珀、充电绿
    private func batteryChip(_ row: RowInfo) -> some View {
        let low = (row.batteryPercent ?? 100) < 20 && !row.charging
        let tint: Color = low ? Self.attention : row.charging ? Self.ready : .primary.opacity(0.75)
        return HStack(spacing: 7) {
            if let percent = row.batteryPercent {
                batteryShape(fraction: Double(percent) / 100)
                    .foregroundStyle(tint)
                Text("\(percent)%")
                    .monospacedDigit()
                if row.charging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 10))
                        .accessibilityLabel("lc.controllers.charging".loc)
                }
            } else if row.charging {
                // 百分比没拿到就不编数字；但「在充电」是 state 能确定
                // 的事实，照实显示（与有百分比时的闪电标同语义）
                Image(systemName: "bolt.fill")
                    .font(.system(size: 10))
                Text("lc.controllers.charging".loc)
            } else {
                Text("lc.controllers.noBatteryInfo".loc)
            }
        }
        .lineLimit(1)
        .fixedSize()
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(row.batteryPercent == nil && !row.charging ? .primary.opacity(0.45) : tint)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(.primary.opacity(0.06), in: Capsule())
    }

    private func batteryShape(fraction: Double) -> some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(lineWidth: 1.2)
                    .opacity(0.7)
                RoundedRectangle(cornerRadius: 1.5)
                    .padding(2.5)
                    .frame(width: max(7, 22 * min(1, max(0, fraction))))
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1)
                .frame(width: 1.5, height: 4)
                .opacity(0.7)
        }
    }

    // MARK: 「按钮」分组（NX 同名分组：映射行依赖客体引擎、未搬；只留按键测试）

    private var buttonsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("lc.controllers.buttonsSection".loc)
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(.primary.opacity(0.55))
            Button {
                showTest = true
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("lc.controllers.buttonTest".loc)
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text("lc.controllers.buttonTestDesc".loc)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.55))
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.4))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .modifier { content in
                    if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                        content
                            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        content
                            .background(Self.surface, in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Self.hairline))
                            .contentShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: 「在手柄上」分工说明（NX ControllersView 同名区，写落地后的真实分工）

    /// 行集与 LCGamepadNavHandler 的实际路由逐项一致：移动（十字键与
    /// 左摇杆同义，只列十字键字形）、A 开始聚焦游戏、B 返回（子页退
    /// 一层 / 关弹层）、X 聚焦游戏的设置页、Y 手柄页（本页内为空操作，
    /// 行描述的是库界面的动作，与 NX 本页同款呈现）。
    private var onControllerSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("lc.controllers.onController".loc)
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(1.6)
                .foregroundStyle(.primary.opacity(0.55))
            VStack(alignment: .leading, spacing: 15) {
                hintRow {
                    Image(systemName: "dpad")
                        .font(.system(size: 15))
                        .frame(width: 30, height: 30)
                } label: {
                    Text("lc.controllers.hintMove".loc)
                }
                hintRow {
                    keyChip("A")
                } label: {
                    Text("lc.controllers.hintStart".loc)
                }
                hintRow {
                    keyChip("B")
                } label: {
                    Text("lc.controllers.hintBack".loc)
                }
                hintRow {
                    keyChip("X")
                } label: {
                    Text("lc.gameHome.gameSettings".loc)
                }
                hintRow {
                    keyChip("Y")
                } label: {
                    Text("lc.controllers.title".loc)
                }
            }
        }
    }

    private func hintRow<Glyph: View, Label: View>(@ViewBuilder glyph: () -> Glyph, @ViewBuilder label: () -> Label) -> some View {
        HStack(spacing: 14) {
            glyph()
                .foregroundStyle(.primary.opacity(0.75))
            label()
                .font(.system(size: 14.5))
                .foregroundStyle(.primary.opacity(0.85))
        }
    }

    /// 字母键字形片（NX 同款：圆角方片 + 描边 + 字母）
    private func keyChip(_ letter: String) -> some View {
        Text(letter)
            .font(.system(size: 12.5, weight: .bold))
            .frame(width: 30, height: 30)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.3), lineWidth: 1.2))
    }
}

// MARK: - 手柄电量观察（KVO 订阅 GCDeviceBattery.batteryLevel）

/// 订阅每个已连接手柄的 batteryLevel：苹果在 WWDC20 10614 明确给了
/// KVO 这条路——level 一变就 bump revision 让手柄页重读，取代旧的
/// 「只靠进页面快照 + 定时器重读」。手柄集合变化（连接/断开通知）
/// 与页面定时器都会触发 sync() 重新对齐订阅：新到手柄补订、
/// 断开的手柄退订、battery 对象晚到也能补上。只订阅 level；
/// charging 等 state 变化由页面 30 秒定时器兜底重读。
private final class LCBatteryObserver: ObservableObject {
    @Published private(set) var revision = 0

    private var observations: [ObjectIdentifier: NSKeyValueObservation] = [:]
    private var centerObservers: [NSObjectProtocol] = []

    init() {
        let center = NotificationCenter.default
        centerObservers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            self?.sync()
        })
        centerObservers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            self?.sync()
        })
        sync()
    }

    deinit {
        centerObservers.forEach { NotificationCenter.default.removeObserver($0) }
        observations.values.forEach { $0.invalidate() }
    }

    /// 与当前已连接手柄的 battery 对象对齐订阅（幂等）
    func sync() {
        guard #available(iOS 17.0, *) else { return }
        var live = Set<ObjectIdentifier>()
        for controller in GCController.controllers() {
            guard let battery = controller.battery else { continue }
            let id = ObjectIdentifier(battery)
            live.insert(id)
            if observations[id] == nil {
                observations[id] = battery.observe(\.batteryLevel, options: [.new]) { [weak self] _, _ in
                    DispatchQueue.main.async {
                        self?.revision += 1
                    }
                }
            }
        }
        for id in Array(observations.keys) where !live.contains(id) {
            observations[id]?.invalidate()
            observations[id] = nil
        }
    }
}

// MARK: - 按键测试（NX ButtonTestView 的行为复刻：按键亮起、摇杆移动、扳机填充）

/// 按键测试的一帧快照（测试页轮询填充、Pro 演示图只读呈现）。摇杆
/// 偏移已按屏幕方向存（refresh 里对轴值取过反），图里直接用。
private struct LCControllerTestSnapshot {
    var name: String = ""
    var a = false, b = false, x = false, y = false
    var up = false, down = false, left = false, right = false
    var l1 = false, r1 = false
    var l2: Float = 0, r2: Float = 0
    var menu = false, options = false, home = false
    var l3 = false, r3 = false
    var ls = CGPoint.zero, rs = CGPoint.zero
}

private struct LCControllerTestView: View {
    let onBack: () -> Void

    @State private var snapshot: LCControllerTestSnapshot?
    private let tick = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    private static let card = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 0.075, green: 0.075, blue: 0.082, alpha: 1)
            : UIColor(red: 1, green: 1, blue: 1, alpha: 1)
    })
    private static let cream = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.94, blue: 0.84, alpha: 1)
            : UIColor(red: 0.66, green: 0.47, blue: 0.16, alpha: 1)
    })
    private static let hairline = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.08)
            : UIColor.black.withAlphaComponent(0.08)
    })

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("lc.controllers.buttonTest".loc)
                            .font(.system(size: 20, weight: .bold))
                            .lineLimit(1)
                        Text(headerName)
                            .font(.system(size: 13))
                            .foregroundStyle(.primary.opacity(0.5))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 14, weight: .semibold))
                            .frame(width: 44, height: 44)
                            .modifier { content in
                                if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                                    content.glassEffect(.regular.interactive(), in: .circle)
                                } else {
                                    content.background(.primary.opacity(0.08), in: Circle())
                                }
                            }
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("lc.controllers.backA11y".loc)
                }
                .padding(.horizontal, 20)
                .padding(.top, 14)
                .padding(.bottom, 8)
                Rectangle()
                    .fill(Self.hairline)
                    .frame(height: 1)
                diagram
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                    .padding(.bottom, 10)
                Text(pressedText)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(Self.cream)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                Text("lc.controllers.testHint".loc)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary.opacity(0.6))
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 18)
                    .padding(.top, 4)
            }
            .frame(maxWidth: 620)
            .modifier { content in
                if #available(iOS 26.0, *), SharedModel.isLiquidGlassEnabled {
                    // 测试页主卡换玻璃面（描边保留，压在页面底色上仍有边界）
                    content
                        .glassEffect(.regular, in: .rect(cornerRadius: 26))
                        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.primary.opacity(0.10)))
                } else {
                    content
                        .background(Self.card, in: RoundedRectangle(cornerRadius: 26))
                        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.primary.opacity(0.10)))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .lcHideScrollIndicators()
        .onReceive(tick) { _ in
            refresh()
        }
        .onAppear {
            refresh()
        }
    }

    private var headerName: String {
        if let name = snapshot?.name, !name.isEmpty {
            return name
        }
        return "lc.controllers.pressAnyButton".loc
    }

    // MARK: 演示图（Switch Pro 整机轮廓，见 LCProControllerDiagram）

    private var diagram: some View {
        LCProControllerDiagram(snapshot: snapshot ?? LCControllerTestSnapshot())
            .aspectRatio(LCProControllerDiagram.design.width / LCProControllerDiagram.design.height, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("lc.controllers.title".loc)
            .accessibilityValue(pressedText)
    }

    // MARK: 快照读取（第一个已连接手柄；扩展手柄优先，微型手柄取其子集）

    private var pressedText: String {
        guard let s = snapshot else {
            return "lc.controllers.nothingPressed".loc
        }
        var names: [String] = []
        if s.y { names.append("Y") }
        if s.x { names.append("X") }
        if s.b { names.append("B") }
        if s.a { names.append("A") }
        if s.up { names.append("lc.controllers.dpadUp".loc) }
        if s.down { names.append("lc.controllers.dpadDown".loc) }
        if s.left { names.append("lc.controllers.dpadLeft".loc) }
        if s.right { names.append("lc.controllers.dpadRight".loc) }
        if s.l1 { names.append("L") }
        if s.r1 { names.append("R") }
        if s.l2 > 0.02 { names.append("ZL") }
        if s.r2 > 0.02 { names.append("ZR") }
        if s.l3 { names.append("lc.controllers.leftStickPress".loc) }
        if s.r3 { names.append("lc.controllers.rightStickPress".loc) }
        if hypot(s.ls.x, s.ls.y) > 0.35 { names.append("lc.controllers.leftStick".loc) }
        if hypot(s.rs.x, s.rs.y) > 0.35 { names.append("lc.controllers.rightStick".loc) }
        if s.menu { names.append("lc.controllers.menu".loc) }
        if s.options { names.append("lc.controllers.options".loc) }
        if s.home { names.append("lc.controllers.home".loc) }
        return names.isEmpty ? "lc.controllers.nothingPressed".loc : names.joined(separator: " + ")
    }

    private func refresh() {
        guard let controller = GCController.controllers().first else {
            snapshot = nil
            return
        }
        var s = LCControllerTestSnapshot()
        s.name = controller.vendorName ?? ""
        if let pad = controller.extendedGamepad {
            s.a = pad.buttonA.isPressed
            s.b = pad.buttonB.isPressed
            s.x = pad.buttonX.isPressed
            s.y = pad.buttonY.isPressed
            s.up = pad.dpad.up.isPressed
            s.down = pad.dpad.down.isPressed
            s.left = pad.dpad.left.isPressed
            s.right = pad.dpad.right.isPressed
            s.l1 = pad.leftShoulder.isPressed
            s.r1 = pad.rightShoulder.isPressed
            s.l2 = pad.leftTrigger.value
            s.r2 = pad.rightTrigger.value
            s.menu = pad.buttonMenu.isPressed
            s.options = pad.buttonOptions?.isPressed ?? false
            s.home = pad.buttonHome?.isPressed ?? false
            s.l3 = pad.leftThumbstickButton?.isPressed ?? false
            s.r3 = pad.rightThumbstickButton?.isPressed ?? false
            s.ls = CGPoint(x: CGFloat(pad.leftThumbstick.xAxis.value), y: CGFloat(-pad.leftThumbstick.yAxis.value))
            s.rs = CGPoint(x: CGFloat(pad.rightThumbstick.xAxis.value), y: CGFloat(-pad.rightThumbstick.yAxis.value))
        } else if let micro = controller.microGamepad {
            s.a = micro.buttonA.isPressed
            s.x = micro.buttonX.isPressed
            s.menu = micro.buttonMenu.isPressed
            s.up = micro.dpad.up.isPressed
            s.down = micro.dpad.down.isPressed
            s.left = micro.dpad.left.isPressed
            s.right = micro.dpad.right.isPressed
        } else {
            snapshot = nil
            return
        }
        snapshot = s
    }
}

// MARK: - Switch Pro 手柄图（按键测试演示图）

/// Switch Pro 手柄整机轮廓，代码绘制、无图片资源（分件着色才能逐键
/// 点亮）。结构与层次复刻 NX2 ButtonTestView 的 XboxControllerDiagram：
/// 320×220 设计空间 + place 定位、肩键脊线描边成形、扳机填充沿自身
/// 轴切分、路径按比例缩放（ProDesignShape）。与 NX 图的两处实现差异
/// （部署目标 15）：扳机填充不用 Path 布尔运算，改为桨形在本机框内
/// 以遮罩切分填充；桨形不用 UnevenRoundedRectangle，改手工弧线路径
/// （ProPaddleShape，上下圆角不同）。
/// 版式逐项按 Pro 实机：ABXY 任天堂菱形（X 上 / Y 左 / A 右 / B 下）；
/// 肩键两层——外侧 ZL/ZR 桨、内侧 L/R 脊片；中排左→右为截图键、−、+、
/// HOME；一体十字键在左摇杆下方偏内；双摇杆 Pro 偏置（左摇杆左上、
/// 右摇杆在 ABXY 下方偏左下），帽内偏移点跟快照轴值（快照已按屏幕
/// 方向存，y 直接用）。
/// 截图键只绘制不点亮：iOS GameController 没有公开的截图键读数，
/// NX 图里的对应位（View 键）在 GC 快照里同样没有来源，不编假信号。
private struct LCProControllerDiagram: View {
    let snapshot: LCControllerTestSnapshot
    static let design = CGSize(width: 320, height: 220)

    private static let cream = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.94, blue: 0.84, alpha: 1)
            : UIColor(red: 0.66, green: 0.47, blue: 0.16, alpha: 1)
    })
    /// 机身恒深色剪影（黑 Pro 本色），深浅卡面都成立；描边白色低透
    /// 只在深色卡面上起分界作用，浅色卡靠剪影自身对比。
    private static let bodyFill = Color(red: 0.11, green: 0.11, blue: 0.12)
    private static let shoulderIdle = Color(red: 0.17, green: 0.17, blue: 0.18)
    private static let neutral = Color(white: 0.82)

    var body: some View {
        GeometryReader { geometry in
            let s = min(geometry.size.width / Self.design.width, geometry.size.height / Self.design.height)
            ZStack(alignment: .topLeading) {
                drawing(s: s)
            }
            .frame(width: Self.design.width * s, height: Self.design.height * s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private func drawing(s: CGFloat) -> some View {
        // 后→前：扳机桨（机身后）、机身、肩键脊片（压机身边）、其余件
        trigger(isRight: false, value: snapshot.l2, s: s)
        trigger(isRight: true, value: snapshot.r2, s: s)
        LCProControllerBody()
            .fill(Self.bodyFill)
            .overlay(LCProControllerBody().stroke(Color.white.opacity(0.35), lineWidth: max(1, 1.6 * s)))
            .frame(width: Self.design.width * s, height: Self.design.height * s)
        bumper(isRight: false, pressed: snapshot.l1, s: s)
        bumper(isRight: true, pressed: snapshot.r1, s: s)
        stick(at: CGPoint(x: 84, y: 94), offset: snapshot.ls, pressed: snapshot.l3, s: s)
        stick(at: CGPoint(x: 196, y: 142), offset: snapshot.rs, pressed: snapshot.r3, s: s)
        dpad(center: CGPoint(x: 118, y: 140), s: s)
        captureButton(at: CGPoint(x: 122, y: 88), s: s)
        smallButton(symbol: "minus", pressed: snapshot.options, at: CGPoint(x: 148, y: 88), s: s)
        smallButton(symbol: "plus", pressed: snapshot.menu, at: CGPoint(x: 178, y: 88), s: s)
        homeButton(at: CGPoint(x: 202, y: 88), s: s)
        face(label: "X", pressed: snapshot.x, at: CGPoint(x: 244, y: 64), s: s)
        face(label: "Y", pressed: snapshot.y, at: CGPoint(x: 222, y: 86), s: s)
        face(label: "A", pressed: snapshot.a, at: CGPoint(x: 266, y: 86), s: s)
        face(label: "B", pressed: snapshot.b, at: CGPoint(x: 244, y: 108), s: s)
    }

    private func place(_ view: some View, center: CGPoint, size: CGSize, s: CGFloat) -> some View {
        view.frame(width: size.width * s, height: size.height * s)
            .position(x: center.x * s, y: center.y * s)
    }

    // MARK: 肩键几何（ZL/ZR 桨与 L/R 脊片的唯一数据源，NX 同路）

    private static let bumperStart = CGPoint(x: 42, y: 56)
    private static let bumperControl = CGPoint(x: 60, y: 35)
    private static let bumperEnd = CGPoint(x: 117, y: 41)
    private static let bumperThickness: CGFloat = 13
    private static let triggerCenter = CGPoint(x: 64, y: 14)
    private static let triggerSize = CGSize(width: 36, height: 22)
    /// 桨的外倾角（度）：左 −10、右 +10，文字随桨同转
    private static func triggerTilt(isRight: Bool) -> CGFloat { isRight ? 10 : -10 }

    private static func mirrored(_ p: CGPoint, _ right: Bool) -> CGPoint {
        right ? CGPoint(x: design.width - p.x, y: p.y) : p
    }

    /// L/R 脊片轮廓：沿机身上缘的脊线描边成形，grow 为外扩量（本图
    /// 只用 0，保留与 NX 同签名便于对照）
    private static func bumperPath(isRight: Bool, grow: CGFloat = 0) -> Path {
        var spine = Path()
        spine.move(to: mirrored(bumperStart, isRight))
        spine.addQuadCurve(to: mirrored(bumperEnd, isRight), control: mirrored(bumperControl, isRight))
        return spine.strokedPath(StrokeStyle(lineWidth: bumperThickness + 2 * grow, lineCap: .round))
    }

    /// 肩键名的位置与转角：桨名在桨心随桨转；脊片名在脊线 t=0.55 处
    /// 随其斜率转（NX 同式）
    private static func shoulderLabel(isTrigger: Bool, isRight: Bool) -> (point: CGPoint, angle: CGFloat) {
        if isTrigger {
            return (mirrored(triggerCenter, isRight), triggerTilt(isRight: isRight))
        }
        let t: CGFloat = 0.55
        let a = bumperStart, c = bumperControl, b = bumperEnd
        let p = CGPoint(x: (1 - t) * (1 - t) * a.x + 2 * t * (1 - t) * c.x + t * t * b.x,
                        y: (1 - t) * (1 - t) * a.y + 2 * t * (1 - t) * c.y + t * t * b.y)
        let dx = 2 * (1 - t) * (c.x - a.x) + 2 * t * (b.x - c.x)
        let dy = 2 * (1 - t) * (c.y - a.y) + 2 * t * (b.y - c.y)
        let angle = atan2(dy, dx) * 180 / .pi
        return (mirrored(p, isRight), isRight ? -angle : angle)
    }

    // MARK: 件

    /// ZL/ZR 桨：填充从桨底沿桨轴按模拟值涨（快照只有模拟值、无数字
    /// 态，填充直接跟值，与 NX 的值驱动一致）。桨在本机框内组装
    /// （底填 / 已拉部分 / 名的双色切分都用遮罩按高度切），再整体
    /// 外倾 + 就位——切分线随桨同倾、与桨轮廓严丝合缝。
    private func trigger(isRight: Bool, value: Float, s: CGFloat) -> some View {
        let level = Double(min(1, max(0, value)))
        let on = level > 0.05
        let w = Self.triggerSize.width * s, h = Self.triggerSize.height * s
        let name = isRight ? "ZR" : "ZL"
        func nameText(_ color: Color) -> some View {
            Text(name)
                .font(.system(size: 10.5 * s, weight: .heavy))
                .foregroundStyle(color)
                .frame(width: w, height: h)
        }
        return ZStack {
            LCProPaddleShape().fill(Self.shoulderIdle)
            // 已拉部分：奶油填，遮罩只留底部 level 高度
            LCProPaddleShape().fill(Self.cream)
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: h * CGFloat(level))
                }
            // 名：未拉区白、已拉区黑，按同一高度线切分
            nameText(.white.opacity(0.75))
                .mask(alignment: .top) {
                    Rectangle().frame(height: h * CGFloat(1 - level))
                }
            nameText(.black)
                .mask(alignment: .bottom) {
                    Rectangle().frame(height: h * CGFloat(level))
                }
            LCProPaddleShape().stroke(Color.white.opacity(on ? 0.9 : 0.4), lineWidth: max(1, 1.4 * s))
        }
        .frame(width: w, height: h)
        .rotationEffect(.degrees(Self.triggerTilt(isRight: isRight)))
        .position(x: Self.mirrored(Self.triggerCenter, isRight).x * s,
                  y: Self.triggerCenter.y * s)
    }

    /// L/R 脊片：压在机身上缘，按下转奶油（NX 同语义）
    private func bumper(isRight: Bool, pressed: Bool, s: CGFloat) -> some View {
        let outline = LCProDesignShape(path: Self.bumperPath(isRight: isRight))
        let nameAt = Self.shoulderLabel(isTrigger: false, isRight: isRight)
        return ZStack(alignment: .topLeading) {
            outline.fill(pressed ? Self.cream : Self.shoulderIdle)
            outline.stroke(Color.white.opacity(pressed ? 0.9 : 0.4), lineWidth: max(1, 1.4 * s))
            Text(isRight ? "R" : "L")
                .font(.system(size: 9.5 * s, weight: .heavy))
                .foregroundStyle(pressed ? .black : .white.opacity(0.75))
                .rotationEffect(.degrees(nameAt.angle))
                .position(x: nameAt.point.x * s, y: nameAt.point.y * s)
        }
        .frame(width: Self.design.width * s, height: Self.design.height * s)
    }

    private func stick(at c: CGPoint, offset: CGPoint, pressed: Bool, s: CGFloat) -> some View {
        let moved = hypot(offset.x, offset.y) > 0.15
        return ZStack {
            place(Circle().fill(Color.black.opacity(0.35))
                    .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: max(1, s))),
                  center: c, size: CGSize(width: 46, height: 46), s: s)
            place(Circle().fill(pressed ? Self.cream : Color(white: moved ? 0.42 : 0.26))
                    .overlay(Circle().stroke(Color.white.opacity(pressed || moved ? 0.9 : 0.4), lineWidth: max(1, 1.4 * s))),
                  center: CGPoint(x: c.x + offset.x * 10, y: c.y + offset.y * 10),
                  size: CGSize(width: 30, height: 30), s: s)
        }
    }

    /// 一体十字：五片同填（四臂按各自方向点亮、中心片任一方向亮），
    /// 上叠一圈十字轮廓线把五片收成一形
    private func dpad(center c: CGPoint, s: CGFloat) -> some View {
        let arms: [(Bool, CGFloat, CGFloat)] = [
            (snapshot.up, 0, -13), (snapshot.down, 0, 13),
            (snapshot.left, -13, 0), (snapshot.right, 13, 0),
        ]
        let any = snapshot.up || snapshot.down || snapshot.left || snapshot.right
        func piece(_ on: Bool, _ dx: CGFloat, _ dy: CGFloat) -> some View {
            place(RoundedRectangle(cornerRadius: 2.5 * s)
                    .fill(on ? Self.cream : Color.white.opacity(0.10)),
                  center: CGPoint(x: c.x + dx, y: c.y + dy),
                  size: CGSize(width: 13, height: 13), s: s)
        }
        return ZStack {
            piece(any, 0, 0)
            ForEach(arms.indices, id: \.self) { i in
                piece(arms[i].0, arms[i].1, arms[i].2)
            }
            LCProDesignShape(path: Self.dpadOutline(center: c))
                .stroke(Color.white.opacity(any ? 0.9 : 0.35), lineWidth: max(1, s))
                .frame(width: Self.design.width * s, height: Self.design.height * s)
        }
    }

    /// 十字轮廓（设计空间）：臂半宽 6.5、外延 19.5 的十二顶点多边形
    private static func dpadOutline(center c: CGPoint) -> Path {
        let a: CGFloat = 6.5, e: CGFloat = 19.5
        let pts: [(CGFloat, CGFloat)] = [
            (-a, -e), (a, -e), (a, -a), (e, -a), (e, a), (a, a),
            (a, e), (-a, e), (-a, a), (-e, a), (-e, -a), (-a, -a),
        ]
        var path = Path()
        for (i, p) in pts.enumerated() {
            let point = CGPoint(x: c.x + p.0, y: c.y + p.1)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }

    private func face(label: String, pressed: Bool, at c: CGPoint, s: CGFloat) -> some View {
        place(
            ZStack {
                Circle().fill(pressed ? Self.cream : Color.black.opacity(0.35))
                Circle().stroke(pressed ? Color.white.opacity(0.9) : Self.neutral.opacity(0.8), lineWidth: max(1, 1.5 * s))
                Text(label)
                    .font(.system(size: 11.5 * s, weight: .heavy))
                    .foregroundStyle(pressed ? .black : Self.neutral)
            }
            .shadow(color: pressed ? Self.cream.opacity(0.6) : .clear, radius: 8 * s),
            center: c, size: CGSize(width: 21, height: 21), s: s)
    }

    /// − / + 小圆键（快照里 menu = +、options = −，与 GC 现行口径一致）
    private func smallButton(symbol: String, pressed: Bool, at c: CGPoint, s: CGFloat) -> some View {
        place(
            ZStack {
                Circle().fill(pressed ? Self.cream : Color.black.opacity(0.35))
                Circle().stroke(Color.white.opacity(pressed ? 0.9 : 0.35), lineWidth: max(1, s))
                Image(systemName: symbol)
                    .font(.system(size: 6.5 * s, weight: .bold))
                    .foregroundStyle(pressed ? .black : .white.opacity(0.7))
            },
            center: c, size: CGSize(width: 13, height: 13), s: s)
    }

    private func homeButton(at c: CGPoint, s: CGFloat) -> some View {
        let on = snapshot.home
        return place(
            ZStack {
                Circle().fill(on ? Self.cream : Color.black.opacity(0.35))
                Circle().stroke(Color.white.opacity(on ? 0.9 : 0.45), lineWidth: max(1, 1.4 * s))
                Image(systemName: "house.fill")
                    .font(.system(size: 7 * s, weight: .heavy))
                    .foregroundStyle(on ? .black : .white.opacity(0.75))
            },
            center: c, size: CGSize(width: 15, height: 15), s: s)
    }

    /// 截图键：方片 + 圆环字形（Pro 实机字形）。只绘制不点亮——
    /// GameController 无公开读数，见类型注释
    private func captureButton(at c: CGPoint, s: CGFloat) -> some View {
        place(
            ZStack {
                RoundedRectangle(cornerRadius: 3.5 * s).fill(Color.black.opacity(0.35))
                RoundedRectangle(cornerRadius: 3.5 * s).stroke(Color.white.opacity(0.35), lineWidth: max(1, s))
                Circle().stroke(Color.white.opacity(0.7), lineWidth: max(1, s))
                    .frame(width: 6.5 * s, height: 6.5 * s)
            },
            center: c, size: CGSize(width: 13, height: 13), s: s)
    }
}

/// 设计空间路径按所绘矩形缩放（NX DesignShape 同路）
private struct LCProDesignShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / LCProControllerDiagram.design.width
        let sy = rect.height / LCProControllerDiagram.design.height
        return path.applying(CGAffineTransform(scaleX: sx, y: sy)
            .concatenating(CGAffineTransform(translationX: rect.minX, y: rect.minY)))
    }
}

/// ZL/ZR 桨形：上圆角 11、下圆角 5（Pro 桨上宽下窄的观感来源），
/// 手工弧线——UnevenRoundedRectangle 是 iOS 16 API，部署目标 15 不用。
/// 左右桨上下圆角成对相同，同一形状镜像通用。
private struct LCProPaddleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.minX, y = rect.minY, w = rect.width, h = rect.height
        let rt: CGFloat = 11 * min(w, h) / 22
        let rb: CGFloat = 5 * min(w, h) / 22
        var path = Path()
        path.move(to: CGPoint(x: x + rt, y: y))
        path.addLine(to: CGPoint(x: x + w - rt, y: y))
        path.addArc(center: CGPoint(x: x + w - rt, y: y + rt), radius: rt,
                    startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: true)
        path.addLine(to: CGPoint(x: x + w, y: y + h - rb))
        path.addArc(center: CGPoint(x: x + w - rb, y: y + h - rb), radius: rb,
                    startAngle: .degrees(0), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: x + rb, y: y + h))
        path.addArc(center: CGPoint(x: x + rb, y: y + h - rb), radius: rb,
                    startAngle: .degrees(90), endAngle: .degrees(180), clockwise: true)
        path.addLine(to: CGPoint(x: x, y: y + rt))
        path.addArc(center: CGPoint(x: x + rt, y: y + rt), radius: rt,
                    startAngle: .degrees(180), endAngle: .degrees(270), clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// Pro 机身轮廓：顶部平阔、两侧下收成近直立的宽握把、底部中央浅凹，
/// 与 Xbox 图的溜肩圆握把相区别（设计空间坐标，320×220）
private struct LCProControllerBody: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / LCProControllerDiagram.design.width
        let sy = rect.height / LCProControllerDiagram.design.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(160, 48))
        path.addCurve(to: p(250, 46), control1: p(194, 48), control2: p(220, 38))
        path.addCurve(to: p(305, 130), control1: p(280, 56), control2: p(298, 90))
        path.addCurve(to: p(264, 208), control1: p(311, 166), control2: p(290, 202))
        path.addCurve(to: p(215, 169), control1: p(242, 212), control2: p(232, 179))
        path.addCurve(to: p(160, 163), control1: p(197, 165), control2: p(178, 163))
        path.addCurve(to: p(105, 169), control1: p(142, 163), control2: p(123, 165))
        path.addCurve(to: p(56, 208), control1: p(88, 179), control2: p(78, 212))
        path.addCurve(to: p(15, 130), control1: p(30, 202), control2: p(9, 166))
        path.addCurve(to: p(70, 46), control1: p(22, 90), control2: p(40, 56))
        path.addCurve(to: p(160, 48), control1: p(100, 38), control2: p(126, 48))
        path.closeSubpath()
        return path
    }
}

private extension View {
    /// scrollIndicators 是 iOS 16 API，工程部署目标 15，分开守卫
    @ViewBuilder func lcHideScrollIndicators() -> some View {
        if #available(iOS 16.0, *) {
            self.scrollIndicators(.hidden)
        } else {
            self
        }
    }
}
