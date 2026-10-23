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

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button(this.label, { type: ButtonType.Normal, stateEffect: false })
      .id(this.controlId)
      .fontSize(ThemeConstants.META_MEDIUM)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.tone === 'danger' ? this.colors().error : this.colors().brandPrimary)
      .backgroundColor(Color.Transparent)
      .padding({ left: 8, right: 8 })
      // 可聚焦：弹层里的「取消 / 重试 / 查看全部」也要能被遥控器选中
      .focusable(true)
      .stateStyles({
        pressed: {
          .backgroundColor(this.colors().surfacePressed)
        },
        focused: {
          .border({
            width: TvMode.focusRingWidth(),
            color: this.tone === 'danger' ? this.colors().error : this.colors().brandPrimary,
            radius: 8
          })
        }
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
