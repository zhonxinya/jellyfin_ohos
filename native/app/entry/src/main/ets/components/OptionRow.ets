import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 单选行（选项列表、日期格式、图片命名约定等弹层里的一行）。
 *
 * 为什么单独抽组件：这些行原来是 `Column().onClick()` —— 鼠标/触摸能点，
 * 但在电视上**根本进不了焦点树**，遥控器打开弹层后寸步难行。
 * 本平台只把「文字标签 Button」登记为焦点目标，所以外壳用 Button + 显式焦点环，
 * 内部文字/勾选图标只做视觉。
 */
@Component
export struct OptionRow {
  @Prop label: string = '';
  /** 第二行小字说明（可选） */
  @Prop hint: string = '';
  @Prop selected: boolean = false;
  /** 供焦点控制器 requestFocus 使用 */
  @Prop controlId: string = '';
  onTap: () => void = () => {};

  @State private focused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row() {
        Column({ space: 2 }) {
          Text(this.label)
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontColor(this.colors().textPrimary)
            .width('100%')
          if (this.hint.length > 0) {
            Text(this.hint)
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
              .width('100%')
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        if (this.selected) {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(ThemeConstants.ICON_SMALL)
            .fontColor([this.colors().brandPrimary])
        }
      }
      .width('100%')
      .padding({ top: 10, bottom: 10 })
    }
    .id(this.controlId)
    .width('100%')
    .padding(0)
    .backgroundColor(Color.Transparent)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: 8
    })
    .focusable(true)
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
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
