import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { MediaItem } from '../models/MediaItem';
import { ItemsQueryOptions } from '../common/ItemsQueryOptions';
import { MediaItemMenu } from '../common/MediaItemMenu';
import { PageHeader } from '../components/PageHeader';
import { LoadingState } from '../components/LoadingState';
import { EmptyState } from '../components/EmptyState';
import { MediaCollectionView } from '../components/MediaCollectionView';

@Entry
@Component
struct FilterBrowsePage {
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private title: string = '';
  @State private filterType: string = 'genre';
  @State private filterId: string = '';
  @State private parentId: string = '';
  @State private includeItemTypes: string = '';
  @State private items: MediaItem[] = [];
  @State private startIndex: number = 0;
  @State private hasMore: boolean = true;
  @State private loadingMore: boolean = false;
  @State private footerTriggered: boolean = false;
  /** 从压栈页返回时自增，让卡片列表把焦点还回上次落点（见 MediaCollectionView.restoreTick） */
  @State private restoreTick: number = 0;
  private readonly pageSize: number = ThemeConstants.PAGE_SIZE;

  onPageShow(): void {
    this.restoreTick++;
  }

  aboutToAppear(): void {
    const params: Record<string, Object> = router.getParams() as Record<string, Object>;
    if (params !== undefined && params !== null) {
      const ft: Object | undefined = params['filterType'];
      if (typeof ft === 'string') {
        this.filterType = ft;
      }
      const fid: Object | undefined = params['filterId'];
      if (typeof fid === 'string') {
        this.filterId = fid;
      }
      const pid: Object | undefined = params['parentId'];
      if (typeof pid === 'string') {
        this.parentId = pid;
      }
      const types: Object | undefined = params['includeItemTypes'];
      if (typeof types === 'string') {
        this.includeItemTypes = types;
      }
      const titleVal: Object | undefined = params['title'];
      if (typeof titleVal === 'string' && titleVal.length > 0) {
        this.title = titleVal;
      }
    }
    this.reload();
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private reload(): void {
    this.startIndex = 0;
    this.hasMore = true;
    this.items = [];
    this.footerTriggered = false;
    this.loadPage(false);
  }

  private async loadPage(more: boolean): Promise<void> {
    if (more) {
      if (!this.hasMore || this.loadingMore) {
        return;
      }
      this.loadingMore = true;
    } else {
      this.status = UiState.LOADING;
      this.errorMsg = '';
    }
    const query: ItemsQueryOptions = new ItemsQueryOptions();
    query.parentId = this.parentId;
    query.startIndex = this.startIndex;
    query.limit = this.pageSize;
    query.includeItemTypes = this.includeItemTypes;
    query.sortBy = 'SortName';
    query.sortOrder = 'Ascending';
    if (this.filterType === 'studio') {
      query.studioIds = this.filterId;
    } else {
      query.genreIds = this.filterId;
    }
    const raw: string = await JellyfinNative.queryItems(query.toJson());
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.loadingMore = false;
    this.footerTriggered = false;
    if (!result.ok) {
      if (!more) {
        this.status = UiState.ERROR;
        this.errorMsg = result.message.length > 0 ? result.message : '加载失败';
      }
      return;
    }
    try {
      const page: MediaItem[] = MediaItem.fromArray(JsonUtil.extractItems(result.data));
      if (more) {
        this.items = this.items.concat(page);
      } else {
        this.items = page;
      }
      this.startIndex = this.startIndex + page.length;
      this.hasMore = page.length >= this.pageSize;
      this.status = this.items.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
    } catch (err) {
      // 解析异常也必须落到终态（与 BrowsePage/LibraryPage 同一处理）
      this.loadingMore = false;
      if (!more) {
        this.status = UiState.ERROR;
        this.errorMsg = `加载失败：${(err as Error).message}`;
      }
    }
  }

  private openItem(item: MediaItem): void {
    router.pushUrl({ url: 'pages/DetailPage', params: { itemId: item.id } });
  }

  build() {
    Column() {
      PageHeader({
        backControlId: 'filterbrowse-header-back',
        title: this.title,
        onBack: () => {
          router.back();
        }
      })

      if (this.status !== UiState.SUCCESS) {
        if (this.status === UiState.LOADING || this.status === UiState.REFRESHING) {
          LoadingState()
        } else if (this.status === UiState.ERROR) {
          EmptyState({
            message: this.errorMsg.length > 0 ? this.errorMsg : '加载失败',
            actionLabel: '重试',
            onAction: () => {
              this.reload();
            }
          })
        } else if (this.status === UiState.EMPTY) {
          EmptyState({ message: '暂无数据' })
        }
      } else {
        MediaCollectionView({
            escapeUpTargetId: 'filterbrowse-header-back',
          items: $items,
          viewMode: 'grid',
          loadingMore: this.loadingMore,
          hasMore: this.hasMore,
          focusFirst: true,
          restoreTick: this.restoreTick,
          onItemTap: (item: MediaItem) => {
            this.openItem(item);
          },
          onItemLongPress: (item: MediaItem) => {
            MediaItemMenu.show(this.getUIContext(), item, () => {
              this.items = MediaItemMenu.touch(this.items);
            });
          },
          onReachEnd: () => {
            if (!this.footerTriggered) {
              this.footerTriggered = true;
              this.loadPage(true);
            }
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
  }
}
