//
//  LCSettingsGamepadControl.swift
//  LiveContainerSwiftUI
//
//  游戏设置页的手柄控制中枢：列表层（LCAppListView）持有一份，注入
//  主页输入层（LCGamepadNavHandler 的 .settings 模式回调接到这里）与
//  游戏设置页（各可操作行把自己注册进来）。职责三件：
//  ① 焦点登记表——行按显式 order 注册（activate / adjust 闭包），
//     焦点步进、激活、调值都查这张表，不另建一套焦点模型；
//  ② 覆盖态——设置页自己弹出的 sheet / 对话框 / 选图器在场时，
//     对应分组以 token 报 covered；covered 期间移动 / 激活 / 调值
//     全部吞掉（不漏给底下行），焦点环收起（焦点 id 保留、解除
//     covered 后原样恢复）；
//  ③ 返回动作——设置页注册 backAction（子页开着先退子页、否则关
//     页），与手柄页的 LCControllerPanelBackBridge 同构；
//  ④ covered 期间的 B 只关弹层——各分组把「关掉自家可程序化关闭
//     的弹层」注册为 overlayDismissAction，B 在 covered 时先走它：
//     关掉一层即止，绝不顺带退子页 / 关设置页；没有可关的（系统
//     选图 / 文件 / 分享面板当值）则 B 无动作（与让位前同为死键，
//     但不误退页）。主页 handler 因此不再因 covered 摘除（见主页
//     gamepadNavActive），系统层对弹层自身的处理与本层观察并行、
//     互不消费。
//  焦点指示只在 inputArmed（输入层正处 .settings 模式且手柄在连）
//  时显示；触控操作不改变焦点登记（两套输入互不干扰）。
//

import SwiftUI

final class LCSettingsGamepadControl: ObservableObject {
    struct Entry {
        var order: Double
        var activate: () -> Void
        var adjust: ((Int) -> Void)?
    }

    /// 当前聚焦行（注册 id）；行注销时自动清，避免焦点悬空
    @Published private(set) var focusedID: String?
    /// 输入层是否正把手柄事件投给设置页（主页维护）：焦点环只在
    /// 此时可见，武装瞬间若无有效焦点则落到第一行
    @Published private(set) var inputArmed = false
    /// 有哪些分组正被自己的弹层盖住（token 见各分组文件）；非空即
    /// 整页进入 covered 语义（吞移动 / 激活 / 调值，B 只关弹层）
    @Published private(set) var coveredTokens: Set<String> = []
    /// 各分组注册的「关掉自家弹层」动作（按 token）：B 在 covered
    /// 时逐个问，关掉一层返回 true 即止；系统弹层（选图 / 文件 /
    /// 分享）不注册，B 对它们保持无动作
    private var overlayDismissActions: [String: () -> Bool] = [:]
    /// 设置页内子页（容器高级设置）是否在栈顶：为真时移动 / 激活 /
    /// 调值全部吞掉（子页本轮只打通进入与 B 返回），B 走 backAction
    /// 先退子页
    @Published var subPageActive = false
    /// 设置页注册的返回动作（消费返回 true）；未注册时 B 无落点
    var backAction: (() -> Bool)?

    private var entries: [String: Entry] = [:]

    var covered: Bool { !coveredTokens.isEmpty }

    private var sortedIDs: [String] {
        entries.sorted { $0.value.order < $1.value.order }.map { $0.key }
    }

    /// ScrollViewReader 用的行 id（修饰器挂在行上、设置页按此滚动）
    static func scrollID(for rowID: String) -> String { "lcgpf-" + rowID }

    // MARK: 登记（行修饰器驱动）

    func register(id: String, order: Double, activate: @escaping () -> Void, adjust: ((Int) -> Void)?) {
        entries[id] = Entry(order: order, activate: activate, adjust: adjust)
        if inputArmed {
            ensureFocus()
        }
    }

    func unregister(id: String) {
        entries[id] = nil
        if focusedID == id {
            focusedID = nil
        }
    }

    // MARK: 状态（主页 / 设置页维护）

    func setInputArmed(_ armed: Bool) {
        guard inputArmed != armed else { return }
        inputArmed = armed
        if armed {
            ensureFocus()
        }
    }

    func setCovered(_ token: String, _ on: Bool) {
        if on {
            coveredTokens.insert(token)
        } else {
            coveredTokens.remove(token)
        }
    }

    /// 注册 / 注销某分组的关弹层动作（分组视图出现 / 消失时维护，
    /// 与 setCovered 的 token 同名同生命周期）
    func setOverlayDismissAction(_ token: String, _ action: (() -> Bool)?) {
        overlayDismissActions[token] = action
    }

    /// 逐个问已注册的关弹层动作（本页 "main" 优先，其余按 token
    /// 序）：同一时刻至多一层模态弹层在场，问到关掉一层即止
    func dismissOverlay() -> Bool {
        let tokens = ["main"] + overlayDismissActions.keys.sorted().filter { $0 != "main" }
        for token in tokens {
            if overlayDismissActions[token]?() == true {
                return true
            }
        }
        return false
    }

    /// 设置页消失时整表复位：下一款游戏的设置页从干净状态重建
    func reset() {
        entries.removeAll()
        focusedID = nil
        coveredTokens.removeAll()
        overlayDismissActions.removeAll()
        subPageActive = false
        backAction = nil
    }

    private func ensureFocus() {
        if let focusedID, entries[focusedID] != nil {
            return
        }
        focusedID = sortedIDs.first
    }

    // MARK: 输入（主页输入层 .settings 模式回调）

    /// 上 / 下步进焦点（handler 已把左右分流给 adjust，这里只认
    /// 上下）；到边停住不绕圈，与库焦点同口径
    func move(_ direction: LCGamepadNavDirection) {
        guard inputArmed, !covered, !subPageActive else { return }
        let ids = sortedIDs
        guard !ids.isEmpty else { return }
        guard let current = focusedID, let idx = ids.firstIndex(of: current) else {
            focusedID = ids.first
            return
        }
        let delta: Int
        switch direction {
        case .up: delta = -1
        case .down: delta = 1
        case .left, .right: return
        }
        let target = idx + delta
        guard ids.indices.contains(target) else { return }
        focusedID = ids[target]
    }

    /// A = 激活聚焦行（开关翻转 / 选项进一格 / 导航行进入 / 按钮触发，
    /// 语义由各行注册时给的闭包决定）
    func activate() {
        guard inputArmed, !covered, !subPageActive,
              let focusedID, let entry = entries[focusedID] else { return }
        entry.activate()
    }

    /// 左 / 右 = 调聚焦行的值（选项步进 / 滑杆步进 / 开关翻转）；
    /// 没有 adjust 的行（纯导航 / 动作行）不接
    func adjust(_ delta: Int) {
        guard inputArmed, !covered, !subPageActive,
              let focusedID, let entry = entries[focusedID] else { return }
        entry.adjust?(delta)
    }

    /// B = 返回一层：covered 时只关最上层弹层（关不掉就无动作，
    /// 绝不顺带退子页 / 关页）；否则设置页的 backAction 决定退子
    /// 页还是关页
    func back() {
        if covered {
            _ = dismissOverlay()
            return
        }
        _ = backAction?()
    }
}

// MARK: - 环境传递（设置页根注入，各分组子视图读）

private struct LCSettingsGamepadControlKey: EnvironmentKey {
    static let defaultValue: LCSettingsGamepadControl? = nil
}

extension EnvironmentValues {
    var lcSettingsGamepadControl: LCSettingsGamepadControl? {
        get { self[LCSettingsGamepadControlKey.self] }
        set { self[LCSettingsGamepadControlKey.self] = newValue }
    }
}

// MARK: - 可聚焦行修饰器

/// 焦点环口径（按注册情形分）：cardRow = 注册视图是卡内纯行（视觉
/// 本体是卡面，行自身无背景形状），环按 #119 几何外扩到卡内边距里；
/// inset* = 注册视图即视觉元素本体（自带背景形状的独立钮，如恢复
/// 默认钮、状态帮助的胶囊/圆角钮），外扩环会悬在元素外且形状对不
/// 上——环收进元素 bounds 内、跟随元素自身形状（Capsule 或同心折
/// 算后的圆角矩形）。颜色 / 线宽 / 垫底两口径一致，只差几何。
enum LCSettingsFocusRingStyle {
    case cardRow
    case insetCapsule
    case insetRoundedRect(cornerRadius: CGFloat)
}

/// 焦点环与页面视觉同语言：奶油描边（1.5pt）+ 同色极淡垫底，不放
/// 大、不位移（与库焦点的缩放定版互不相干——那是库卡片的语言，设
/// 置行照 NX 行语言只做描边指示）。环只在 inputArmed 且本行聚焦时
/// 出现。registrationKey 变化时重注册：名单类行（Mod / 金手指条
/// 目）的闭包捕获的是行数据快照，数据一变就换新闭包，避免拿旧快
/// 照执行动作。
/// 几何口径（2026-11-11 修）：环不贴行 bounds——描边若落在内容边
/// 界线上，笔画内半幅会压住标题首字与控件边缘。环 = 行 bounds 统
/// 一外扩（横 10 / 纵 5）：各分组卡片内容边距同为 18、注册行同为
/// 满宽，外扩后每行的环左右缘落在「卡内容边距线外 10pt」的同一
/// 条线上；纵向与行内容留 5pt 间隙（卡内行距 14 > 2×5、金手指条
/// 目行上下邻接内容距行缘 >5，均不侵邻行），框高随行实际高度走；
/// 圆角 15 与外扩量同心折算（原行圆角 10 + 5）。
/// 独立元素口径（2026-11-11 再修）：「恢复默认设置」钮独立成组、
/// 注册视图就是钮本体，外扩环比钮大一圈悬在框外（用户截图实证），
/// 且钮经 #121 改 Capsule 后圆角矩形环更对不上形。此类元素改走
/// LCSettingsFocusRingStyle 的 inset 口径：环内缩进元素 bounds、
/// 形状跟随元素（Capsule 半径随高一半、圆角矩形同心折算），卡内
/// 行几何一字不动。
private struct LCSettingsFocusableModifier: ViewModifier {
    @ObservedObject var control: LCSettingsGamepadControl
    let rowID: String
    let order: Double
    let registrationKey: String
    let ringStyle: LCSettingsFocusRingStyle
    let activate: () -> Void
    let adjust: ((Int) -> Void)?

    /// 与设置页 LCNXColor.cream 同值（各文件本地版惯例）
    private static let focusCream = Color(UIColor { trait in
        trait.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.94, blue: 0.84, alpha: 1)
            : UIColor(red: 0.66, green: 0.47, blue: 0.16, alpha: 1)
    })

    /// 焦点环相对行 bounds 的统一外扩量与圆角（见类型注释的几何口径）
    private static let focusOutsetX: CGFloat = 10
    private static let focusOutsetY: CGFloat = 5
    private static let focusCornerRadius: CGFloat = 15
    /// 独立元素口径下环相对元素 bounds 的内缩量：描边（strokeBorder
    /// 向内收）整幅落在元素内侧，形状由元素自身形状决定
    private static let focusInset: CGFloat = 2

    private var isFocused: Bool {
        control.inputArmed && control.focusedID == rowID
    }

    func body(content: Content) -> some View {
        content
            .background {
                if isFocused {
                    ringFillLayer
                }
            }
            .overlay {
                if isFocused {
                    ringStrokeLayer
                }
            }
            .id(LCSettingsGamepadControl.scrollID(for: rowID))
            .onAppear { register() }
            .onDisappear { control.unregister(id: rowID) }
            .onChange(of: registrationKey) { _ in register() }
            .onChange(of: order) { _ in register() }
    }

    /// 环的垫底层（奶油 0.08）：cardRow 走 #119 外扩几何；inset 口径
    /// 收进元素 bounds 并跟随元素形状（圆角矩形半径同心折算）
    @ViewBuilder private var ringFillLayer: some View {
        switch ringStyle {
        case .cardRow:
            RoundedRectangle(cornerRadius: Self.focusCornerRadius, style: .continuous)
                .fill(Self.focusCream.opacity(0.08))
                .padding(.horizontal, -Self.focusOutsetX)
                .padding(.vertical, -Self.focusOutsetY)
        case .insetCapsule:
            Capsule(style: .continuous)
                .fill(Self.focusCream.opacity(0.08))
                .padding(Self.focusInset)
        case .insetRoundedRect(let radius):
            RoundedRectangle(cornerRadius: max(radius - Self.focusInset, 0), style: .continuous)
                .fill(Self.focusCream.opacity(0.08))
                .padding(Self.focusInset)
        }
    }

    /// 环的描边层（奶油 1.5pt），几何与垫底层同口径
    @ViewBuilder private var ringStrokeLayer: some View {
        switch ringStyle {
        case .cardRow:
            RoundedRectangle(cornerRadius: Self.focusCornerRadius, style: .continuous)
                .strokeBorder(Self.focusCream, lineWidth: 1.5)
                .padding(.horizontal, -Self.focusOutsetX)
                .padding(.vertical, -Self.focusOutsetY)
                .allowsHitTesting(false)
        case .insetCapsule:
            Capsule(style: .continuous)
                .strokeBorder(Self.focusCream, lineWidth: 1.5)
                .padding(Self.focusInset)
                .allowsHitTesting(false)
        case .insetRoundedRect(let radius):
            RoundedRectangle(cornerRadius: max(radius - Self.focusInset, 0), style: .continuous)
                .strokeBorder(Self.focusCream, lineWidth: 1.5)
                .padding(Self.focusInset)
                .allowsHitTesting(false)
        }
    }

    private func register() {
        control.register(id: rowID, order: order, activate: activate, adjust: adjust)
    }
}

extension View {
    /// 把一行登记为设置页手柄可聚焦行；control 为 nil（未注入手柄
    /// 控制，如主页帮助页复用帮助卡时）则原样返回、零行为变化
    @ViewBuilder
    func lcSettingsFocusable(
        control: LCSettingsGamepadControl?,
        rowID: String,
        order: Double,
        registrationKey: String = "",
        ringStyle: LCSettingsFocusRingStyle = .cardRow,
        activate: @escaping () -> Void,
        adjust: ((Int) -> Void)? = nil
    ) -> some View {
        if let control {
            modifier(LCSettingsFocusableModifier(
                control: control,
                rowID: rowID,
                order: order,
                registrationKey: registrationKey,
                ringStyle: ringStyle,
                activate: activate,
                adjust: adjust
            ))
        } else {
            self
        }
    }
}
