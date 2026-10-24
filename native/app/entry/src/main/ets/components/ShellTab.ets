import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 底部页签项（图标 + 文字）。
 *
 * 为什么是一个独立 `@Component` 而不再是外壳里的 `@Builder`：
 * ArkUI-X 的 Android 引擎上，**`@Builder` 内生成的节点不会登记到焦点树** ——
 * 实测同一个 id 用 `focusControl.requestFocus` 查，build() 里的根节点命中（true），
 * `@Builder` 里的页签一律查不到（false），于是遥控器永远没有落点。
 * 改成独立组件后节点由组件自己的 build() 生成，与 `PrimaryButton` 一类可聚焦控件同构。
 *
 * 焦点环也不走 `stateStyles.focused`：该样式在本平台**只加不清**（多张卡会同时亮框），
 * 改由 `onFocus`/`onBlur` 驱动本组件的 `focused` 状态位。
 */
@Component
export struct ShellTab {
  /** 页签下标（外壳用它切换页面） */
  index: number = 0;
  /** 是否是当前选中页签（决定图标/文字颜色） */
  selected: boolean = false;
  /** 供焦点控制器按 id 申请的键：外壳在装载后把光标放到当前页签上 */
  controlId: string = '';
  icon: Resource = $r('sys.symbol.square_grid_2x2');
  label: ResourceStr = '';
  onSelect: () => void = () => {
  };
  /** 拿到焦点时的回调：外壳用它判断"焦点已落位"，从而停止重试申请 */
  onFocused: () => void = () => {
  };
  @State private focused: boolean = false;
  /** 主题变更信号：外壳改主题/强调色时自增，迫使本组件重取令牌 */
  @Prop themeTick: number = 0;

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  build() {
    // 根用 `Button` 而不是 `Column`：实测 ArkUI-X 的 Android 引擎上，
    // 显式 `focusable(true)` 的**容器**（Row/Column）不会被登记成可聚焦目标 ——
    // 同一个 id 用 `focusControl.requestFocus` 查返回 false，遥控器永远落不上去；
    // 而 `Button`（以及 `Text`）这类真实控件可以命中。页签因此包一层无样式的 Button，
    // 内容仍是原来的图标 + 文字。
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Column({ space: TvMode.sz(4) }) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.TAB_ICON)
          .fontColor([this.selected ? this.colors().brandPrimary : this.colors().textSecondary])
        Text(this.label)
          .fontSize(ThemeConstants.TAB_LABEL)
          .fontColor(this.selected ? this.colors().brandPrimary : this.colors().textSecondary)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .id(this.controlId)
    .key(this.controlId)
    .layoutWeight(1)
    .height('100%')
    .borderRadius(TvMode.sz(8))
    .padding(0)
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    .shadow(this.focused ? {
      radius: TvMode.sz(10),
      color: this.colors().brandPrimary,
      offsetX: 0,
      offsetY: 0
    } : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: TvMode.sz(8)
    })
    .onFocus(() => {
      this.focused = true;
      this.onFocused();
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onSelect();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 翻译成"激活"意图，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onSelect();
      })) {
        event.stopPropagation();
      }
    })
  }
}
