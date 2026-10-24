import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 设置行 —— 对齐 mybooks_ohos 的 SettingCell。
 *
 * 规格（右侧插槽有严格的优先级链，顺序本身就是约定）：
 *   开关 > 徽标（可再跟 chevron）> 值文本 > chevron
 * - 行高由内容决定：四边 16vp 内边距；标题 16fp `text_primary`，副标题 12fp `text_secondary`；
 * - 行本身透明，由调用方把若干 `SettingCell` 装进一张卡片，并用 0.5vp `Divider` 分隔；
 * - 带开关的行不响应整行点击（避免重复触发）；按下态换 `surface_pressed`。
 *
 * 可选前置图标（`showIcon` + `icon`，默认关闭）：设置页的"进入某个子页"行一直带图标，
 * 而各个设置子页的行没有，两块看起来不像同一套；给"点开选择器/进入子页"的行补上图标即可对齐，
 * 纯开关行保持无图标（否则一列图标反而更吵）。
 */
@Component
export struct SettingCell {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop badgeText: string = '';
  @Prop showChevron: boolean = false;
  @Prop showToggle: boolean = false;
  @Prop toggleOn: boolean = false;
  @Prop showIcon: boolean = false;
  /** 副标题颜色（空 = 用默认的 text_secondary）；活动记录用它按重要级别着色 */
  @Prop subtitleColor: string = '';
  /** 供焦点控制器 requestFocus 使用的组件 id */
  @Prop controlId: string = '';
  icon: Resource | null = null;
  onToggle: (value: boolean) => void = () => {};
  onTap: () => void = () => {};
  /** 是否持有遥控器焦点（`stateStyles.focused` 在本平台只加不清，改用显式状态） */
  @State private focused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    // 根用 `Button`：ArkUI-X 的 Android 引擎只把真实控件登记为焦点目标，
    // 可聚焦容器（Row/Column）不登记 —— 设置页整页由本组件组成，容器根会让遥控器进不了任何一行
    Button({ type: ButtonType.Normal, stateEffect: false }) {
    Row({ space: 12 }) {
      if (this.showIcon && this.icon !== null) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.ICON_MEDIUM)
          .fontColor([this.colors().brandPrimary])
      }
      Column({ space: 4 }) {
        Text(this.title)
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontColor(this.colors().textPrimary)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.subtitleColor.length > 0
              ? this.subtitleColor : this.colors().textSecondary)
            .maxLines(2)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.showToggle) {
        Toggle({ type: ToggleType.Switch, isOn: this.toggleOn })
          .selectedColor(this.colors().brandPrimary)
          // 开关由整行接收遥控器焦点：两个焦点停靠点会让 D-pad 在同一行里多按一次
          .focusable(false)
          .onChange((value: boolean) => {
            this.onToggle(value);
          })
      } else if (this.badgeText.length > 0) {
        Text(this.badgeText)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(Color.White)
          .backgroundColor(this.colors().brandPrimary)
          .borderRadius(ThemeConstants.BADGE_RADIUS)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
        if (this.showChevron) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(ThemeConstants.ICON_SMALL)
            .fontColor([this.colors().textTertiary])
        }
      } else if (this.valueText.length > 0) {
        Text(this.valueText)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          .fontColor(this.colors().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      } else if (this.showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(ThemeConstants.ICON_SMALL)
          .fontColor([this.colors().textTertiary])
      }
    }
    .width('100%')
    }
    .width('100%')
    .padding(ThemeConstants.PAGE_PADDING)
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    .borderRadius(8)
    // 可聚焦：设置页整页由 SettingCell 组成，不可聚焦的话遥控器进不了任何一行
    .focusable(true)
    .id(this.controlId)
    // 焦点态由 onFocus/onBlur 显式驱动（`stateStyles.focused` 在本平台只加不清）
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: 8
    })
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      if (!this.showToggle) {
        this.onTap();
      }
    })
    // 遥控器确定键：开关行就地切换，其余行等同点击（ArkUI-X 不把 DPAD_CENTER 交给 onClick）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        if (this.showToggle) {
          this.onToggle(!this.toggleOn);
        } else {
          this.onTap();
        }
      })) {
        event.stopPropagation();
      }
    });
  }
}
