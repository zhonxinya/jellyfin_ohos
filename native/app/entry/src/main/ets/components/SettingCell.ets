import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 设置行 —— 对齐 mybooks_ohos 的 SettingCell。
 *
 * 规格（右侧插槽有严格的优先级链，顺序本身就是约定）：
 *   开关 > 徽标（可再跟 chevron）> 值文本 > chevron
 * - 行高由内容决定：电视四边 20/32、手机四边 32；标题 16fp `text_primary`，副标题 12fp `text_secondary`；
 * - 行本身透明，由调用方把若干 `SettingCell` 装进一张卡片，并用 0.5vp `Divider` 分隔；
 * - 带开关的行不响应整行点击（避免重复触发）；按下态换 `surface_pressed`。
 *
 * ## 电视上的焦点结构（本平台实测约束）
 *
 * 引擎只把「文字标签 Button」登记为焦点目标；`Button({type}) { 自定义子节点 }` 在
 * 设置页这类页面里拿不到焦点（`requestFocus` 不报错、`onFocus` 永不触发）。
 * 而本组件的内容是「图标 + 两行文字 + 右侧开关/徽标」，标签 Button 表达不了，
 * 所以电视上采用**叠层**：内容画在底层（不参与焦点），上面盖一个透明的
 * `Button(' ')` 作为焦点层（焦点环、按下底色都画在这一层）。
 *
 * 手机上不叠层：整行就是一个普通按钮的点击区（保持原有触屏行为，避免透明层挡掉
 * 行内 `Toggle` 的手势）。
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
  /**
   * 整行点击。**必须带当前值文本**：本平台父组件重渲染不会刷新子组件的普通成员，
   * 调用方闭包里捕获的旧状态会一直是首次构建时的值（实测：字幕模式循环切换永远只
   * 跳到同一个选项）。`valueText` 是 `@Prop`，会随父级更新，用它反查当前下标才准确。
   */
  onTap: (valueText: string) => void = () => {};
  /** 是否持有遥控器焦点（`stateStyles.focused` 在本平台只加不清，改用显式状态） */
  @State private focused: boolean = false;
  /**
   * 行内容实测高度（vp）。
   *
   * 焦点层是盖在内容上的透明按钮，若直接写 `height('100%')` 会反向撑高父容器
   * （实测：音频子页一行被拉成整屏高）。这里先由内容 `onAreaChange` 量出高度，
   * 再把它赋给焦点层 —— 焦点层高度恒等于内容高度，且不再参与父级测量。
   */
  @State private bodyHeight: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 行内容：左侧（可选图标 + 标题/副标题）+ 右侧插槽 */
  @Builder
  CellBody() {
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
    // 电视纵向内边距 20（行高 ≈116vp）：32 会让每行 140vp 高，1080p 一屏只放得下 4 行，
    // 而电视遥控器上下翻页成本比手机高得多。横向仍按页面留白走。
    .padding({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      top: TvMode.isTv() ? 20 : ThemeConstants.PAGE_PADDING,
      bottom: TvMode.isTv() ? 20 : ThemeConstants.PAGE_PADDING
    })
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    // 焦点环/发光画在行内容上：尺寸天然等于行高，不会被卡片 clip 裁掉
    .borderRadius(8)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: 8
    })
    .shadow(this.focused
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor, 14)
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .animation({ duration: 160, curve: Curve.EaseOut })
    .onAreaChange((_old: Area, now: Area) => {
      const h: number = Number(now.height);
      if (h > 0 && Math.abs(h - this.bodyHeight) > 1) {
        this.bodyHeight = h;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.CellBody()

      if (TvMode.isTv()) {
        // 焦点层：透明标签按钮（本平台唯一会被登记为焦点目标的形态）
        Button(' ')
          .id(this.controlId)
          .width('100%')
          // 高度取内容实测值（见 bodyHeight 注释）：不写 '100%'，避免循环撑高
          .height(this.bodyHeight)
          .backgroundColor(Color.Transparent)
          .borderRadius(8)
          // 显式 focusable：与 SettingsTile 保持一致（本平台只有文字标签 Button 进焦点树）
          .focusable(true)
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onClick(() => {
            // 开关行也让确定键/点击生效：电视上 Toggle 在焦点层下面，摸不到；
            // ENTER 走的是平台默认点击，DPAD_CENTER 走下面的 onKeyEvent，两条路都覆盖
            if (this.showToggle) {
              this.onToggle(!this.toggleOn);
            } else {
              this.onTap(this.valueText);
            }
          })
          // 遥控器确定键：开关行就地切换，其余行等同点击（ArkUI-X 不把 DPAD_CENTER 交给 onClick）
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              if (this.showToggle) {
                this.onToggle(!this.toggleOn);
              } else {
                this.onTap(this.valueText);
              }
            })) {
              event.stopPropagation();
            }
          })
      }
    }
    .width('100%')
    .borderRadius(8)
    // 手机端整行可点（电视由上层透明按钮接管，这里不重复触发）
    .onClick(() => {
      if (!TvMode.isTv() && !this.showToggle) {
        this.onTap(this.valueText);
      }
    })
  }
}
