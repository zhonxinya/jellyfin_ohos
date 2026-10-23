import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { PrimaryButton } from './PrimaryButton';

/** 空态可能在组件树里同时存在（如 Shell 各 Tab），操作按钮 id 用模块级序号保证唯一 */
let emptyActionSeq: number = 0;
function nextEmptyActionId(): string {
  emptyActionSeq++;
  return `empty-action-${emptyActionSeq}`;
}

/**
 * 空态 —— 对齐 mybooks_ohos 的 EmptyState。
 *
 * 参考项目的关键约定：**错误态复用空态**（`message` 传错误文案 + `actionLabel: '重试'`），
 * 不再单独造一个错误组件；容器不加 `layoutWeight(1)`，需要垂直居中时由父级加权容器负责。
 *
 * 与参考项目的差异：图标可配置，默认用 `sys.symbol.film`（参考项目硬编码 `sys.symbol.book`）。
 */
@Component
export struct EmptyState {
  // 文案支持普通字符串与 $r('app.string.*') 资源
  @Prop message: ResourceStr = '';
  @Prop detail: ResourceStr = '';
  @Prop actionLabel: ResourceStr = '';
  @Prop icon: Resource = $r('sys.symbol.film');
  onAction: () => void = () => {};

  private actionId: string = nextEmptyActionId();

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 文案是否非空（ResourceStr 可能是字符串或资源，资源按非空处理） */
  private hasText(value: ResourceStr): boolean {
    return typeof value === 'string' ? (value as string).length > 0 : true;
  }

  build() {
    Column({ space: 12 }) {
      SymbolGlyph(this.icon)
        .fontSize(ThemeConstants.EMPTY_ICON_SIZE)
        .fontColor([this.colors().textTertiary])
      if (this.hasText(this.message)) {
        Text(this.message)
          .fontSize(ThemeConstants.STATE_TITLE)
          .fontColor(this.colors().textPrimary)
          .textAlign(TextAlign.Center)
      }
      if (this.hasText(this.detail)) {
        Text(this.detail)
          .fontSize(ThemeConstants.STATE_DETAIL)
          .fontColor(this.colors().textSecondary)
          .textAlign(TextAlign.Center)
      }
      if (this.hasText(this.actionLabel)) {
        PrimaryButton({
          label: this.actionLabel,
          fullWidth: false,
          controlId: this.actionId,
          onTap: () => {
            this.onAction();
          }
        })
      }
    }
    .width('100%')
    .padding(ThemeConstants.PAGE_PADDING)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    // 错误/空态通常整页只剩「重试」可用：出现即落焦，否则电视上要盲目按方向键找
    .onAppear(() => {
      if (this.hasText(this.actionLabel)) {
        TvMode.requestFocus(this.getUIContext(), this.actionId);
      }
    })
  }
}
