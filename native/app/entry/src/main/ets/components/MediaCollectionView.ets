import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { MediaItem } from '../models/MediaItem';
import { MediaItemDataSource } from '../common/MediaItemDataSource';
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
  /**
   * 数据源：`LazyForEach` 只创建可视区 + `cachedCount` 窗口内的条目。
   *
   * 千条级媒体库用 `ForEach` 会在首帧把全部卡片建出来（电视上表现为进库要等数秒、
   * 内存飙升、首滚卡顿）；换成 `LazyForEach` 后按需创建。数据变化时通过
   * `onItemsChanged` 显式 `reload()` 通知，否则列表不会刷新。
   */
  @Link @Watch('onItemsChanged') items: MediaItem[];
  /** LazyForEach 的数据源（必须 @State 才会驱动视图） */
  @State private dataSource: MediaItemDataSource = new MediaItemDataSource();

  /** items 变化 → 同步数据源（切分类 / 刷新 / 分页追加都走这里） */
  private onItemsChanged(): void {
    this.dataSource.reload(this.items);
  }

  aboutToAppear(): void {
    // 首帧就把已有数据灌进数据源，避免"先空白一帧再闪出内容"
    this.dataSource.reload(this.items);
  }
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
   * UP 键边界逃逸（电视）：网格首行卡片按 UP 时调用（返回 true 表示已处理）。
   *
   * 为什么需要：媒体库页的分类页签/工具行在网格上方，但引擎方向键被
   * Refresh{Grid} 边界挡住，首行卡片 UP 上不去（真机 1001062 实测）——
   * 页面用回调把焦点显式送到选中 chip。传空则不拦截，行为与以前一致。
   */
  onEscapeUp: (() => boolean) | null = null;
  /**
   * 声明式 UP 逃逸目标：首行卡片 UP 时把焦点显式申请到该 id（带重试通道）。
   * 与 `onEscapeUp` 二选一——回调优先；大多数页面只需给一个目标 id 即可。
   */
  @Prop escapeUpTargetId: string = '';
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
  /**
   * 正在等 onFocus 确认的焦点申请目标下标；-1 表示没有在途申请。
   *
   * 为什么不能信任 requestFocus 的返回值：v1001037 真机实测，压栈页面上两条通道
   * （focusControl 布尔返回 / focusController 不抛异常）都会**假性成功** —— 引擎
   * 报告 HIT，焦点环不出现、方向键与确定键全部无响应。外壳页签能最终拿到焦点，
   * 靠的是 `requestShellFocus` 不看返回值、等页签 `onFocus` 回写确认、否则继续重试。
   * 卡片的初始/恢复焦点照搬同一模式：申请 → 等卡片 onFocus 确认 → 未确认就重试。
   */
  private pendingFocusConfirm: number = -1;
  /**
   * 焦点代数：任一卡片 onFocus 时自增。
   * blur 后观察窗口内若代数未变，说明焦点悬挂（没有新落点），需要恢复一次。
   */
  private focusGeneration: number = 0;
  /** 悬挂恢复的连续次数上限：若每次恢复后焦点仍被夺，说明存在确定性夺焦源，停止重试避免循环抖动 */
  private danglingRecoveries: number = 0;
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
    this.requestCardFocusOnce(index);
  }

  /**
   * 焦点申请（确认式，有界重试）：设置在途标记并申请一次；仅当仍未拿到 onFocus
   * 确认时才补申请（至多 4 轮）——覆盖「节点晚于 onAppear 登记进焦点树」的竞态。
   *
   * 为什么确认后绝不重申请（v1001044，官方文档对齐）：requestFocus「当帧生效，
   * 但会被下一帧组件树变化影响」，确认后继续定时重申请会与引擎默认走焦互殴 ——
   * 真机时间线显示每轮 activate+request 后紧跟 onFocus→onBlur 连锁。
   * 确认后焦点若被抖掉，由 onCardBlurred 的悬挂恢复接管。
   */
  /**
   * 最近一次主动申请卡片焦点的时刻。
   *
   * blur 悬挂恢复只在这个窗口内生效：真正的抖动场景是「刚申请落上就被子树重建抖掉」
   * （<800ms 内 blur）；而用户主动把焦点移到**非卡片控件**（分类 chip / 工具行 / 页头）
   * 时 `lastFocusedIndex` 不会变化，若不加时间窗口就会被误判成悬挂、把焦点抢回卡片
   * —— 模拟器 v1001067 实锤：chip 的 requestFocus 报 HIT 后立刻被本逻辑夺回。
   */
  private lastCardFocusRequestAt: number = 0;

  private requestCardFocusOnce(index: number, attempt: number = 0): void {
    this.pendingFocusConfirm = index;
    this.lastCardFocusRequestAt = Date.now();
    // UIContext 通道（activate + request）：v1001052 修掉 JellyfinImage 分支重建这个
    // 真正的夺焦源后，此前「假性成功/落上即被夺」的观察全部失效 —— 该通道自带
    // activate，是方向键引擎导航生效的必要条件（v1001035 发现）；全局通道虽能
    // 落上焦点环，但不激活焦点系统，方向键全部无效（1001052 媒体库实测）。
    TvMode.requestFocus(this.getUIContext(), this.cardId(index));
    if (attempt >= 4) {
      TvMode.logFocus(`卡片焦点 4 轮未确认 ${this.cardId(index)}`);
      return;
    }
    setTimeout(() => {
      // 仅在仍未确认时补申请；已确认（pendingFocusConfirm 已清）则不再扰动焦点
      if (this.pendingFocusConfirm === index) {
        this.requestCardFocusOnce(index, attempt + 1);
      }
    }, 150);
  }

  /** 卡片 onFocus 汇总入口：确认在途申请 + 记录落点 + 焦点稳住后清恢复计数 */
  private onCardFocused(index: number): void {
    this.lastFocusedIndex = index;
    // 确认式申请的确认信号：卡片真的拿到焦点了
    if (this.pendingFocusConfirm === index) {
      this.pendingFocusConfirm = -1;
    }
    this.focusGeneration++;
    // 焦点稳住 800ms（未再 blur/未换卡）则焦点链路健康，恢复计数归零
    const gen: number = this.focusGeneration;
    setTimeout(() => {
      if (this.focusGeneration === gen && this.lastFocusedIndex === index) {
        this.danglingRecoveries = 0;
      }
    }, 800);
  }

  /**
   * 卡片 onBlur 汇总入口：区分「正常导航」与「焦点悬挂」。
   *
   * 正常导航（DOWN 到下一张）：300ms 内新卡片 onFocus，代数变化 → 不干预。
   * 焦点被抖掉（子树重建/引擎走焦异常）：代数不变 → 补一次申请；连续 4 次仍被夺则停止。
   */
  private onCardBlurred(index: number): void {
    const gen: number = this.focusGeneration;
    const blurAt: number = Date.now();
    setTimeout(() => {
      if (this.focusGeneration !== gen || this.lastFocusedIndex !== index) {
        return; // 有新落点（正常导航或已被恢复），不干预
      }
      // 焦点离开卡片去往**非卡片控件**（chip/工具行/页头）时 lastFocusedIndex 不变，
      // 只有「刚申请过这张卡就很快失焦」才可能是抖动 —— 超出窗口一律视为用户主动移焦
      if (blurAt - this.lastCardFocusRequestAt > 800) {
        return;
      }
      if (index >= this.items.length) {
        return; // 卡片已随数据更新销毁，无需恢复
      }
      if (this.danglingRecoveries >= 4) {
        TvMode.logFocus(`悬挂恢复连续 ${this.danglingRecoveries} 次仍被夺，停止 ${this.cardId(index)}`);
        return;
      }
      this.danglingRecoveries++;
      TvMode.logFocus(`blur 悬挂恢复#${this.danglingRecoveries} ${this.cardId(index)}`);
      this.requestCardFocusOnce(index);
    }, 300);
  }

  private focusItem(index: number): void {
    if (!this.focusFirst || this.initialFocusApplied || index !== 0) {
      return;
    }
    // 外壳弹层（抽屉/菜单）持有焦点期间不抢：货架数据是异步到的，若恰在抽屉打开后
    // 完成，这次 requestFocusRetry 会把焦点从抽屉行里夺走（v1001029 真机实测）。
    // 锁由 MainShell 在开/关抽屉时置位（见 TvMode.OVERLAY_FOCUS_LOCK_KEY）。
    // 不标 initialFocusApplied，抽屉关闭后首次出现的卡片仍能正常拿初始焦点。
    if (TvMode.isOverlayFocusLocked()) {
      return;
    }
    this.initialFocusApplied = true;
    this.requestCardFocusOnce(0);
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
   * 文案块基准 72vp（原 60）：电视上字号放大后，两行标题 + 元信息实际占到 ≈78vp，
   * 60vp 会把最后一行压到格子外、吃掉与下一行的行间距（TCL 实机截图上元信息
   * 几乎贴住下一行海报）。72vp 让文案完整落在格子里，行间距才真正生效。
   */
  private gridItemHeight(): number {
    return Math.floor(this.cardWidthForColumns() / ThemeConstants.POSTER_RATIO) + TvMode.sz(72);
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
        // 下拉刷新：Refresh 必须直接包住可滚动组件（List/Scroll），
        // 挂在外层 Column 上收不到下拉手势（ArkUI 的刷新依赖滚动事件）。
        // 内层保持原缩进，未做整块重排，避免大 diff。
        // （v1001047 曾把 Refresh 换成 Column 做焦点隔离实验，已证伪并恢复）
        Refresh({ refreshing: this.refreshing }) {
        List({ space: ThemeConstants.LIST_SPACE }) {
          // LazyForEach：只创建可视区 + cachedCount 窗口内的条目（千条媒体库不再首帧全建）
          LazyForEach(this.dataSource, (item: MediaItem, index: number) => {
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
                  this.onCardFocused(index);
                },
                onBlurred: () => {
                  this.onCardBlurred(index);
                },
                onUpPressed: (): boolean => {
                  // 列表视图每项都是首行；网格只有第一行才向上逃逸
                  if (index === 0 || index < this.resolvedColumns()) {
                    if (this.onEscapeUp !== null) {
                      return this.onEscapeUp();
                    }
                    if (this.escapeUpTargetId.length > 0) {
                      TvMode.requestFocusActivateRetry(this.getUIContext(), this.escapeUpTargetId);
                      return true;
                    }
                  }
                  return false;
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
        // 预渲染窗口：电视上遥控器快速滚动时，更大的离屏窗口能避免白块；内存代价可接受
        .cachedCount(TvMode.isTv() ? 12 : 8)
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
        // 同上：Refresh 直接包住可滚动组件（v1001047 实验已证伪并恢复）
        Refresh({ refreshing: this.refreshing }) {
          Grid() {
            // LazyForEach：网格视图同样只创建可视区条目
            LazyForEach(this.dataSource, (item: MediaItem, index: number) => {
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
                    this.onCardFocused(index);
                  },
                  onBlurred: () => {
                    this.onCardBlurred(index);
                  },
                  onUpPressed: (): boolean => {
                    if (index < this.resolvedColumns()) {
                      if (this.onEscapeUp !== null) {
                        return this.onEscapeUp();
                      }
                      if (this.escapeUpTargetId.length > 0) {
                        TvMode.requestFocusActivateRetry(this.getUIContext(), this.escapeUpTargetId);
                        return true;
                      }
                    }
                    return false;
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
          // 预渲染窗口：电视上遥控器快速滚动时，更大的离屏窗口能避免白块
          .cachedCount(TvMode.isTv() ? 18 : 12)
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
