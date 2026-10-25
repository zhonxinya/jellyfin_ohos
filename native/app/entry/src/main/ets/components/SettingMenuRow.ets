import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 设置页「进入子页 / 执行动作」行 —— **独立 @Component**。
 *
 * 为什么必须抽成组件（本轮 TV 修复的核心）：
 * 原先它是 `SettingsPage` 里的 `@Builder MenuTile`，根节点是可聚焦容器 `Row`。
 * 本平台有两条实测结论（见 `ShellTab` / `MediaCard` 注释）：
 *   1. `@Builder` 内生成的节点**不登记焦点树**；
 *   2. 显式 `focusable(true)` 的**容器**（Row/Column）同样不登记，只有 `Button` 这类真实控件可以。
 * 两条同时命中 —— 电视上遥控器按方向键根本进不了设置页（模拟器与 TCL 实机都复现：
 * 在设置页反复按 DOWN，画面完全不动），整页只有手机触屏可用。
 *
 * 焦点环由 `onFocus`/`onBlur` 驱动显式状态（`stateStyles.focused` 在本平台只加不清），
 * 并叠加品牌外发光，与媒体卡片/页签同一套光标语言。
 */
@Component
export struct SettingMenuRow {
  icon: Resource = $r('sys.symbol.chevron_right');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  /** 供焦点控制器 requestFocus 使用的 id（设置页进页时把光标放到第一行） */
  @Prop controlId: string = '';
  /**
   * 是否在自身 onAppear 时申请焦点。
   *
   * 为什么由**行自己**申请而不是页面在 @Watch 里申请：本平台实测，父级在页签切换
   * 回调里 requestFocus 会返回 HIT 却不让焦点驻留（假性成功），而"节点自己 onAppear
   * 时申请"是详情页播放键、网格首卡、空态按钮一致有效的模式。
   */
  @Prop autoFocus: boolean = false;
  onTap: () => void = () => {};
  /**
   * 拿到焦点时回报自身 id。
   *
   * 页面用它做**确认式申请**：本平台 `requestFocus` 会返回 HIT 却不让焦点真正驻留
   * （「假性成功」，见 TvMode 里 requestCardFocusOnce 的说明），只能靠 onFocus 回报判断。
   */
  onRowFocus: (id: string) => void = (_id: string) => {};
  @State private focused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    // 根必须是 Button：容器不登记焦点（见文件头说明）
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: TvMode.sz(12) }) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.ICON_LARGE)
          .fontColor([this.focused ? this.colors().brandPrimary : this.colors().textSecondary])
          .width(TvMode.sz(28))
        Column({ space: 3 }) {
          Text(this.title)
            .fontSize(ThemeConstants.TITLE_MEDIUM)
            .fontColor(this.colors().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(ThemeConstants.ICON_MEDIUM)
          .fontColor([this.focused ? this.colors().brandPrimary : this.colors().textTertiary])
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .id(this.controlId)
    .width('100%')
    // 行内边距：电视 20/32（行高约 116vp，比原来的 140 紧凑一档，一屏能多放一行）；
    // 手机保持 16/16 的旧观感
    .padding({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      top: TvMode.isTv() ? 20 : 16,
      bottom: TvMode.isTv() ? 20 : 16
    })
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: TvMode.sz(8)
    })
    .shadow(this.focused
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor, 14)
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .animation({ duration: 160, curve: Curve.EaseOut })
    .focusable(true)
    .onAppear(() => {
      if (this.autoFocus && TvMode.isTv()) {
        TvMode.requestFocus(this.getUIContext(), this.controlId);
      }
    })
    .onFocus(() => {
      this.focused = true;
      this.onRowFocus(this.controlId);
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onTap();
    })
    // 遥控器确定键：ArkUI-X 不把 DPAD_CENTER 交给 onClick
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap();
      })) {
        event.stopPropagation();
      }
    })
  }
}
