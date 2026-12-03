import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 区块标题 —— 对齐 mybooks_ohos 的 SectionTitle（**全站唯一的区块标题实现**）。
 *
 * 规格：左侧 4×16vp 品牌色竖条（圆角 2）+ 17fp / Medium 标题 + 可选右侧动作文字（13fp 品牌色）；
 * 容器左右各 16vp，上 12vp 下 8vp——这是参考项目的"区块节奏"。
 *
 * 兼容层说明：旧的 `SectionHeader` 已改为薄壳，内部渲染本组件；
 * `showAction` 用于承接旧的 `showMore`（显示「查看全部」类动作文字）。
 * 新代码请直接用本组件。
 */
@Component
export struct SectionTitle {
  /** 标题：接受纯文本，也接受 `$r('app.string.*')` 资源 */
  @Prop title: ResourceStr = '';
  /** 动作文字；留空且 `showAction` 为真时回退到「查看全部」 */
  @Prop actionLabel: ResourceStr = '';
  /** 是否显示右侧动作文字（承接旧 SectionHeader.showMore） */
  @Prop showAction: boolean = false;
  onAction: () => void = () => {};
  /** 动作按钮是否持焦（显式状态驱动焦点环，stateStyles.focused 本平台只加不清） */
  @State private actionFocused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 动作文字是否可见：显式打开，或直接给了非空 actionLabel */
  private hasAction(): boolean {
    if (this.showAction) {
      return true;
    }
    return typeof this.actionLabel === 'string' && (this.actionLabel as string).length > 0;
  }

  private resolvedActionLabel(): ResourceStr {
    if (typeof this.actionLabel === 'string' && (this.actionLabel as string).length === 0) {
      return $r('app.string.view_all');
    }
    return this.actionLabel;
  }

  build() {
    Row({ space: TvMode.sz(8) }) {
      Column()
        .width(TvMode.sz(4))
        .height(TvMode.sz(16))
        .borderRadius(TvMode.sz(2))
        .backgroundColor(this.colors().brandPrimary)
      Text(this.title)
        .fontSize(ThemeConstants.TITLE_SECTION)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.hasAction()) {
        // ghost 按钮（Button 根 + 箭头 + 显式焦点环）：裸 Text 的 focusable(true) 在
        // 本平台焦点行为不稳，且无箭头提示"可进入"
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 2 }) {
            Text(this.resolvedActionLabel())
              .fontSize(ThemeConstants.META_MEDIUM)
              .fontColor(this.colors().brandPrimary)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(ThemeConstants.META_MEDIUM)
              .fontColor([this.colors().brandPrimary])
          }
          .alignItems(VerticalAlign.Center)
        }
        .padding({ left: TvMode.sz(8), right: TvMode.sz(4), top: TvMode.sz(6), bottom: TvMode.sz(6) })
        .backgroundColor(Color.Transparent)
        .borderRadius(6)
        .border({
          width: this.actionFocused ? TvMode.focusRingWidth() : 0,
          color: this.colors().brandPrimary,
          radius: 6
        })
        .onFocus(() => {
          this.actionFocused = true;
        })
        .onBlur(() => {
          this.actionFocused = false;
        })
        .onClick(() => {
          this.onAction();
        })
        // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleConfirmKey(event, () => {
            this.onAction();
          })) {
            event.stopPropagation();
          }
        })
      }
    }
    .width('100%')
    .padding({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      top: TvMode.sz(12),
      bottom: TvMode.sz(8)
    })
    .alignItems(VerticalAlign.Center)
  }
}
