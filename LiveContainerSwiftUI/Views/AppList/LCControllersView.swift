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
//  测试子页是 panel 层内的特例：它要能测 B 本身，B 改长按 0.6s 才退页
//  （短按只点亮、被 panel 模式吞住），经桥的 backHoldRequired 通知输入层。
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
    /// B 是否需要长按才退页：测试子页在最前时为 true（测试页要能
    /// 测 B 本身，短按只点亮不退页），手柄页本体的列表态为 false
    /// （短按关页，现行口径）。主页据此现置输入层的
    /// panelBackHoldDuration（0.6s / 0）。
    @Published var backHoldRequired = false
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
            backBridge?.backHoldRequired = showTest
        }
        .onChange(of: showTest) { showing in
            // 测试子页进出最前层：B 跟着切换长按 / 短按口径
            backBridge?.backHoldRequired = showing
        }
        .onDisappear {
            backBridge?.backAction = nil
            backBridge?.backHoldRequired = false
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
                // 背景框取消玻璃：与同页手柄状态卡同一套平整风格
                // （surface 填充 + 发丝描边、圆角 16），不再走玻璃分支
                .background(Self.surface, in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Self.hairline))
                .contentShape(RoundedRectangle(cornerRadius: 16))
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

// MARK: - 手柄 HOME 键事件观察（测试页专用）

/// 测试页 HOME 键改走事件驱动：30Hz 轮询读 extendedGamepad.buttonHome
/// .isPressed 在真机上读不到按下（客体侧 #118 同键同现象——轮询恒假、
/// pressedChangedHandler 事件能到，改事件驱动后局内 HOME 回库实测有
/// 效），故与 #118 同构：给每只手柄的 buttonHome 挂单按钮级
/// pressedChangedHandler，按下状态经 @Published 并入快照呈现（其余键
/// 与摇杆仍走轮询）。页面出现时 start、消失时 stop，中途连接/断开靠
/// 通知跟进增删。进页前就按住的 HOME 先记基线、松开前不认，防在库
/// 里按住 HOME 点进测试页误亮。
private final class LCControllerHomeEventObserver: ObservableObject {
    @Published private(set) var homePressed = false

    private var watched: [ObjectIdentifier: GCControllerButtonInput] = [:]
    private var pressedByController: [ObjectIdentifier: Bool] = [:]
    private var awaitingRelease: Set<ObjectIdentifier> = []
    private var centerObservers: [NSObjectProtocol] = []
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        centerObservers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController { self?.watch(controller) }
        })
        centerObservers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] note in
            if let controller = note.object as? GCController { self?.unwatch(controller) }
        })
        for controller in GCController.controllers() { watch(controller) }
    }

    func stop() {
        guard started else { return }
        started = false
        centerObservers.forEach { NotificationCenter.default.removeObserver($0) }
        centerObservers.removeAll()
        for button in watched.values { button.pressedChangedHandler = nil }
        watched.removeAll()
        pressedByController.removeAll()
        awaitingRelease.removeAll()
        homePressed = false
    }

    private func watch(_ controller: GCController) {
        let id = ObjectIdentifier(controller)
        guard watched[id] == nil, let home = controller.extendedGamepad?.buttonHome else { return }
        watched[id] = home
        pressedByController[id] = false
        if home.isPressed { awaitingRelease.insert(id) } // 进页前已按住：先等松开
        home.pressedChangedHandler = { [weak self] _, _, pressed in
            DispatchQueue.main.async {
                guard let self, self.started else { return }
                if pressed {
                    if self.awaitingRelease.contains(id) { return }
                    self.pressedByController[id] = true
                } else {
                    self.awaitingRelease.remove(id)
                    self.pressedByController[id] = false
                }
                self.homePressed = self.pressedByController.values.contains(true)
            }
        }
    }

    private func unwatch(_ controller: GCController) {
        let id = ObjectIdentifier(controller)
        watched[id]?.pressedChangedHandler = nil
        watched[id] = nil
        pressedByController[id] = nil
        awaitingRelease.remove(id)
        homePressed = pressedByController.values.contains(true)
    }
}

// MARK: - 按键测试（NX ButtonTestView 的行为复刻：按键亮起、摇杆移动、扳机填充）

/// 按键测试的一帧快照（测试页轮询填充、Pro 演示图只读呈现；HOME 例
/// 外走事件驱动，见 LCControllerHomeEventObserver，呈现时并入）。摇杆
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
    @StateObject private var homeObserver = LCControllerHomeEventObserver()
    private let tick = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    /// 呈现用快照：轮询快照叠加事件驱动的 HOME 状态（事件一到即重绘，
    /// 不必等下一拍轮询；轮询读到的 home 恒假、只会被事件置真）
    private var displaySnapshot: LCControllerTestSnapshot? {
        guard var s = snapshot else { return nil }
        if homeObserver.homePressed { s.home = true }
        return s
    }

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
                VStack(spacing: 2) {
                    Text("lc.controllers.testHint".loc)
                    Text("lc.controllers.testBackHint".loc)
                }
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary.opacity(0.6))
                .frame(maxWidth: .infinity)
                .padding(.bottom, 18)
                .padding(.top, 4)
            }
            .frame(maxWidth: 620)
            // 主卡（演示图背景框）取消玻璃：与其它背景框统一为平整
            // 风格（卡面色填充 + 同口径描边），不再走玻璃分支；演示
            // 图素材与分层合成、读数行都不动
            .background(Self.card, in: RoundedRectangle(cornerRadius: 26))
            .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(.primary.opacity(0.10)))
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .lcHideScrollIndicators()
        .onReceive(tick) { _ in
            refresh()
        }
        .onAppear {
            homeObserver.start()
            refresh()
        }
        .onDisappear {
            homeObserver.stop()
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
        LCProControllerDiagram(snapshot: displaySnapshot ?? LCControllerTestSnapshot())
            .aspectRatio(LCProControllerDiagram.design.width / LCProControllerDiagram.design.height, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("lc.controllers.title".loc)
            .accessibilityValue(pressedText)
    }

    // MARK: 快照读取（第一个已连接手柄；扩展手柄优先，微型手柄取其子集）

    private var pressedText: String {
        guard let s = displaySnapshot else {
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
            s.home = pad.buttonHome?.isPressed ?? false // 轮询恒读不到（真机实测），HOME 实际走事件驱动、呈现时并入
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

// MARK: - Switch Pro 手柄图（按键测试演示图，用户素材包 v6）

/// 部件表一行：素材名与画布坐标全部来自用户提供的素材包
/// Switch-Pro-Controller-Assets-v6 的 manifest.json（逻辑画布坐标；
/// PNG 为逻辑尺寸 2 倍图，按 imageset 的 2x 槽收图，文件名保持
/// 素材包原名）。数组顺序即 manifest 的 parts 顺序 = 自下而上叠放。
/// 本表已与 v6 manifest.json 逐项对照核过（id / x / y / width / height）。
private struct LCProPartSpec {
    let id: String
    let asset: String
    let pressedAsset: String?
    let rect: CGRect
}

/// Switch Pro 演示图：正面（1000×600）+ 顶部边（1000×310）双视角
/// 纵向分层合成，部件图按快照状态逐件换图（任务口径见 PR #115）。
/// 素材形态约定（素材包交付说明）：
/// - 顶部视角面向 USB-C：画面左 = 物理 R/ZR、右 = 物理 L/ZL，
///   物理正确、勿翻转——表里 r/zr 的 x 在左侧、l/zl 在右侧正是此意；
/// - 正面肩键只有非交互的边缘细条，L/R/ZL/ZR 的可交互部件只在
///   顶部视角；
/// - 截图键只绘制不点亮：iOS GameController 没有公开的截图键
///   读数（既定口径，manifest 标 interactive 也不跟）。
/// v6 起摇杆拆件：stick_*_base 底盘固定不动，stick_*_cap 帽件独立
/// 按轴值平移、L3/R3 按下换帽的 pressed 图（薄荷绿实心，素材自带）。
/// ZL/ZR 没有可切分的桨形：pressed 图以模拟值作不透明度叠加
/// 在默认图之上，值越大越实，保留缓压的量感。
/// 浅色模式：素材机身为深色填充（#1E2228）+ 灰蓝线，深色剪影压在
/// 测试页现行白色卡面上对比成立，沿用现行卡面、不改全局样式。
private struct LCProControllerDiagram: View {
    let snapshot: LCControllerTestSnapshot

    /// 两视角间距（画布单位）
    private static let viewGap: CGFloat = 100
    /// 纵向总画幅：宽取画布宽 1000，高 = 正面 600 + 间距 + 顶部 310
    static let design = CGSize(width: 1000, height: 600 + viewGap + 310)
    /// 摇杆帽平移的最大位移（画布单位，轴满偏时；底盘不动）
    private static let stickTravel: CGFloat = 20

    private static let frontCanvas = CGSize(width: 1000, height: 600)
    private static let topCanvas = CGSize(width: 1000, height: 310)

    /// 正面部件（v6 manifest views.front.parts 顺序）
    private static let frontParts: [LCProPartSpec] = [
        LCProPartSpec(id: "shoulder_edge_left", asset: "ProFrontShoulderEdgeLeft", pressedAsset: nil, rect: CGRect(x: 164, y: 43, width: 176, height: 57)),
        LCProPartSpec(id: "shoulder_edge_right", asset: "ProFrontShoulderEdgeRight", pressedAsset: nil, rect: CGRect(x: 660, y: 43, width: 176, height: 57)),
        LCProPartSpec(id: "body", asset: "ProFrontBody", pressedAsset: nil, rect: CGRect(x: 60, y: 48, width: 880, height: 532)),
        LCProPartSpec(id: "grip_left", asset: "ProFrontGripLeft", pressedAsset: nil, rect: CGRect(x: 60, y: 220, width: 260, height: 360)),
        LCProPartSpec(id: "grip_right", asset: "ProFrontGripRight", pressedAsset: nil, rect: CGRect(x: 680, y: 220, width: 260, height: 360)),
        LCProPartSpec(id: "stick_left_base", asset: "ProFrontStickLeftBase", pressedAsset: nil, rect: CGRect(x: 187, y: 124, width: 152, height: 152)),
        LCProPartSpec(id: "stick_left_cap", asset: "ProFrontStickLeftCap", pressedAsset: "ProFrontStickLeftCapPressed", rect: CGRect(x: 203, y: 140, width: 120, height: 120)),
        LCProPartSpec(id: "stick_right_base", asset: "ProFrontStickRightBase", pressedAsset: nil, rect: CGRect(x: 539, y: 229, width: 152, height: 152)),
        LCProPartSpec(id: "stick_right_cap", asset: "ProFrontStickRightCap", pressedAsset: "ProFrontStickRightCapPressed", rect: CGRect(x: 555, y: 245, width: 120, height: 120)),
        LCProPartSpec(id: "button_x", asset: "ProFrontButtonX", pressedAsset: "ProFrontButtonXPressed", rect: CGRect(x: 708, y: 110, width: 68, height: 68)),
        LCProPartSpec(id: "button_a", asset: "ProFrontButtonA", pressedAsset: "ProFrontButtonAPressed", rect: CGRect(x: 768, y: 170, width: 68, height: 68)),
        LCProPartSpec(id: "button_b", asset: "ProFrontButtonB", pressedAsset: "ProFrontButtonBPressed", rect: CGRect(x: 708, y: 230, width: 68, height: 68)),
        LCProPartSpec(id: "button_y", asset: "ProFrontButtonY", pressedAsset: "ProFrontButtonYPressed", rect: CGRect(x: 648, y: 170, width: 68, height: 68)),
        LCProPartSpec(id: "minus", asset: "ProFrontMinus", pressedAsset: "ProFrontMinusPressed", rect: CGRect(x: 384, y: 118, width: 48, height: 48)),
        LCProPartSpec(id: "plus", asset: "ProFrontPlus", pressedAsset: "ProFrontPlusPressed", rect: CGRect(x: 568, y: 118, width: 48, height: 48)),
        // 截图键 pressedAsset 素材里有、表里照录，但渲染走 fixed 不点亮
        LCProPartSpec(id: "capture", asset: "ProFrontCapture", pressedAsset: "ProFrontCapturePressed", rect: CGRect(x: 420, y: 179, width: 48, height: 48)),
        LCProPartSpec(id: "home", asset: "ProFrontHome", pressedAsset: "ProFrontHomePressed", rect: CGRect(x: 532, y: 179, width: 48, height: 48)),
        LCProPartSpec(id: "dpad_base", asset: "ProFrontDpadBase", pressedAsset: nil, rect: CGRect(x: 309, y: 244, width: 132, height: 132)),
        LCProPartSpec(id: "dpad_up", asset: "ProFrontDpadUp", pressedAsset: "ProFrontDpadUpPressed", rect: CGRect(x: 355, y: 247, width: 40, height: 40)),
        LCProPartSpec(id: "dpad_right", asset: "ProFrontDpadRight", pressedAsset: "ProFrontDpadRightPressed", rect: CGRect(x: 398, y: 290, width: 40, height: 40)),
        LCProPartSpec(id: "dpad_down", asset: "ProFrontDpadDown", pressedAsset: "ProFrontDpadDownPressed", rect: CGRect(x: 355, y: 333, width: 40, height: 40)),
        LCProPartSpec(id: "dpad_left", asset: "ProFrontDpadLeft", pressedAsset: "ProFrontDpadLeftPressed", rect: CGRect(x: 312, y: 290, width: 40, height: 40)),
    ]

    /// 顶部部件（v6 manifest views.top.parts 顺序；画面左 = R/ZR、右 = L/ZL）
    private static let topParts: [LCProPartSpec] = [
        LCProPartSpec(id: "top_shoulder_edge_right", asset: "ProTopShoulderEdgeRight", pressedAsset: nil, rect: CGRect(x: 178, y: 35, width: 181, height: 35)),
        LCProPartSpec(id: "top_shoulder_edge_left", asset: "ProTopShoulderEdgeLeft", pressedAsset: nil, rect: CGRect(x: 641, y: 35, width: 181, height: 35)),
        LCProPartSpec(id: "top_shell", asset: "ProTopShell", pressedAsset: nil, rect: CGRect(x: 82, y: 50, width: 836, height: 235)),
        LCProPartSpec(id: "top_cluster_right", asset: "ProTopClusterRight", pressedAsset: nil, rect: CGRect(x: 145, y: 72, width: 226, height: 176)),
        LCProPartSpec(id: "top_cluster_left", asset: "ProTopClusterLeft", pressedAsset: nil, rect: CGRect(x: 629, y: 72, width: 226, height: 176)),
        LCProPartSpec(id: "top_port_panel", asset: "ProTopPortPanel", pressedAsset: nil, rect: CGRect(x: 347, y: 77, width: 306, height: 83)),
        LCProPartSpec(id: "r", asset: "ProTopR", pressedAsset: "ProTopRPressed", rect: CGRect(x: 155, y: 80, width: 210, height: 156)),
        LCProPartSpec(id: "l", asset: "ProTopL", pressedAsset: "ProTopLPressed", rect: CGRect(x: 635, y: 80, width: 210, height: 156)),
        LCProPartSpec(id: "zr", asset: "ProTopZR", pressedAsset: "ProTopZRPressed", rect: CGRect(x: 155, y: 80, width: 210, height: 156)),
        LCProPartSpec(id: "zl", asset: "ProTopZL", pressedAsset: "ProTopZLPressed", rect: CGRect(x: 635, y: 80, width: 210, height: 156)),
        LCProPartSpec(id: "usb_c", asset: "ProTopUsbC", pressedAsset: nil, rect: CGRect(x: 464, y: 98, width: 72, height: 32)),
        LCProPartSpec(id: "sync", asset: "ProTopSync", pressedAsset: nil, rect: CGRect(x: 570, y: 102, width: 24, height: 24)),
    ]

    var body: some View {
        GeometryReader { geometry in
            let s = min(geometry.size.width / Self.design.width, geometry.size.height / Self.design.height)
            VStack(spacing: Self.viewGap * s) {
                layer(canvas: Self.frontCanvas, parts: Self.frontParts, s: s)
                layer(canvas: Self.topCanvas, parts: Self.topParts, s: s)
            }
            .frame(width: Self.design.width * s, height: Self.design.height * s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// 一个视角的部件层：parts 按表序自下而上叠放
    private func layer(canvas: CGSize, parts: [LCProPartSpec], s: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(parts, id: \.id) { part in
                partView(part, s: s)
            }
        }
        .frame(width: canvas.width * s, height: canvas.height * s)
    }

    /// 部件 id 在两视角间互不重名，一张分工表管全部（快照字段口径
    /// 与读数行一致：menu = +、options = −）
    @ViewBuilder private func partView(_ part: LCProPartSpec, s: CGFloat) -> some View {
        switch part.id {
        case "stick_left_cap":
            stick(part, on: snapshot.l3, axis: snapshot.ls, s: s)
        case "stick_right_cap":
            stick(part, on: snapshot.r3, axis: snapshot.rs, s: s)
        case "button_x": swap(part, on: snapshot.x, s: s)
        case "button_a": swap(part, on: snapshot.a, s: s)
        case "button_b": swap(part, on: snapshot.b, s: s)
        case "button_y": swap(part, on: snapshot.y, s: s)
        case "minus": swap(part, on: snapshot.options, s: s)
        case "plus": swap(part, on: snapshot.menu, s: s)
        case "home": swap(part, on: snapshot.home, s: s)
        case "dpad_up": swap(part, on: snapshot.up, s: s)
        case "dpad_right": swap(part, on: snapshot.right, s: s)
        case "dpad_down": swap(part, on: snapshot.down, s: s)
        case "dpad_left": swap(part, on: snapshot.left, s: s)
        case "r": swap(part, on: snapshot.r1, s: s)
        case "l": swap(part, on: snapshot.l1, s: s)
        case "zr": trigger(part, value: snapshot.r2, s: s)
        case "zl": trigger(part, value: snapshot.l2, s: s)
        default:
            // 外壳 / 握把 / 摇杆底盘 / 肩键边缘 / 接口面板 / USB-C /
            // SYNC / 十字底座 / 截图键（只绘制不点亮）
            placed(part.asset, part: part, s: s)
        }
    }

    /// 单图部件：按 manifest 矩形缩放、按其中心定位（shift 为摇杆平移）
    private func placed(_ name: String, part: LCProPartSpec, s: CGFloat, shift: CGSize = .zero) -> some View {
        Image(name)
            .resizable()
            .frame(width: part.rect.width * s, height: part.rect.height * s)
            .position(x: part.rect.midX * s + shift.width,
                      y: part.rect.midY * s + shift.height)
    }

    /// 数字键：按下同坐标同尺寸换 pressed 图
    private func swap(_ part: LCProPartSpec, on: Bool, s: CGFloat) -> some View {
        placed(on ? (part.pressedAsset ?? part.asset) : part.asset, part: part, s: s)
    }

    /// 摇杆帽（v6 拆件，stick_*_cap）：按下换帽的 pressed 图；轴值
    /// （快照已按屏幕方向存）换算为帽件平移（底盘件固定不动），径向
    /// 钳制到满偏、中心留小死区防静止抖动
    private func stick(_ part: LCProPartSpec, on: Bool, axis: CGPoint, s: CGFloat) -> some View {
        var dx = axis.x, dy = axis.y
        let mag = hypot(dx, dy)
        if mag > 1 {
            dx /= mag
            dy /= mag
        } else if mag < 0.08 {
            dx = 0
            dy = 0
        }
        let shift = CGSize(width: dx * Self.stickTravel * s,
                           height: dy * Self.stickTravel * s)
        return placed(on ? (part.pressedAsset ?? part.asset) : part.asset,
                      part: part, s: s, shift: shift)
    }

    /// ZL/ZR：pressed 图以模拟值作不透明度叠加在默认图之上
    private func trigger(_ part: LCProPartSpec, value: Float, s: CGFloat) -> some View {
        let level = Double(min(1, max(0, value)))
        return ZStack {
            Image(part.asset)
                .resizable()
            if let pressed = part.pressedAsset {
                Image(pressed)
                    .resizable()
                    .opacity(level)
            }
        }
        .frame(width: part.rect.width * s, height: part.rect.height * s)
        .position(x: part.rect.midX * s, y: part.rect.midY * s)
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
