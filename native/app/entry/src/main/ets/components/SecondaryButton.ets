import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 次级按钮 —— 对齐 mybooks_ohos 的 SecondaryButton。
 *
 * 规格：浅底 `brand_primary_light` + 品牌色文字；1vp 边框（圆角写在 border 里，
 * 否则 `.border()` 会把 `borderRadius` 重置为直角）；无投影；高 48vp（`compact` 时 40vp）。
 */
@Component
export struct SecondaryButton {
  @Prop label: string = '';
  @Prop buttonEnabled: boolean = true;
  /**
   * 异步进行中：变淡并忽略点击，但**保持可聚焦**。
   * 不能用 `.enabled(false)` 表示 loading —— 禁用组件退出焦点树，电视上整页遥控器随即失灵
   * （同 PrimaryButton.busy 的说明）。
   */
  @Prop busy: boolean = false;
  @Prop fullWidth: boolean = true;
  @Prop compact: boolean = false;
  /** 供焦点控制器 requestFocus 使用的组件 id（电视上把光标放到次级按钮） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};

  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private horizontalPadding(): number {
    if (this.fullWidth) {
      return 16;
    }
    return this.compact ? 20 : 24;
  }

  build() {
    Button(this.label, { type: ButtonType.Normal, stateEffect: false })
      .id(this.controlId)
      .height(this.compact ? ThemeConstants.BUTTON_HEIGHT_COMPACT : ThemeConstants.BUTTON_HEIGHT)
      .fontSize(this.compact ? ThemeConstants.BODY_MEDIUM : ThemeConstants.TITLE_MEDIUM)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.colors().brandPrimary)
      .enabled(this.buttonEnabled)
      .opacity(this.buttonEnabled && !this.busy ? 1 : 0.55)
      .width(this.fullWidth ? '100%' : undefined)
      .padding({ left: this.horizontalPadding(), right: this.horizontalPadding() })
      .backgroundColor(this.colors().brandPrimaryLight)
      .border({
        width: this.focusedRing ? TvMode.focusRingWidth() : 1,
        color: this.focusedRing ? this.colors().brandPrimary : ThemeConstants.withAlpha(this.colors().brandPrimary, 0.4),
        radius: ThemeConstants.BUTTON_RADIUS
      })
      // 可聚焦：遥控器要能把光标移到次级按钮上（更换服务器/取消这类操作）
      .focusable(true)
      .stateStyles({
        pressed: {
          .backgroundColor(this.colors().brandPrimaryLightPressed)
        }
      })
      .onFocus(() => {
        TvMode.trace(`focus:${this.controlId}`); // TEMP-DIAG
        this.focusedRing = true;
      })
      .onBlur(() => {
        TvMode.trace(`blur:${this.controlId}`); // TEMP-DIAG
        this.focusedRing = false;
      })
      .onClick(() => {
        if (this.buttonEnabled && !this.busy) {
          this.onTap();
        }
      })
      // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
      .onKeyEvent((event: KeyEvent) => {
        const handled: boolean = TvMode.handleConfirmKey(event, () => {
          if (this.buttonEnabled && !this.busy) {
            this.onTap();
          }
        });
        if (handled) {
          event.stopPropagation();
        }
      });
  }
}
