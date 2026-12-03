import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

export type AppIconVariant = 'ghost' | 'soft' | 'primary' | 'surface';

/**
 * 圆形图标按钮 —— 对齐 mybooks_os 的 IconCircleButton。
 *
 * 用法约定（参考项目规则）：
 * - 顶栏返回/搜索/更多等图标入口统一用 40vp 圆形按钮（`ButtonType.Circle`）；
 * - 按下反馈只用 `stateStyles.pressed` 换底色，按钮本身 `stateEffect: false`，不做缩放/水波纹；
 * - 阴影只出现在 `surface` 变体上（浮起的小圆按钮），其余变体显式声明零阴影。
 *
 * 与参考项目的差异：颜色来自运行时主题（`AppViewModel.colors()`），
 * 以便保留本工程的应用内明暗切换与强调色。
 */
@Component
export struct AppIconButton {
  @Prop icon: Resource = $r('sys.symbol.circle');
  @Prop variant: AppIconVariant = 'ghost';
  @Prop iconSize: number = 20;
  @Prop buttonSize: number = ThemeConstants.ICON_BUTTON_SIZE;
  /** 显式覆盖图标色（不传则按 variant 解析） */
  @Prop iconColorOverride: string = '';
  /** 显式覆盖底色（不传则按 variant 解析） */
  @Prop backgroundOverride: string = '';
  /** 供焦点控制器 requestFocus 使用的组件 id（电视上把光标放到该按钮） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};
  /** 焦点环显式状态（stateStyles.focused 本平台只加不清，见 MediaCard.focusedRing） */
  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private resolvedIconColor(): string {
    if (this.iconColorOverride.length > 0) {
      return this.iconColorOverride;
    }
    const c: ThemeColors = this.colors();
    if (this.variant === 'primary') {
      return c.onBrand;
    }
    if (this.variant === 'soft') {
      return c.brandPrimary;
    }
    return c.textPrimary;
  }

  private resolvedBackground(): string {
    if (this.backgroundOverride.length > 0) {
      return this.backgroundOverride;
    }
    const c: ThemeColors = this.colors();
    if (this.variant === 'primary') {
      return c.brandPrimary;
    }
    if (this.variant === 'soft') {
      return c.brandPrimaryLight;
    }
    if (this.variant === 'surface') {
      return c.cardBackground;
    }
    return '#00000000';
  }

  private pressedBackground(): string {
    const c: ThemeColors = this.colors();
    if (this.variant === 'primary') {
      return c.brandPrimaryPressed;
    }
    if (this.variant === 'soft') {
      return c.brandPrimaryLightPressed;
    }
    return c.surfacePressed;
  }

  build() {
    /*
     * 电视上改用「视觉层 + 透明标签按钮焦点层」的叠层结构。
     *
     * 原因（TV55 模拟器对照实验）：引擎只把「文字标签 Button」登记为焦点目标；
     * `Button({type}) { SymbolGlyph }` 这种自定义子节点 Button 在压栈页里拿不到焦点
     * （requestFocus 不报错、onFocus 永不触发）—— 表现就是"进入二级页后遥控器完全没反应"，
     * 因为页头的返回键是整页唯一的初始焦点锚点。
     */
    Stack({ alignContent: Alignment.Center }) {
      Button({ type: ButtonType.Circle, stateEffect: false }) {
        SymbolGlyph(this.icon)
          .fontSize(this.iconSize)
          .fontColor([this.resolvedIconColor()])
      }
      .width(this.buttonSize)
      .height(this.buttonSize)
      .padding(0)
      .backgroundColor(this.resolvedBackground())
      .shadow(this.variant === 'surface'
        ? { radius: 8, color: '#14000000', offsetX: 0, offsetY: 2 }
        : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
      // 视觉层不参与焦点（焦点交给上层透明按钮）
      .focusable(false)

      if (TvMode.isTv()) {
        Button(' ')
          .id(this.controlId)
          .width(this.buttonSize)
          .height(this.buttonSize)
          .backgroundColor(Color.Transparent)
          .borderRadius(this.buttonSize / 2)
          .border({
            width: this.focusedRing ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: this.buttonSize / 2
          })
          .animation({ duration: 160, curve: Curve.EaseOut })
          .onFocus(() => {
            this.focusedRing = true;
          })
          .onBlur(() => {
            this.focusedRing = false;
          })
          .onClick(() => {
            this.onTap();
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.onTap();
            })) {
              event.stopPropagation();
            }
          })
      }
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .width(this.buttonSize)
    .height(this.buttonSize)
    // 手机端整块可点（电视由上层透明按钮接管）
    .onClick(() => {
      if (!TvMode.isTv()) {
        this.onTap();
      }
    });
  }
}
