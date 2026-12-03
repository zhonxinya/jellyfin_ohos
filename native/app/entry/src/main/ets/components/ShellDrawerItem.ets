import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 抽屉行（图标 + 文字）—— 从 `MainShell` 的 `DrawerItem` `@Builder` 抽出来的独立组件。
 *
 * 为什么必须抽成组件（与 `ShellTab` 完全同一类问题，两条平台限制都踩中）：
 *
 * 1. **`@Builder` 里生成的节点不登记焦点树** —— 同一个 id 用 `focusControl.requestFocus`
 *    查返回 false，遥控器永远没有落点（外壳页签抽成 `ShellTab` 时已实测确认）；
 * 2. **可聚焦容器（Row/Column）不登记焦点** —— 即使显式 `.focusable(true)` 也一样。
 *
 * 抽屉是电视上唯一的顶层导航入口（顶栏左上角进来），它的每一行都必须能被遥控器选中，
 * 所以此处以 `Button` 为根（真实控件、能登记），内容仍是原来的图标 + 文字，视觉不变。
 *
 * 焦点环改由 `onFocus`/`onBlur` 驱动显式状态位：`stateStyles.focused` 在本平台
 * **只加不清**（见 `MediaCard.focusedRing` 的说明），不能再用。
 */
@Component
export struct ShellDrawerItem {
  /** 供焦点控制器按 id 申请的键（抽屉打开后把光标放到第一行） */
  controlId: string = '';
  icon: Resource = $r('sys.symbol.square_grid_2x2');
  label: string = '';
  onTap: () => void = () => {
  };
  /** 主题变更信号：外壳改主题/强调色时自增，迫使本组件重取令牌 */
  @Prop themeTick: number = 0;
  @State private focused: boolean = false;

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  build() {
    // 根用 `Button` 而不是 `Row`：可聚焦容器不登记焦点（见类注释），
    // `Button` 这类真实控件可以；`.padding(0)` + 透明底保持原有布局与观感。
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: TvMode.sz(14) }) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.ICON_LARGE)
          .fontColor([this.focused ? this.colors().brandPrimary : this.colors().textSecondary])
          .width(TvMode.sz(28))
        Text(this.label)
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontColor(this.colors().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      // 抽屉行高随形态放大：手机上 52vp，电视上 73vp（遥控器落点要够大）
      .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
    }
    .id(this.controlId)
    .key(this.controlId)
    .width('100%')
    .height(TvMode.sz(52))
    .padding(0)
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: TvMode.sz(8)
    })
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onTap();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap();
      })) {
        event.stopPropagation();
      }
    })
  }
}
