import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 危险操作按钮 —— 对齐 mybooks_ohos 的 DangerButton。
 *
 * 规格：`error_light` 浅底 + `error` 文字 + 1vp 描边；高 48vp；圆角写在 border 内；无投影。
 * 用于退出登录、删除等需要二次确认的入口（参考项目配 `AlertDialog` 确认）。
 */
@Component
export struct DangerButton {
  @Prop label: string = '';
  @Prop buttonEnabled: boolean = true;
  /** 异步进行中：变淡并忽略点击，但保持可聚焦（同 PrimaryButton.busy） */
  @Prop busy: boolean = false;
  @Prop fullWidth: boolean = true;
  /** 紧凑高度（列表行内的小按钮用；48 → 40vp） */
  @Prop compact: boolean = false;
  /** 供焦点控制器 requestFocus 使用的组件 id */
  @Prop controlId: string = '';
  onTap: () => void = () => {};

  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button(this.label, { type: ButtonType.Normal, stateEffect: false })
      .id(this.controlId)
      .height(this.compact ? ThemeConstants.BUTTON_HEIGHT_COMPACT : ThemeConstants.BUTTON_HEIGHT)
      .fontSize(this.compact ? ThemeConstants.BODY_MEDIUM : ThemeConstants.TITLE_MEDIUM)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.colors().error)
      .enabled(this.buttonEnabled)
      .opacity(this.buttonEnabled && !this.busy ? 1 : 0.55)
      .width(this.fullWidth ? '100%' : undefined)
      .padding({ left: this.fullWidth ? 16 : 20, right: this.fullWidth ? 16 : 20 })
      .backgroundColor(this.colors().errorLight)
      .border({
        width: this.focusedRing && TvMode.isTv() ? TvMode.focusRingWidth() : 1,
        color: this.focusedRing && TvMode.isTv() ? this.colors().error : ThemeConstants.withAlpha(this.colors().error, 0.2),
        radius: ThemeConstants.BUTTON_RADIUS
      })
      // 可聚焦：退出登录、删除等危险操作入口也要能被遥控器选中
      .focusable(true)
      .stateStyles({
        pressed: {
          .backgroundColor(this.colors().errorLightPressed)
        }
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
      .onClick(() => {
        if (this.buttonEnabled && !this.busy) {
          this.onTap();
        }
      })
      // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
      .onKeyEvent((event: KeyEvent) => {
        if (TvMode.handleConfirmKey(event, () => {
          if (this.buttonEnabled && !this.busy) {
            this.onTap();
          }
        })) {
          event.stopPropagation();
        }
      });
  }
}
