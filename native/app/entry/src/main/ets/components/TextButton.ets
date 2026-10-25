import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

export type TextButtonTone = 'brand' | 'danger';

/**
 * 文字按钮 —— 对齐 mybooks_ohos 的 TextButton。
 *
 * 规格：无固定高度、无底色；13fp / Medium；品牌色或错误色；左右各 8vp 内边距；
 * 按下态换成 `surface_pressed`。用于"全部""重试""取消"等轻量入口。
 */
@Component
export struct TextButton {
  @Prop label: string = '';
  @Prop tone: TextButtonTone = 'brand';
  /** 供焦点控制器 requestFocus 使用的组件 id */
  @Prop controlId: string = '';
  onTap: () => void = () => {};
  /**
   * 焦点环显式状态位。为什么不用 `stateStyles.focused`：本平台它**只加不清**
   * （实测 v1001027：遥控器移走后「重试」的框永久残留），与 MediaCard 同一修法。
   */
  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button(this.label, { type: ButtonType.Normal, stateEffect: false })
      .id(this.controlId)
      .fontSize(ThemeConstants.META_MEDIUM)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.tone === 'danger' ? this.colors().error : this.colors().brandPrimary)
      // 焦点态：品牌浅底 + 外发光（原来只有一圈描边，在深色底上"有没有光标"很难一眼判断）
      .backgroundColor(this.focusedRing
        ? (this.tone === 'danger' ? this.colors().errorLight : this.colors().brandPrimaryLight)
        : Color.Transparent)
      .border({
        width: this.focusedRing ? TvMode.focusRingWidth() : 0,
        color: this.tone === 'danger' ? this.colors().error : this.colors().brandPrimary,
        radius: 8
      })
      .shadow(this.focusedRing
        ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
        : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
      .animation({ duration: 160, curve: Curve.EaseOut })
      .padding({ left: 8, right: 8 })
      .focusable(true)
      .stateStyles({
        pressed: {
          .backgroundColor(this.colors().surfacePressed)
        }
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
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
      });
  }
}
