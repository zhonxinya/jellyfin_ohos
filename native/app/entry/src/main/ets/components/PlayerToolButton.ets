import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 播放页工具按钮（图标 + 文字），对齐主流播放器（Infuse/iina）底部"工具行"的形态。
 *
 * 为什么不用通用的 `ChipButton`：
 * - 播放页的控件浮在**视频画面**之上，底色必须是半透明覆盖色（`overlayControl`）而不是
 *   卡片底（`cardBackground`）—— 后者在明亮画面上是一块突兀的白块，在暗画面上又会"糊"成一片；
 * - 播放页需要"图标在上、文字在下"的纵向排布（一眼可辨、又不占横向空间），
 *   `ChipButton` 是纯文字横排。
 *
 * 规格：高度 52vp（≥48vp 触达标准）、圆角 12vp、图标 20vp、文字 11vp；
 * 选中态用品牌色实底（与 `ChipButton` 的选中语义一致，便于用户形成稳定预期）。
 *
 * ## 电视上的焦点结构（与 `SettingCell` / `AppIconButton` 同一套做法）
 *
 * 原来是 `Button({ type: ButtonType.Normal }) { Row{图标+文字} }` 直接挂 focusable ——
 * 本平台只把「文字标签 Button」登记为焦点目标，这种"自定义子节点 Button"在
 * `if (showControls)` 这类条件渲染的覆盖层里**不进焦点树**（requestFocus 不报错、
 * onFocus 永不触发），v1001141 实测整个工具行遥控器不可达，音轨/字幕切换走不通。
 * 电视上改为叠层：内容画在底层（不参与焦点），上面盖一个透明的 `Button(' ')` 焦点层，
 * id / 焦点环 / 确定键都挂在焦点层上。焦点层尺寸取内容实测值（`bodySize`）——
 * 写 `'100%'` 会在自适应宽度的 `Flex` 换行布局里反向撑坏父容器（SettingCell 同一坑）。
 *
 * 手机上不叠层：整个按钮就是普通 Button（保持原有触屏行为与按下反馈）。
 */
@Component
export struct PlayerToolButton {
  @Prop icon: Resource = $r('sys.symbol.circle');
  /** 是否显示图标（纯文字按钮如「软解」传 false） */
  @Prop showIcon: boolean = true;
  @Prop label: string = '';
  @Prop selected: boolean = false;
  /** 无底色变体：用于不希望有底块的位置 */
  @Prop transparent: boolean = false;
  /**
   * 最小宽度（vp）；0 = 不设下限（按内容自适应）。
   *
   * 为什么要它：播放页底部工具行用 `Flex` 换行排布，各按钮按内容自适应宽度 ——
   * 纯文字按钮（如「软解」，无图标）比带图标的窄 40vp 以上，换行后两行长度差距明显
   * （设备实测：第一行 294vp、第二行 220vp），观感参差。
   * 给一个统一下限后，同一行内按钮宽度接近，换行也显得整齐。
   */
  @Prop minWidth: number = 0;
  /** 供 `TvMode.requestFocus` 使用的控件 id（电视上页面按 id 直达该按钮） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};
  /** 焦点环显式状态（stateStyles.focused 本平台只加不清，见 MediaCard.focusedRing） */
  @State private focusedRing: boolean = false;
  /**
   * 内容层实测尺寸（vp）：电视焦点层透明按钮的尺寸来源。
   * 按钮宽度按内容自适应（图标+文字+padding），不能写死也不能 '100%'，
   * 只能量出来再盖上去（同 SettingCell.bodyHeight 的结论，多量一个宽度）。
   */
  @State private bodyWidth: number = 0;
  @State private bodyHeight: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * 名字不能叫 `background()`：ArkUI 自定义组件继承自 `CustomComponent`，
   * 而 `background` 是它已有的通用属性方法（同名会被编译器判定为"类型不兼容的重写"，
   * 报 10505001）。同理 `brightness`、`width` 等通用属性名都不能用作成员名。
   */
  private resolvedBackground(): string {
    if (this.selected) {
      return this.colors().brandPrimary;
    }
    return this.transparent ? '#00000000' : this.colors().overlayControl;
  }

  private foreground(): string {
    if (this.selected) {
      return this.colors().onBrand;
    }
    return this.colors().onOverlay;
  }

  private labelColor(): string {
    if (this.selected) {
      return this.colors().onBrand;
    }
    return this.colors().onOverlayMuted;
  }

  private buttonMinHeight(): number {
    return TvMode.isTv() ? TvMode.sz(48) : 48;
  }

  /** 内容（图标 + 文字），手机与电视共用，只是外层容器形态不同 */
  @Builder
  ToolFace() {
    Row({ space: 6 }) {
      if (this.showIcon) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.ICON_LARGE)
          .fontColor([this.foreground()])
      }
      Text(this.label)
        .fontSize(ThemeConstants.LABEL_SMALL)
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.labelColor())
        .maxLines(1)
    }
    .alignItems(VerticalAlign.Center)
  }

  build() {
    if (TvMode.isTv()) {
      Stack({ alignContent: Alignment.TopStart }) {
        // ① 视觉层（不参与焦点）：底色 + 焦点环 + 外发光
        // 电视上按 1.4 放大（67vp）：3 米观距下 48vp 的按钮落点半径不足，
        // 放大后图标与文字在同一观距下的可辨性明显更好
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          this.ToolFace()
        }
        .height(this.buttonMinHeight())
        .constraintSize(this.minWidth > 0
          ? { minWidth: this.minWidth, minHeight: this.buttonMinHeight() }
          : { minHeight: this.buttonMinHeight() })
        .padding({ left: 14, right: 14 })
        .backgroundColor(this.resolvedBackground())
        .border({
          width: this.focusedRing ? TvMode.focusRingWidth() : (this.transparent ? 0 : 0.5),
          color: this.focusedRing || this.selected ? this.colors().brandPrimary : this.colors().divider,
          radius: ThemeConstants.CARD_RADIUS
        })
        // 焦点态外发光：控件压在视频画面上，只靠描边在亮场景里几乎看不出来
        .shadow(this.focusedRing
          ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
          : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
        .animation({ duration: 160, curve: Curve.EaseOut })
        .focusable(false)
        .onAreaChange((_old: Area, now: Area) => {
          const w: number = Number(now.width);
          const h: number = Number(now.height);
          if (w > 0 && Math.abs(w - this.bodyWidth) > 1) {
            this.bodyWidth = w;
          }
          if (h > 0 && Math.abs(h - this.bodyHeight) > 1) {
            this.bodyHeight = h;
          }
        })

        // ② 焦点层：透明标签按钮（本平台唯一会被登记为焦点目标的形态）
        // 不画环也不缩放：焦点反馈全在视觉层（环随内容尺寸与圆角，天然对齐）
        Button(' ')
          .id(this.controlId)
          .width(this.bodyWidth)
          .height(this.bodyHeight)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .borderRadius(ThemeConstants.CARD_RADIUS)
          .focusable(true)
          .onFocus(() => {
            this.focusedRing = true;
          })
          .onBlur(() => {
            this.focusedRing = false;
          })
          .onClick(() => {
            this.onTap();
          })
          // 遥控器确定键：ArkUI-X 不把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.onTap();
            })) {
              event.stopPropagation();
            }
          })
      }
    } else {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        this.ToolFace()
      }
      .height(this.buttonMinHeight())
      .constraintSize(this.minWidth > 0
        ? { minWidth: this.minWidth, minHeight: this.buttonMinHeight() }
        : { minHeight: this.buttonMinHeight() })
      .padding({ left: 14, right: 14 })
      .backgroundColor(this.resolvedBackground())
      .border({
        width: this.focusedRing && TvMode.isTv() ? TvMode.focusRingWidth() : (this.transparent ? 0 : 0.5),
        color: this.focusedRing || this.selected ? this.colors().brandPrimary : this.colors().divider,
        radius: ThemeConstants.CARD_RADIUS
      })
      .shadow(this.focusedRing
        ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
        : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
      .animation({ duration: 160, curve: Curve.EaseOut })
      .stateStyles({
        pressed: {
          .backgroundColor(this.selected
            ? this.colors().brandPrimaryPressed
            : this.colors().surfacePressed)
        }
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
      .focusable(true)
      .onClick(() => {
        this.onTap();
      })
      .onKeyEvent((event: KeyEvent) => {
        if (TvMode.handleConfirmKey(event, () => {
          this.onTap();
        })) {
          event.stopPropagation();
        }
      });
    }
  }
}
