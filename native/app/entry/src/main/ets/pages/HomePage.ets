import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { MediaItem } from '../models/MediaItem';
import { SectionState } from '../models/SectionState';
import { ItemsQueryOptions } from '../common/ItemsQueryOptions';
import { MediaItemMenu } from '../common/MediaItemMenu';
import { HorizontalShelf } from '../components/HorizontalShelf';
import { EmptyState } from '../components/EmptyState';
import { LoadingState } from '../components/LoadingState';
import { SectionHeader } from '../components/SectionHeader';
import { ShelfSkeleton } from '../components/Skeleton';
import { MediaCollectionView, MediaViewToggle, LibraryShelf } from '../components/MediaCollectionView';
import { HeroBannerLoader } from '../components/HeroBanner';
import { TvMode } from '../common/TvMode';

@Component
export struct HomePage {
  @State private homeTabIndex: number = 0;
  @State private resumeSection: SectionState = SectionState.loading();
  @State private librariesSection: SectionState = SectionState.loading();
  @State private nextUpSection: SectionState = SectionState.loading();
  @State private latestSection: SectionState = SectionState.loading();
  @State private favorites: MediaItem[] = [];
  @State private favoritesViewMode: string = 'grid';
  @State private favoritesStatus: string = UiState.LOADING;
  @State private favoritesError: string = '';
  @State private favStartIndex: number = 0;
  @State private favLoadingMore: boolean = false;
  @State private favHasMore: boolean = true;
  @State private favFooterTriggered: boolean = false;
  /** 下拉刷新指示器状态（此前写死 false，转圈永远不会出现） */
  @State private refreshing: boolean = false;
  @Link themeTick: number;

  aboutToAppear(): void {
    this.loadAllSections();
  }

  private selectHomeTab(index: number): void {
    this.homeTabIndex = index;
    if (index === 1 && this.favoritesStatus === UiState.LOADING && this.favorites.length === 0) {
      this.reloadFavorites(false);
    }
  }

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  private extractItems(data: ESObject | null): MediaItem[] {
    if (data === null) {
      return [];
    }
    const list: Object[] = JsonUtil.extractItems(data);
    if (list.length > 0) {
      return MediaItem.fromArray(list);
    }
    return MediaItem.fromArray(JsonUtil.getArray(data, 'Items'));
  }

  private async loadSection(section: string, apply: (s: SectionState) => void): Promise<void> {
    apply(SectionState.loading());
    const raw: string = await JellyfinNative.getHomeSection(section, 12);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      apply(SectionState.error(result.message.length > 0 ? result.message : '加载失败'));
      return;
    }
    apply(SectionState.data(this.extractItems(result.data)));
  }

  /**
   * 首页货架卡片长按 → 条目操作菜单。
   *
   * 货架状态是**整对象** `@State`（`SectionState`），就地改条目字段不会触发刷新，
   * 因此状态变化后重新拉一次货架数据（每个货架只有十来条，代价可接受且不会跳位置）。
   */
  private onShelfItemLongPress(item: MediaItem): void {
    MediaItemMenu.show(this.getUIContext(), item, () => {
      this.loadAllSections();
    });
  }

  /** 从「继续观看」货架直接接着上次的位置播放 */
  private continuePlay(item: MediaItem): void {
    if (item.id.length === 0) {
      return;
    }
    router.pushUrl({
      url: 'pages/PlayerPage',
      params: {
        itemId: item.id,
        // 播放页据此决定"硬解失败后是否先让服务器转码"（电影/剧集优先转码，见 PlayerPage）
        itemType: item.type,
        title: item.displayTitle(),
        startPositionMs: Math.floor(item.playbackPositionTicks / 10000)
      }
    });
  }

  private async loadAllSections(): Promise<void> {
    this.resumeSection = SectionState.loading();
    this.librariesSection = SectionState.loading();
    this.nextUpSection = SectionState.loading();
    this.latestSection = SectionState.loading();
    await Promise.all([
      this.loadSection('resume', (s: SectionState) => { this.resumeSection = s; }),
      this.loadSection('views', (s: SectionState) => { this.librariesSection = s; }),
      this.loadSection('nextUp', (s: SectionState) => { this.nextUpSection = s; }),
      this.loadSection('latest', (s: SectionState) => { this.latestSection = s; })
    ]);
  }

  /**
   * 下拉刷新：等所有货架真正拉完再收起指示器。
   * 此前 onRefreshing 只是触发一次加载，`refreshing` 恒为 false，
   * 用户下拉后看不到任何反馈，也不知道什么时候算"刷新完了"。
   */
  private async pullRefresh(): Promise<void> {
    this.refreshing = true;
    try {
      await this.loadAllSections();
      if (this.homeTabIndex === 1) {
        await this.reloadFavorites(false);
      }
    } finally {
      this.refreshing = false;
    }
  }

  private async reloadFavorites(more: boolean): Promise<void> {
    if (more) {
      if (!this.favHasMore || this.favLoadingMore) {
        return;
      }
      this.favLoadingMore = true;
    } else {
      this.favoritesStatus = UiState.LOADING;
      this.favoritesError = '';
      this.favStartIndex = 0;
      this.favHasMore = true;
      this.favorites = [];
      this.favFooterTriggered = false;
    }
    const query: ItemsQueryOptions = new ItemsQueryOptions();
    query.startIndex = this.favStartIndex;
    query.limit = ThemeConstants.PAGE_SIZE;
    query.favoriteOnly = true;
    query.sortBy = 'SortName';
    query.sortOrder = 'Ascending';
    const raw: string = await JellyfinNative.queryItems(query.toJson());
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.favLoadingMore = false;
    this.favFooterTriggered = false;
    if (!result.ok) {
      if (!more) {
        this.favoritesStatus = UiState.ERROR;
        this.favoritesError = result.message.length > 0 ? result.message : '加载失败';
      }
      return;
    }
    const page: MediaItem[] = MediaItem.fromArray(JsonUtil.extractItems(result.data));
    if (more) {
      this.favorites = this.favorites.concat(page);
    } else {
      this.favorites = page;
    }
    this.favStartIndex = this.favStartIndex + page.length;
    this.favHasMore = page.length >= ThemeConstants.PAGE_SIZE;
    this.favoritesStatus = this.favorites.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
  }

  private openBrowse(browseType: string, title: string): void {
    router.pushUrl({
      url: 'pages/BrowsePage',
      params: { browseType: browseType, title: title }
    });
  }

  private openItem(item: MediaItem): void {
    if (item.id.length === 0) {
      return;
    }
    if (item.isFolder || item.type === 'CollectionFolder' || item.type === 'UserView') {
      router.pushUrl({
        url: 'pages/LibraryPage',
        params: {
          parentId: item.id,
          title: item.name,
          collectionType: item.collectionType.length > 0 ? item.collectionType : item.type
        }
      });
      return;
    }
    router.pushUrl({ url: 'pages/DetailPage', params: { itemId: item.id } });
  }

  @Builder
  HomeTabContent() {
    Refresh({ refreshing: this.refreshing }) {
      Scroll() {
        Column() {
          // 首页推荐海报横幅（Jellyfin Web Hero Banner 对齐）
          HeroBannerLoader()
          // 我的媒体（LibraryShelf 横滑卡片）
          if (this.librariesSection.status === UiState.LOADING) {
            SectionHeader({ title: $r('app.string.section_libraries'), icon: '' })
            Column() {
              ShelfSkeleton({
                tileWidth: ThemeConstants.LIBRARY_TILE_WIDTH,
                tileHeight: ThemeConstants.LIBRARY_TILE_IMAGE_HEIGHT,
                count: 4
              })
            }
            .width('100%')
            .height(ThemeConstants.SHELF_LIBRARY_HEIGHT)
          } else if (this.librariesSection.status === UiState.ERROR) {
            SectionHeader({ title: $r('app.string.section_libraries'), icon: '' })
            Column() {
              EmptyState({
                message: this.librariesSection.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  this.loadSection('views', (s: SectionState) => { this.librariesSection = s; });
                }
              })
            }
            .width('100%')
            .height(ThemeConstants.SHELF_LIBRARY_HEIGHT)
            .justifyContent(FlexAlign.Center)
          } else if (this.librariesSection.items.length > 0) {
            LibraryShelf({
              title: $r('app.string.section_libraries'),
              icon: '',
              items: this.librariesSection.items,
              showMore: false,
              onItemTap: (item: MediaItem) => { this.openItem(item); },
              onMore: () => {}
            })
          } else {
            SectionHeader({ title: $r('app.string.section_libraries'), icon: '' })
            Text('').height(TvMode.sz(12))
          }

          // 继续观看
          if (this.resumeSection.status === UiState.LOADING) {
            SectionHeader({ title: $r('app.string.section_resume'), icon: '' })
            Column() {
              ShelfSkeleton({})
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
          } else if (this.resumeSection.status === UiState.ERROR) {
            SectionHeader({ title: $r('app.string.section_resume'), icon: '' })
            Column() {
              EmptyState({
                message: this.resumeSection.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  this.loadSection('resume', (s: SectionState) => { this.resumeSection = s; });
                }
              })
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
            .justifyContent(FlexAlign.Center)
          } else if (this.resumeSection.items.length > 0) {
            HorizontalShelf({
              title: $r('app.string.section_resume'),
              icon: '',
              items: this.resumeSection.items,
              shelfHeight: ThemeConstants.SHELF_MEDIA_HEIGHT,
              cardWidth: ThemeConstants.CARD_WIDTH,
              showMore: true,
              onItemTap: (item: MediaItem) => { this.openItem(item); },
              onItemLongPress: (item: MediaItem) => { this.onShelfItemLongPress(item); },
              // 「继续观看」货架：封面上给一个直接接着播的按钮（否则要先进详情页再点播放）
              quickPlay: true,
              onQuickPlay: (item: MediaItem) => { this.continuePlay(item); },
              onMore: () => { this.openBrowse('resume', '继续观看'); }
            })
          } else {
            SectionHeader({ title: $r('app.string.section_resume'), icon: '', showMore: true,
              onMore: () => { this.openBrowse('resume', '继续观看'); } })
            Text('').height(TvMode.sz(12))
          }

          // 接下来
          if (this.nextUpSection.status === UiState.LOADING) {
            SectionHeader({ title: $r('app.string.section_next_up'), icon: '' })
            Column() {
              ShelfSkeleton({})
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
          } else if (this.nextUpSection.status === UiState.ERROR) {
            SectionHeader({ title: $r('app.string.section_next_up'), icon: '' })
            Column() {
              EmptyState({
                message: this.nextUpSection.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  this.loadSection('nextUp', (s: SectionState) => { this.nextUpSection = s; });
                }
              })
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
            .justifyContent(FlexAlign.Center)
          } else if (this.nextUpSection.items.length > 0) {
            HorizontalShelf({
              title: $r('app.string.section_next_up'),
              icon: '',
              items: this.nextUpSection.items,
              shelfHeight: ThemeConstants.SHELF_MEDIA_HEIGHT,
              cardWidth: ThemeConstants.CARD_WIDTH,
              showMore: true,
              onItemTap: (item: MediaItem) => { this.openItem(item); },
              onItemLongPress: (item: MediaItem) => { this.onShelfItemLongPress(item); },
              onMore: () => { this.openBrowse('nextUp', '接下来'); }
            })
          } else {
            SectionHeader({ title: $r('app.string.section_next_up'), icon: '', showMore: true,
              onMore: () => { this.openBrowse('nextUp', '接下来'); } })
            Text('').height(TvMode.sz(12))
          }

          // 最新添加
          if (this.latestSection.status === UiState.LOADING) {
            SectionHeader({ title: $r('app.string.section_latest'), icon: '' })
            Column() {
              ShelfSkeleton({})
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
          } else if (this.latestSection.status === UiState.ERROR) {
            SectionHeader({ title: $r('app.string.section_latest'), icon: '' })
            Column() {
              EmptyState({
                message: this.latestSection.errorMsg,
                actionLabel: '重试',
                onAction: () => {
                  this.loadSection('latest', (s: SectionState) => { this.latestSection = s; });
                }
              })
            }
            .width('100%')
            .height(ThemeConstants.SHELF_MEDIA_HEIGHT)
            .justifyContent(FlexAlign.Center)
          } else if (this.latestSection.items.length > 0) {
            HorizontalShelf({
              title: $r('app.string.section_latest'),
              icon: '',
              items: this.latestSection.items,
              shelfHeight: ThemeConstants.SHELF_MEDIA_HEIGHT,
              cardWidth: ThemeConstants.CARD_WIDTH,
              showMore: true,
              onItemTap: (item: MediaItem) => { this.openItem(item); },
              onItemLongPress: (item: MediaItem) => { this.onShelfItemLongPress(item); },
              onMore: () => { this.openBrowse('latest', '最新添加'); }
            })
          } else {
            SectionHeader({ title: $r('app.string.section_latest'), icon: '', showMore: true,
              onMore: () => { this.openBrowse('latest', '最新添加'); } })
            Text('').height(TvMode.sz(12))
          }
        }
        .width('100%')
        .padding({ bottom: 24 })
      }
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .onRefreshing(() => {
      this.pullRefresh();
    })
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  FavoritesTabContent() {
    Column() {
      if (this.favoritesStatus === UiState.LOADING) {
        LoadingState({})
      } else if (this.favoritesStatus === UiState.ERROR) {
        Column() {
          EmptyState({
            message: this.favoritesError.length > 0 ? this.favoritesError : '加载失败',
            actionLabel: '重试',
            onAction: () => {
              this.reloadFavorites(false);
            }
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.favoritesStatus === UiState.EMPTY) {
        Column() {
          EmptyState({
            message: '暂无收藏',
            detail: '在媒体详情页点击收藏按钮，即可在这里查看',
            icon: $r('sys.symbol.star')
          })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        Row() {
          Text(`${this.favorites.length} 项`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .layoutWeight(1)
          MediaViewToggle({
            mode: this.favoritesViewMode,
            onChange: (mode: string) => {
              this.favoritesViewMode = mode;
            }
          })
        }
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, right: 8, top: 4 })

        MediaCollectionView({
          items: $favorites,
          viewMode: this.favoritesViewMode,
          loadingMore: this.favLoadingMore,
          hasMore: this.favHasMore,
          // 下拉刷新收藏列表
          onRefresh: (): Promise<void> => this.reloadFavorites(false),
          onItemTap: (item: MediaItem) => {
            this.openItem(item);
          },
          onReachEnd: () => {
            if (!this.favFooterTriggered) {
              this.favFooterTriggered = true;
              this.reloadFavorites(true);
            }
          }
        })
      }
    }
    .layoutWeight(1)
    .width('100%')
  }

  build() {
    Column() {
      // Jellyfin Web 风格的首页内容标签栏；全局应用栏由 MainShell 提供。
      // 页签项必须是独立组件：@Builder 里的原生节点不登记焦点树 +
      // 可聚焦容器（Column）也不登记，遥控器焦点进不来（与 ShellTab 同坑）。
      Row({ space: 0 }) {
        HomeTabItem({
          label: $r('app.string.tab_home'),
          index: 0,
          active: this.homeTabIndex === 0,
          themeTick: this.themeTick,
          onSelect: () => {
            this.selectHomeTab(0);
          }
        })
        HomeTabItem({
          label: $r('app.string.tab_favorites'),
          index: 1,
          active: this.homeTabIndex === 1,
          themeTick: this.themeTick,
          onSelect: () => {
            this.selectHomeTab(1);
          }
        })
      }
      .width('100%')
      .height(TvMode.sz(46))
      .backgroundColor(this.colors().cardBackground)
      .border({ width: { bottom: 1 }, color: this.colors().divider })

      if (this.homeTabIndex === 0) {
        this.HomeTabContent()
      } else {
        this.FavoritesTabContent()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
  }
}

/**
 * 首页内容页签项（首页 / 我的最爱）—— **独立 @Component**。
 *
 * 为什么不能是父级的 `@Builder`：`@Builder` 里的原生节点不登记焦点树，且
 * 显式 `focusable(true)` 的容器（Column）也不登记（双重命中，与 ShellTab 同坑）
 * —— 此前电视上遥控器焦点进不来、页签无法切换正因如此。
 *
 * 焦点环不走 `stateStyles.focused`：该样式在本平台**只加不清**（多控件同时亮框），
 * 改由 `onFocus`/`onBlur` 驱动显式状态位。
 */
@Component
struct HomeTabItem {
  @Prop label: ResourceStr = '';
  @Prop index: number = 0;
  /** 是否为当前选中页签（决定文字与下划线颜色） */
  @Prop active: boolean = false;
  /** 主题变更信号：外壳改主题/强调色时自增，迫使本组件重取令牌 */
  @Prop themeTick: number = 0;
  onSelect: () => void = () => {};
  @State private focused: boolean = false;

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  build() {
    // 根用 `Button`：ArkUI-X 的 Android 引擎只把真实控件登记为焦点目标（见 ShellTab 同处注释）
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Column() {
        Text(this.label)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.active ? this.colors().brandPrimary : this.colors().textSecondary)
        // 选中下划线：宽度随文字长度（首页 2 字 / 我的最爱 4 字），保持原观感
        Row()
          .width(this.index === 0 ? TvMode.sz(28) : TvMode.sz(56))
          .height(3)
          .backgroundColor(this.active ? this.colors().brandPrimary : Color.Transparent)
          .borderRadius(2)
          .margin({ top: 8 })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .width('100%')
      .height('100%')
    }
    .layoutWeight(1)
    .height(TvMode.sz(46))
    .padding(0)
    .backgroundColor(Color.Transparent)
    .borderRadius(8)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: 8
    })
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onSelect();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onSelect();
      })) {
        event.stopPropagation();
      }
    })
  }
}
