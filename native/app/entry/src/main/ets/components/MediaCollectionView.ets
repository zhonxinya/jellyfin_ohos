import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { MediaItem } from '../models/MediaItem';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { MediaCard } from './MediaCard';
import { LibraryTile } from './LibraryTile';
import { SectionHeader } from './SectionHeader';
import { WindowLayout } from '../common/WindowLayout';
import { AppIconButton } from './AppIconButton';

/** 同名集合视图可能同时存在（首页各货架），卡片 id 用实例序号区分 */
let collectionSeq: number = 0;
function nextCollectionPrefix(): string {
  collectionSeq++;
  return `collection-${collectionSeq}`;
}

@Component
export struct MediaViewToggle {
  @Prop mode: string = 'grid';
  onChange: (mode: string) => void = (_mode: string) => {};

  /**
   * 单个图标按钮切换网格/列表 —— 对齐参考项目 `BookViewToggleButton`：
   * 图标表示"点击后切到的模式"（网格模式显示列表图标，反之亦然），40vp ghost 圆形按钮。
   */

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    AppIconButton({
      icon: this.mode === 'list' ? $r('sys.symbol.square_grid_2x2') : $r('sys.symbol.list_bullet'),
      variant: 'ghost',
      iconSize: 20,
      onTap: () => {
        this.onChange(this.mode === 'list' ? 'grid' : 'list');
      }
    })
  }
}

@Component
export struct MediaCollectionView {
  @Link items: MediaItem[];
  @Prop viewMode: string = 'grid';
  @Prop loadingMore: boolean = false;
  @Prop hasMore: boolean = true;
  @Prop columns: number = 0;
  onItemTap: (item: MediaItem) => void = (_item: MediaItem) => {};
  /** 长按条目（弹出操作菜单）；默认空实现，未接线的页面行为不变 */
  onItemLongPress: (item: MediaItem) => void = (_item: MediaItem) => {};
  /**
   * 是否在封面中央显示"继续播放"快捷按钮（继续观看/接下来这类带进度的列表用）。
   * 打开后必须处理 `onQuickPlay`，否则按钮点了没反应。
   */
  @Prop quickPlay: boolean = false;
  onQuickPlay: (item: MediaItem) => void = (_item: MediaItem) => {};
  onReachEnd: () => void = () => {};
  /**
   * 下拉刷新回调：返回 Promise，组件等它完成后再收起顶部指示器。
   * 为 null 时不下拉刷新（行为与加此能力之前一致）。
   */
  onRefresh: (() => Promise<void>) | null = null;
  /**
   * 首批数据到位后把初始焦点放到第一张卡片（电视遥控器）。
   *
   * 列表页顶栏的返回/搜索按钮只在电视上可见，手机页面进入后没有"第一个可聚焦控件"，
   * 遥控器会完全没有起点；由卡片自己拿焦点后，方向键即可逐项移动。
   */
  @Prop focusFirst: boolean = false;
  /**
   * 页面从压栈页返回（`onPageShow`）时自增：把焦点还给上次聚焦的卡片。
   *
   * 为什么需要：压栈期间原页面的焦点节点会失活/销毁，返回后若没有落点，
   * 遥控器方向键与确定键完全没反应。回第一张卡片会把列表拽回顶部，
   * 所以先记住用户最后停留的那张（`onFocus` 回调），恢复它。
   */
  @Prop @Watch('onRestoreTick') restoreTick: number = 0;
  private idPrefix: string = nextCollectionPrefix();
  /** 用户最后聚焦第几张卡片；-1 表示还没聚焦过任何卡片 */
  private lastFocusedIndex: number = -1;
  /** 只自动聚焦一次：后续滚动/刷新导致的首项重建不再抢走用户当前焦点 */
  private initialFocusApplied: boolean = false;
  /** 顶部下拉刷新指示器状态（组件内部维护，页面只管干活） */
  @State private refreshing: boolean = false;

  private cardId(index: number): string {
    return `${this.idPrefix}-card-${index}`;
  }

  private onRestoreTick(): void {
    if (this.items.length === 0) {
      return;
    }
    let index: number = this.lastFocusedIndex;
    if (index < 0) {
      if (!this.focusFirst) {
        return;
      }
      index = 0;
    } else if (index >= this.items.length) {
      // 列表变短（播放列表被删）：落到新的最后一张，否则遥控器又没有落点
      index = this.items.length - 1;
    }
    // 带重试：卡片是数据到位后才渲染的，在它 onAppear 的这一刻节点可能还没进焦点树
    TvMode.requestFocusRetry(this.cardId(index));
  }

  private focusItem(index: number): void {
    if (!this.focusFirst || this.initialFocusApplied || index !== 0) {
      return;
    }
    this.initialFocusApplied = true;
    TvMode.requestFocusRetry(this.cardId(0));
  }

  private handleRefresh(): void {
    const cb: (() => Promise<void>) | null = this.onRefresh;
    if (cb === null) {
      this.refreshing = false;
      return;
    }
    this.refreshing = true;
    cb().then(() => {
      this.refreshing = false;
    }).catch(() => {
      // 刷新失败也要收起指示器，否则顶部转圈会一直挂着
      this.refreshing = false;
    });
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private resolvedColumns(): number {
    if (this.columns > 0) {
      return this.columns;
    }
    return WindowLayout.gridColumns();
  }

  private cardWidthForColumns(): number {
    return WindowLayout.cardWidth(this.resolvedColumns());
  }

  /**
   * 海报 0.7 宽高比 + 文案块高度（标题 2 行 + 间隙 + 元信息）。
   * 文案块基准 60vp，电视上随字号放大（`sz`）——写死 60 会让放大后的两行标题被格子裁掉。
   */
  private gridItemHeight(): number {
    return Math.floor(this.cardWidthForColumns() / ThemeConstants.POSTER_RATIO) + TvMode.sz(60);
  }

  private columnsTemplate(): string {
    const cols: number = this.resolvedColumns();
    const parts: string[] = [];
    for (let i = 0; i < cols; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  @Builder
  GridLoadingFooter() {
    GridItem() {
      if (this.loadingMore) {
        Row() {
          LoadingProgress().width(24).height(24).color(this.colors().brandPrimary)
        }
        .width('100%')
        .height(48)
        .justifyContent(FlexAlign.Center)
      } else {
        Text('')
          .height(1)
          .onAppear(() => {
            this.onReachEnd();
          })
      }
    }
    .columnStart(0)
    .columnEnd(this.resolvedColumns() - 1)
  }

  build() {
    Column() {
      if (this.viewMode === 'list') {
        // 下拉刷新：Refresh 必须直接包住可滚动组件（List/Scroll），
        // 挂在外层 Column 上收不到下拉手势（ArkUI 的刷新依赖滚动事件）。
        // 内层保持原缩进，未做整块重排，避免大 diff。
        Refresh({ refreshing: this.refreshing }) {
        List({ space: ThemeConstants.LIST_SPACE }) {
          ForEach(this.items, (item: MediaItem, index: number) => {
            ListItem() {
              MediaCard({
                item: item,
                mode: 'list',
                controlId: this.cardId(index),
                onTap: () => {
                  this.onItemTap(item);
                },
                onLongPress: () => {
                  this.onItemLongPress(item);
                },
                onFocused: () => {
                  this.lastFocusedIndex = index;
                }
              })
            }
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
            .onAppear(() => {
              this.focusItem(index);
            })
            // key 里带上观看状态与收藏状态：ArkUI 对 key 未变的项不重建，
            // 长按菜单里改了状态后卡片（已看角标/进度条）不会刷新（设备实测过的同类缺陷）
          }, (item: MediaItem) => `${item.id}_${item.isPlayed ? 1 : 0}_${item.isFavorite ? 1 : 0}`)
          if (this.hasMore) {
            ListItem() {
              if (this.loadingMore) {
                Row() {
                  LoadingProgress().width(24).height(24).color(this.colors().brandPrimary)
                }
                .width('100%')
                .height(48)
                .justifyContent(FlexAlign.Center)
              } else {
                Text('')
                  .height(1)
                  .onAppear(() => {
                    this.onReachEnd();
                  })
              }
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .cachedCount(8)
        .scrollBar(BarState.Auto)
        }
        .onRefreshing(() => {
          this.handleRefresh();
        })
        .layoutWeight(1)
        .width('100%')
      } else {
        // 同上：Refresh 直接包住可滚动组件 —— 网格用 **Grid 本身**，与列表分支的 Refresh{List} 同构。
        //
        // 为什么不再套一层 Scroll（设备实测的缺陷）：Grid 约束成视口高度后真正在滚的是 Grid，
        // 外层 Scroll 没有溢出量，挂在 Scroll 上的 Refresh 收不到下拉 —— 表现为列表视图能下拉刷新、
        // 网格视图同一个手势完全无反应（不报错、不发请求）。
        Refresh({ refreshing: this.refreshing }) {
          Grid() {
            ForEach(this.items, (item: MediaItem, index: number) => {
              GridItem() {
                MediaCard({
                  item: item,
                  mode: 'grid',
                  cardWidth: this.cardWidthForColumns(),
                  controlId: this.cardId(index),
                  onTap: () => {
                    this.onItemTap(item);
                  },
                  onLongPress: () => {
                    this.onItemLongPress(item);
                  },
                  quickPlay: this.quickPlay,
                  onQuickPlay: () => {
                    this.onQuickPlay(item);
                  },
                  onFocused: () => {
                    this.lastFocusedIndex = index;
                  }
                })
              }.height(this.gridItemHeight())
              .onAppear(() => {
                this.focusItem(index);
              })
              // 同上：key 带状态，长按菜单改状态后卡片能立刻刷新
            }, (item: MediaItem) => `${item.id}_${item.isPlayed ? 1 : 0}_${item.isFavorite ? 1 : 0}`)
            if (this.hasMore) {
              this.GridLoadingFooter()
            }
          }
          .columnsTemplate(this.columnsTemplate())
          .columnsGap(ThemeConstants.GRID_COLUMN_GAP)
          .rowsGap(ThemeConstants.GRID_ROW_GAP)
          // 注意：这里**不要**用 `.alignItems(GridItemAlignment.STRETCH)` 来修"卡片看起来
          // 不齐"的问题。实测它无效 —— 同行 GridItem 由 gridItemHeight() 预留成等高，
          // 本来就没有可拉伸的对象；真正被垂直居中、上下各留 25px 的是 **GridItem 内部的
          // 卡片内容**。修法在 MediaCard.GridMode 里（卡片撑满格子高度 + 顶部对齐）。
          .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, bottom: ThemeConstants.PAGE_PADDING })
          .cachedCount(12)
          // 网格占满 Refresh 给的空间。去掉外层 Scroll 后，"矮内容被 Scroll 垂直居中"的老问题
          // （搜索结果只有 3 项时被推到屏幕下半部）已不存在 —— Grid 不居中内容；这里设 100%
          // 只是让 Grid 不按内容高度收缩，否则触底与下拉的边界都算不准。
          .height('100%')
          .width('100%')
          .scrollBar(BarState.Auto)
          // 触底加载更多：原来挂在 Scroll.onScrollEdge 上，Scroll 已不参与滚动，改用 Grid 自己的回调
          .onReachEnd(() => {
            this.onReachEnd();
          })
        }
        .onRefreshing(() => {
          this.handleRefresh();
        })
        .layoutWeight(1)
        .width('100%')
      }
    }
    .width('100%')
    .height('100%')
  }
}

@Component
export struct LibraryShelf {
  @Prop title: ResourceStr = '';
  @Prop icon: string = '';
  @Prop items: MediaItem[] = [];
  @Prop showMore: boolean = false;
  onItemTap: (item: MediaItem) => void = (_item: MediaItem) => {};
  onMore: () => void = () => {};

  build() {
    if (this.items.length > 0) {
      Column() {
        SectionHeader({
          title: this.title,
          icon: this.icon,
          showMore: this.showMore,
          onMore: () => {
            this.onMore();
          }
        })
        List({ space: ThemeConstants.CARD_GAP }) {
          ForEach(this.items, (item: MediaItem) => {
            ListItem() {
              LibraryTile({
                item: item,
                onTap: () => {
                  this.onItemTap(item);
                }
              })
            }
          }, (item: MediaItem) => item.id)
        }
        .listDirection(Axis.Horizontal)
        .scrollBar(BarState.Off)
        .height(ThemeConstants.SHELF_LIBRARY_HEIGHT)
        .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
        .width('100%')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }
}
