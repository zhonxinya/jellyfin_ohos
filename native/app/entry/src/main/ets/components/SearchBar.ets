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
  /** 方向键 DOWN 要去的控件 id（电视上把光标从输入框交给下方筛选/结果） */
  @Prop downId: string = '';
  onChange: (value: string) => void = () => {};
  onSearch: () => void = () => {};
  onClear: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 输入框/清除按钮焦点态（stateStyles.focused 本平台只加不清，显式驱动） */
  @State private inputFocused: boolean = false;
  @State private clearFocused: boolean = false;

  build() {
    Row({ space: 8 }) {
      // 非受控：不传 text（理由见 ServerPage 的说明）
      TextInput({ placeholder: this.placeholder })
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
          width: this.inputFocused && TvMode.isTv() ? 2 : 1,
          color: this.inputFocused && TvMode.isTv() ? this.colors().brandPrimary : this.colors().divider,
          radius: ThemeConstants.BUTTON_RADIUS
        })
        .padding({ left: 16, right: 16 })
        .onFocus(() => {
          this.inputFocused = true;
        })
        .onBlur(() => {
          this.inputFocused = false;
        })
        .onChange((value: string) => {
          this.onChange(value);
        })
        // 遥控器 DOWN：TextInput 把方向键用于移动光标，焦点进了输入框就出不去，
        // 下方的类型筛选与结果全都够不到。这里把 DOWN 改成"聚焦下方控件"（见 TvMode）。
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '', this.downId)) {
            event.stopPropagation();
            return;
          }
          // 回车/确定键 = 执行搜索并把光标交回搜索按钮。
          // 这里刻意**不用 onSubmit**：onSubmit 的回调在页面重建后会悬空，
          // 引擎再次触发时必崩（见 TvMode.handleInputEnterKey 的说明）。
          if (TvMode.handleInputEnterKey(event, () => {
            this.onSearch();
            TvMode.requestFocus(this.getUIContext(), this.nextId);
          })) {
            event.stopPropagation();
          }
        })
      if (this.showClear) {
        // 清除按钮常驻：keyword 只在提交搜索后才会更新，若按"有内容才显示"，
        // 输入过程中按钮不出现，电视上位置会跳变、焦点也会跟着乱跳。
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
            }
          })
          .border({
            width: this.clearFocused ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: 16
          })
          .onFocus(() => {
            this.clearFocused = true;
          })
          .onBlur(() => {
            this.clearFocused = false;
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
