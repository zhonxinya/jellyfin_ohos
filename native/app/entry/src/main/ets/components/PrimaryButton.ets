import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 主按钮 —— 对齐 mybooks_ohos 的 PrimaryButton。
 *
 * 规格：实心 `brand_primary` + `on_brand` 文字；高 48vp；圆角 12vp（不是胶囊）；
 * 字号 16 / Medium；投影 `radius 10 / offsetY 4`（品牌色微光）；
 * 禁用态 `.enabled(false)` + `opacity 0.55`（不换色）；按下态换 `brand_primary_pressed`。
 * 非全宽时给足左右内边距（24vp），否则文字会顶到圆角。
 */
@Component
export struct PrimaryButton {
  /** 文案既支持普通字符串，也支持 `$r('app.string.*')` 资源 */
  @Prop label: ResourceStr = '';
  @Prop buttonEnabled: boolean = true;
  /**
   * 异步进行中（如「登录中…」）：变淡并忽略点击，但**保持可聚焦**。
   *
   * 不能改用 `.enabled(false)` 表示 loading：禁用组件在 ArkUI 焦点系统里不可聚焦，
   * 正停在按钮上的光标会被清空 —— 电视上表现为"点一次登录，请求回来前整页遥控器失灵"
   * （没有焦点节点时方向键与确定键都无处可去）。等请求结束按钮重新启用也不会自动回焦。
   */
  @Prop busy: boolean = false;
  @Prop fullWidth: boolean = true;
  /** 供焦点控制器 requestFocus 使用的组件 id（电视上把光标放到主按钮） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};

  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button(this.label, { type: ButtonType.Normal, stateEffect: false })
      .id(this.controlId)
      .height(ThemeConstants.BUTTON_HEIGHT)
      .fontSize(ThemeConstants.TITLE_MEDIUM)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.colors().onBrand)
      .enabled(this.buttonEnabled)
      .opacity(this.buttonEnabled && !this.busy ? 1 : 0.55)
      .width(this.fullWidth ? '100%' : undefined)
      .padding({ left: this.fullWidth ? 16 : 24, right: this.fullWidth ? 16 : 24 })
      .borderRadius(ThemeConstants.BUTTON_RADIUS)
      .backgroundColor(this.colors().brandPrimary)
      .shadow({
        radius: 10,
        color: this.colors().buttonShadow,
        offsetX: 0,
        offsetY: 4
      })
      // 可聚焦：遥控器要能把光标放到主按钮上（登录/同意/播放这类主操作）
      .focusable(true)
      .stateStyles({
        pressed: {
          .backgroundColor(this.colors().brandPrimaryPressed)
        }
      })
      // 焦点环用 textPrimary（深色主题=白、浅色=黑），在品牌色底上才看得见。
      // 不用 stateStyles.focused：本平台只加不清（见 MediaCard.focusedRing 注释）。
      .border({
        width: this.focusedRing ? TvMode.focusRingWidth() : 0,
        color: this.colors().textPrimary,
        radius: ThemeConstants.BUTTON_RADIUS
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
