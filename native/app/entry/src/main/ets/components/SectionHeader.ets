import { SectionTitle } from './SectionTitle';

/**
 * 区块标题（兼容壳）——**不再自带布局**，内部直接渲染 `SectionTitle`，
 * 全站只保留一份实现，避免两套区块标题长得越来越不一样。
 *
 * 保留它只是为了让既有调用点（HomePage/PersonPage/HorizontalShelf 等）的
 * `showMore` + `onMore` + `icon` 参数继续编译：
 * - `icon` 已被忽略（参考项目不使用 emoji 图标）；
 * - `showMore` 映射为 `SectionTitle.showAction`（动作文字默认「查看全部」）。
 *
 * @deprecated 新代码请直接用 `SectionTitle`。
 */
@Component
export struct SectionHeader {
  @Prop title: ResourceStr = '';
  /** @deprecated 已忽略（参考项目不使用图标） */
  @Prop icon: string = '';
  @Prop showMore: boolean = false;
  @Prop actionLabel: string = '';
  onMore: () => void = () => {};

  build() {
    SectionTitle({
      title: this.title,
      showAction: this.showMore,
      actionLabel: this.showMore ? this.actionLabel : '',
      onAction: () => {
        this.onMore();
      }
    })
  }
}
