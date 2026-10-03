import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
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
    Row({ space: 8 }) {
      Column()
        .width(4)
        .height(16)
        .borderRadius(2)
        .backgroundColor(this.colors().brandPrimary)
      Text(this.title)
        .fontSize(ThemeConstants.TITLE_SECTION)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.hasAction()) {
        Text(this.resolvedActionLabel())
          .fontSize(ThemeConstants.META_MEDIUM)
          .fontColor(this.colors().brandPrimary)
          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          .onClick(() => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      top: 12,
      bottom: 8
    })
    .alignItems(VerticalAlign.Center)
  }
}
