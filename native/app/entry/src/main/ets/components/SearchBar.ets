import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { AppIconButton } from './AppIconButton';

/**
 * 搜索栏 —— 对齐 mybooks_ohos 的 SearchBar。
 *
 * 规格：`Row({ space: 8 })`；40vp 输入框（卡片底 + `divider` 描边 + 12vp 圆角，圆角写在 border 里）
 * 左内边距 16vp；右侧独立的 40vp 品牌色圆形搜索按钮（不是把放大镜塞进输入框做装饰）；
 * 容器左右各 16vp、底部 8vp。
 */
@Component
export struct SearchBar {
  @Prop placeholder: ResourceStr = '搜索';
  @Prop keyword: string = '';
  /** 是否在输入框右侧显示清除按钮（参考项目未提供，本工程保留该交互） */
  @Prop showClear: boolean = false;
  /** 供焦点控制器 requestFocus 使用的输入框 id */
  @Prop inputId: string = '';
  /** 搜索按钮 id（电视上软键盘「完成」后把光标交给它） */
  @Prop submitId: string = '';
  /** 软键盘「完成」/搜索后要聚焦的控件 id（通常传搜索按钮） */
  @Prop nextId: string = '';
  onChange: (value: string) => void = () => {};
  onSearch: () => void = () => {};
  onClear: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Row({ space: 8 }) {
      TextInput({ placeholder: this.placeholder, text: this.keyword })
        .id(this.inputId)
        .layoutWeight(1)
        .height(ThemeConstants.BUTTON_HEIGHT_COMPACT)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .placeholderColor(this.colors().textTertiary)
        .placeholderFont({ size: ThemeConstants.BODY_MEDIUM })
        .backgroundColor(this.colors().cardBackground)
        .caretColor(this.colors().brandPrimary)
        .border({
          width: 1,
          color: this.colors().divider,
          radius: ThemeConstants.BUTTON_RADIUS
        })
        .padding({ left: 16, right: 16 })
        .stateStyles({
          focused: {
            .border({
              width: TvMode.isTv() ? 2 : 1,
              color: this.colors().brandPrimary,
              radius: ThemeConstants.BUTTON_RADIUS
            })
          }
        })
        .onChange((value: string) => {
          this.onChange(value);
        })
        .onSubmit(() => {
          this.onSearch();
          // 电视上软键盘「完成」是离开输入框的确定动作：把光标交回搜索按钮，
          // 否则 TextInput 会继续吞掉方向键，用户走不到下面的结果（见 TvMode）
          TvMode.requestFocus(this.getUIContext(), this.nextId);
        })
      if (this.showClear && this.keyword.length > 0) {
        // 清除按钮：原来用 '✕' 文本字符当图标，改用系统符号
        Button({ type: ButtonType.Circle, stateEffect: false }) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(ThemeConstants.ICON_MEDIUM)
            .fontColor([this.colors().textTertiary])
        }
          .width(32)
          .height(32)
          .padding(0)
          .backgroundColor(Color.Transparent)
          // 可聚焦：遥控器要能选中「清除」
          .focusable(true)
          .stateStyles({
            pressed: {
              .backgroundColor(this.colors().surfacePressed)
            },
            focused: {
              .border({
                width: TvMode.focusRingWidth(),
                color: this.colors().brandPrimary,
                radius: 16
              })
            }
          })
          .onClick(() => {
            this.onClear();
          })
          // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.onClear();
            })) {
              event.stopPropagation();
            }
          })
      }
      AppIconButton({
        icon: $r('sys.symbol.magnifyingglass'),
        variant: 'primary',
        iconSize: 18,
        controlId: this.submitId,
        onTap: () => {
          this.onSearch();
        }
      })
    }
    .width('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }
}
