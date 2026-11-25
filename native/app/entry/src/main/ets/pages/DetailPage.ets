import router from '@ohos.router';
import common from '@ohos.app.ability.common';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { MediaItem } from '../models/MediaItem';
import { ItemMetadataRefreshSignal } from '../common/ItemMetadataModels';
import { PlaybackReturnSignal } from '../common/PlaybackReturnSignal';
import { formatTicks } from '../common/format';
import { PageHeader } from '../components/PageHeader';
import { LoadingState } from '../components/LoadingState';
import { EmptyState } from '../components/EmptyState';
import { JellyfinImage } from '../components/JellyfinImage';
import { EpisodeCard } from '../components/EpisodeCard';
import { HorizontalShelf } from '../components/HorizontalShelf';
import { AppIconButton } from '../components/AppIconButton';
import { PrimaryButton } from '../components/PrimaryButton';
import { SecondaryButton } from '../components/SecondaryButton';
import { TextButton } from '../components/TextButton';

/**
 * 音轨/字幕下拉里「不指定轨道」那一项的文案。
 *
 * 原来是两个下拉共用一个「未选择」—— 详情页上两个框并排都写着「未选择」，
 * 用户第一反应是"这里还要我自己配，不配是不是就没声音"（v1001082 TCL 走查结论）。
 * 这两个下拉真实语义是**跟随服务器默认**，不是一个需要用户填的空：
 * 音轨说「默认音轨」、字幕说「默认字幕」，一眼就能看出不碰它也能正常播。
 */
const TRACK_DEFAULT_AUDIO: string = '默认音轨';
const TRACK_DEFAULT_SUBTITLE: string = '默认字幕';

/** 剧集卡片宽度（16:9 剧照；高度由 `EpisodeCard` 按宽度推出）。电视上按形态放大。 */
function episodeCardWidth(): number {
  return TvMode.sz(176);
}
/**
 * 横向剧集列表的固定高度。
 *
 * 横向 `List` 必须显式给高度，否则在纵向 `Scroll` 里会塌成 0（什么都看不见）。
 * 取值 = 卡片最大内容高度（剧照 99 + 间距 6 + 标题 2 行 36 + 间距 6 + 元信息 15 = 162）+ 余量。
 * 电视上整块按 `sz` 放大（卡片更宽 → 剧照更高 → 标题行高也更大）。
 */
function episodeShelfHeight(): number {
  return TvMode.sz(170);
}
/** 季标签栏高度（含选中下划线） */
function seasonTabsHeight(): number {
  return TvMode.sz(48);
}

/**
 * 详情页顶部剧照高度（电视 245vp）—— 约画布 34%，既压得住首屏，
 * 又给海报与标题留出位置（美化前固定 180vp，电视上只占 25%，像一条细横条；
 * 首版试过 266vp，TCL 1080p 实机上超过 40%，海报显得又小又飘）。
 */
function heroHeight(): number {
  return TvMode.sz(175);
}

/** 预计算的媒体流条目，供 Builder 使用 */
interface StreamEntry {
  type: string;
  codec: string;
  sizeLabel: string;
}

@Entry
@Component
struct DetailPage {

  /**
   * 当前持有遥控器焦点的控件键（`''` = 没有焦点）。
   *
   * 为什么不是"每个控件一个布尔"，更不是全页共用一个布尔：本页原先所有可聚焦控件
   * **共用**一个 `focusedRing`，任何一处拿到焦点都会把品牌色边框画到**全部**控件上 ——
   * 设备实测：焦点停在播放按钮上时，演职人员一排 9 个头像同时套上蓝框
   * （美化前详情页截图实锤）。改成键值比较后只有真正的焦点控件命中，
   * 也不必为十来个控件各加一个状态位。
   */
  @State private focusKey: string = '';
  /** 「强制转码」行的实测高度（vp）：焦点层照抄，避免 `height('100%')` 反向撑高容器 */
  @State private sheetRowHeight: number = 0;
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private itemId: string = '';
  @State private item: MediaItem = new MediaItem();
  /**
   * 收藏 / 已看的独立状态副本。
   *
   * 不能直接读 `this.item.isFavorite` 画图标：`item` 是普通类实例（非 `@Observed`），
   * 切收藏时只改字段不会触发重渲染 —— 真机上表现为「按了星标，提示说已收藏，星星却没变」。
   * 这两个是 `@State`，切换成功后再赋值，图标和颜色才会跟着变。
   */
  @State private favorite: boolean = false;
  @State private played: boolean = false;
  @State private seasons: MediaItem[] = [];
  @State private similar: MediaItem[] = [];
  @State private people: Object[] = [];
  /**
   * 当前选中的季在 `seasons` 中的下标（-1 = 尚未选中）。
   *
   * 取代了旧的 `expandedSeasonId` 手风琴：旧实现"点一季 → 往下展开一段纵向分集列表"，
   * 多季剧集里想翻到第 5 季要先滚过前四季的全部集数；而且展开状态叠在长列表里，
   * 用户很难判断"我现在看的是第几季"。改成 TAB 后，"选哪一季"与"这一季有哪几集"分开呈现。
   */
  @State private activeSeasonIndex: number = -1;
  /** 当前选中季的分集（横向剧集列表的数据源） */
  @State private episodes: MediaItem[] = [];
  /** 分集列表的加载状态（`UiState` 常量） */
  @State private episodesStatus: string = UiState.INITIAL;
  /**
   * 分集请求序号：每次切季 +1，响应回来时序号已过期就丢弃。
   *
   * 为什么必须要有：快速连点不同季标签时，先发的请求可能后到，
   * 不加这层会把**上一季的分集**盖到当前选中季的下面（内容与标签不符）。
   */
  private episodesSeq: number = 0;
  /**
   * 弹层状态 —— 参考项目用「一个 bindSheet 节点 + sheetKind 判别」承载所有详情页弹层，
   * 不再为每个弹层手写全屏遮罩 + 居中卡片 + 点遮罩关闭（原来有 4 套这样的代码）。
   * '' 表示关闭；其余取值见 `SheetContent()`。
   */
  @State private sheetShow: boolean = false;
  @State private sheetKind: string = '';
  /**
   * 弹层关闭后焦点要回到的控件 id（打开弹层的那个入口按钮）。
   *
   * bindSheet 关闭时不会把焦点还给触发控件；电视上没有触摸，焦点落在已卸载的
   * 弹层节点上时遥控器会彻底失效（方向键/确定键都没反应），所以必须显式回焦。
   */
  private sheetFocusReturn: string = '';

  /** 播放起播参数：-1 表示不指定轨道（交给服务端用默认轨），下拉里显示为「未选择」 */
  @State private audioStreamIndex: number = -1;
  @State private subtitleStreamIndex: number = -1;
  @State private forceTranscode: boolean = false;
  @State private mediaStreams: Object[] = [];
  @State private playlistItems: MediaItem[] = [];
  @State private playlistName: string = '';
  @State private playlistMessage: string = '';
  /** 播放列表行实测高度（焦点层透明按钮用，见 PlaylistSheet） */
  @State private playlistRowHeight: number = 0;
  @State private favoriting: boolean = false;

  aboutToAppear(): void {
    const params: Record<string, Object> = router.getParams() as Record<string, Object>;
    if (params !== undefined && params !== null) {
      const idVal: Object | undefined = params['itemId'];
      if (typeof idVal === 'string') {
        this.itemId = idVal;
      }
    }
    this.loadDetail();
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * 从「编辑元数据」页返回且**真的改过数据**时重载详情。
   *
   * 为什么不无条件重载：`loadDetail()` 会把季标签重置回第 1 季，
   * 而用户从播放页返回详情页时已选中的季不该被清掉（信号按 itemId 精确匹配、取走即清）。
   */
  onPageShow(): void {
    if (this.itemId.length === 0) {
      return;
    }
    if (ItemMetadataRefreshSignal.consume(this.itemId)) {
      this.refreshAfterReturn();
      return;
    }
    // 从播放页返回：服务端已更新进度与「已看」标记，不重载的话用户看到的是开播前的状态
    if (PlaybackReturnSignal.consume(this.itemId)) {
      this.refreshAfterReturn();
    }
  }

  /**
   * 从子页面返回后的重载 + 回焦。
   *
   * 重载会替换 `item`/`episodes`，分集列表的 ForEach key 含「已看」一位，整排会被重建，
   * 返回前停着的旧分集节点已销毁 —— 不补焦的话遥控器没有落点，用户会以为页面卡死。
   * 必须等重载完成再补焦，否则 160ms 后焦点又被随后的列表重建抖掉。
   */
  private async refreshAfterReturn(): Promise<void> {
    await this.reloadKeepingSeason();
    if (!TvMode.isTv()) {
      return;
    }
    // 等一帧让重建后的节点挂上焦点树
    setTimeout(() => {
      TvMode.requestFocus(this.getUIContext(), 'detail-play');
    }, 160);
  }

  /** 元数据改过后的重载：保留当前选中的季（否则会被重置回第 1 季） */
  private async reloadKeepingSeason(): Promise<void> {
    const season: number = this.activeSeasonIndex;
    await this.loadDetail();
    if (season > 0 && season < this.seasons.length) {
      await this.loadSeasonEpisodes(season);
    }
  }

  /** 打开条目元数据管理页（服务端三个控制器都是 RequiresElevation，入口仅管理员可见） */
  private openMetadataEditor(): void {
    if (this.item.id.length === 0) {
      return;
    }
    router.pushUrl({
      url: 'pages/ItemMetadataPage',
      params: {
        itemId: this.item.id,
        itemType: this.item.type,
        title: this.item.displayTitle()
      }
    });
  }

  /**
   * 音乐条目转交专用页面（专辑 / 艺术家 / 单曲）。
   *
   * 用 `replaceUrl`：本页已经请求过一次详情、且渲染不出音乐需要的控件，
   * 留在栈上只会让"返回"回到一个空页面。
   */
  private redirectMusic(): void {
    if (this.item.type === 'MusicArtist') {
      router.replaceUrl({
        url: 'pages/ArtistDetailPage',
        params: { artistId: this.item.id, artistName: this.item.displayTitle() }
      });
      return;
    }
    if (this.item.type === 'MusicAlbum') {
      router.replaceUrl({
        url: 'pages/AlbumDetailPage',
        params: {
          albumId: this.item.id,
          albumName: this.item.displayTitle(),
          artistName: this.item.albumArtist
        }
      });
      return;
    }
    // Audio：直接播放这一首
    router.replaceUrl({
      url: 'pages/MusicPlayerPage',
      params: {
        trackIds: [this.item.id],
        trackNames: [this.item.displayTitle()],
        startIndex: 0,
        artistName: this.item.albumArtist
      }
    });
  }

  private async loadDetail(): Promise<void> {
    if (this.itemId.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '缺少 itemId';
      return;
    }
    this.status = UiState.LOADING;
    const raw: string = await JellyfinNative.getItemDetail(this.itemId);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      this.status = UiState.ERROR;
      this.errorMsg = result.message.length > 0 ? result.message : '加载详情失败';
      return;
    }
    this.item = MediaItem.fromJson(result.data);
    this.favorite = this.item.isFavorite;
    this.played = this.item.isPlayed;
    this.people = JsonUtil.getArray(result.data, 'People');

    // 音乐条目转交专用页面。
    //
    // 为什么在这里兜一道：通用详情页没有任何音乐分支（它按 Movie/Series 那套渲染
    // 海报、演职人员、剧集列表），搜索结果、收藏、播放列表等入口都会跳到本页，
    // 用户从那些地方点进专辑/艺术家时若停在这里就等于"点进去什么都没有"。
    // 用 `replaceUrl` 而不是 `pushUrl`：避免留下一个"返回后仍是空详情页"的死循环。
    if (this.item.type === 'MusicAlbum' || this.item.type === 'MusicArtist' ||
      this.item.type === 'Audio') {
      this.redirectMusic();
      return;
    }
    this.seasons = MediaItem.fromArray(JsonUtil.extractItems(JsonUtil.getObject(result.data, 'Seasons')));
    if (this.seasons.length === 0) {
      this.seasons = MediaItem.fromArray(JsonUtil.getArray(result.data, 'Seasons'));
    }
    this.similar = MediaItem.fromArray(JsonUtil.extractItems(JsonUtil.getObject(result.data, 'Similar')));
    if (this.similar.length === 0) {
      this.similar = MediaItem.fromArray(JsonUtil.getArray(result.data, 'Similar'));
    }
    this.mediaStreams = [];
    const sources: Object[] = JsonUtil.getArray(result.data, 'MediaSources');
    if (sources.length > 0) {
      const src: ESObject = sources[0] as ESObject;
      this.mediaStreams = JsonUtil.getArray(src, 'MediaStreams');
    }
    this.status = UiState.SUCCESS;
    // 剧集详情默认选中第一季并加载分集：TAB 栏一进来就该有内容，
    // 而不是"空白一片等用户自己点一下"（旧的手风琴实现就是这样）。
    if (this.item.type === 'Series' && this.seasons.length > 0) {
      await this.loadSeasonEpisodes(0);
    }
  }

  /** 选中某一季（季标签栏的点击入口）；重复点已选中的季不重新请求，避免整排剧集闪烁重建 */
  private async selectSeason(index: number): Promise<void> {
    if (index === this.activeSeasonIndex) {
      return;
    }
    await this.loadSeasonEpisodes(index);
  }

  /**
   * 切季后回焦。季标签的 ForEach key 带选中态（不带的话选中下划线/字色不会重画），
   * 切换会重建整排标签，旧焦点节点销毁；重建完成后把焦点还给刚点的季。
   */
  private refocusSeason(index: number): void {
    setTimeout(() => {
      TvMode.requestFocus(this.getUIContext(), `season-${index}`);
    }, 120);
  }

  /** 分集加载失败后的重试入口（重新请求当前季） */
  private async retrySeasonEpisodes(): Promise<void> {
    await this.loadSeasonEpisodes(this.activeSeasonIndex);
  }

  /** 加载指定季的分集 */
  private async loadSeasonEpisodes(index: number): Promise<void> {
    if (index < 0 || index >= this.seasons.length) {
      return;
    }
    this.activeSeasonIndex = index;
    this.episodes = [];
    this.episodesStatus = UiState.LOADING;
    const seq: number = ++this.episodesSeq;
    const raw: string = await JellyfinNative.getSeasonEpisodes(this.itemId, this.seasons[index].id);
    // 用户在等待期间又切了季 → 这次响应已过期，直接丢弃
    if (seq !== this.episodesSeq) {
      return;
    }
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      this.episodesStatus = UiState.ERROR;
      return;
    }
    this.episodes = MediaItem.fromArray(JsonUtil.extractItems(result.data));
    this.episodesStatus = this.episodes.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
  }

  /**
   * 季标签文案。
   *
   * Jellyfin 的季名默认是英文 `Season 1`（服务器未做中文化时），而界面其余部分都是中文，
   * 直接显示很突兀。这里把 `Season N` 归一为 `第 N 季`、`Specials` 归一为 `特别篇`；
   * 其余名称（服务器自定义过季名的场景）原样显示，不擅自改写服务端数据。
   */
  private seasonTabLabel(season: MediaItem): string {
    const name: string = season.name.trim();
    if (name.length === 0) {
      return '未知季';
    }
    const prefix: string = 'season ';
    if (name.length > prefix.length && name.substring(0, prefix.length).toLowerCase() === prefix) {
      const num: string = name.substring(prefix.length).trim();
      if (this.isAllDigits(num)) {
        return `第 ${num} 季`;
      }
    }
    if (name.toLowerCase() === 'specials') {
      return '特别篇';
    }
    return name;
  }

  /** 纯数字判断（不依赖正则，避免 ArkTS 上 RegExp 的兼容差异） */
  private isAllDigits(text: string): boolean {
    if (text.length === 0) {
      return false;
    }
    for (let i = 0; i < text.length; i++) {
      const code: number = text.charCodeAt(i);
      if (code < 48 || code > 57) {
        return false;
      }
    }
    return true;
  }

  private async toggleFavorite(): Promise<void> {
    if (this.favoriting) return;
    this.favoriting = true;
    const next: boolean = !this.item.isFavorite;
    const raw: string = await JellyfinNative.toggleFavorite(this.item.id, next);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (result.ok) {
      this.item.isFavorite = next;
      this.favorite = next;
      this.showActionToast(next ? '已加入我的最爱' : '已取消收藏');
    } else {
      // 失败必须说出来：此前只在成功时更新图标，服务端 404 时用户看到的是
      // "点了星标没有任何反应"，既不知道失败也不知道为什么。
      this.showActionToast(result.message.length > 0 ? `收藏失败：${result.message}`
                                                     : '收藏失败（服务端未接受该请求）');
    }
    this.favoriting = false;
  }

  private async togglePlayed(): Promise<void> {
    const next: boolean = !this.item.isPlayed;
    const raw: string = await JellyfinNative.togglePlayed(this.item.id, next);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (result.ok) {
      this.item.isPlayed = next;
      this.played = next;
      this.showActionToast(next ? '已标记为已播放' : '已标记为未播放');
    } else {
      this.showActionToast(result.message.length > 0 ? `标记失败：${result.message}`
                                                     : '标记失败（服务端未接受该请求）');
    }
  }

  /** 操作结果用 toast 反馈（成功与失败都要可见，失败原因直接给用户看） */
  private showActionToast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 });
    } catch (err) {
      // toast 失败不影响状态更新本身
    }
  }

  private async openPlaylistPicker(): Promise<void> {
    const result: NativeResult = JellyfinNative.parseResult(await JellyfinNative.getPlaylists());
    if (!result.ok || result.data === null) {
      this.playlistItems = [];
      this.playlistMessage = result.message.length > 0 ? result.message : '加载播放列表失败';
    } else {
      this.playlistItems = MediaItem.fromArray(JsonUtil.extractItems(result.data));
      this.playlistMessage = '';
    }
    this.sheetKind = 'playlist';
    this.sheetShow = true;
  }

  private async addToPlaylist(playlistId: string): Promise<void> {
    let result: NativeResult;
    if (playlistId.length > 0) {
      result = JellyfinNative.parseResult(await JellyfinNative.addToPlaylist(playlistId, this.item.id));
    } else {
      const name: string = this.playlistName.trim();
      if (name.length === 0) {
        this.playlistMessage = '请输入播放列表名称';
        return;
      }
      result = JellyfinNative.parseResult(await JellyfinNative.createPlaylist(name, this.item.id));
    }
    if (!result.ok) {
      this.playlistMessage = result.message.length > 0 ? result.message : '播放列表操作失败';
      return;
    }
    this.playlistName = '';
    // 添加成功后关闭弹层（参考项目：改 sheetKind/sheetShow 即可，无需手写遮罩）
    this.sheetShow = false;
  }

  /**
   * 打开弹层 —— 参考项目的做法：只设置判别字段与显示开关，
   * 弹层本体由根节点上一个 `bindSheet` 负责（不再手写遮罩、居中卡片与"点遮罩关闭"）。
   */
  private openSheet(kind: string, returnFocusId: string): void {
    this.sheetFocusReturn = returnFocusId;
    this.sheetKind = kind;
    this.sheetShow = true;
  }

  /**
   * 待播放条目的类型（交给播放页决定回退顺序）。
   *
   * 本页播的往往**不是**当前详情条目：剧集播的是某一集、容器（合集/季/文件夹）播的是
   * 第一个子项。因此先按 id 在已加载的分集里找，找不到再退回当前条目类型 ——
   * 剧集播出的分集类型是 `Episode`，按 `Series` 判断同样会走转码优先，两者行为一致。
   */
  private itemTypeOf(id: string): string {
    for (let i = 0; i < this.episodes.length; i++) {
      if (this.episodes[i].id === id) {
        return this.episodes[i].type;
      }
    }
    return this.item.type;
  }

  private buildPlaybackOptions(): string {
    const opts: Record<string, Object> = {
      'audioStreamIndex': this.audioStreamIndex,
      'subtitleStreamIndex': this.subtitleStreamIndex,
      'enableDirectPlay': !this.forceTranscode,
      'enableDirectStream': !this.forceTranscode,
      'enableTranscoding': true
    };
    return JSON.stringify(opts);
  }

  /**
   * 交给播放页播放某个条目。
   *
   * `startPositionMs`：该条目的观看进度（`PlaybackPositionTicks` 是 100ns 单位）。
   * 传下去后播放器会在 `prepared` 之后 seek 到该位置 —— 否则「继续播放」等于从头再来，
   * 而"继续观看/进度条"也就名不副实。
   */
  private playItem(id: string, startPositionMs: number = 0): void {
    const resumeMs: number = startPositionMs > 1000 ? startPositionMs
                                                    : this.resumeMsForItem(id);
    router.pushUrl({
      url: 'pages/PlayerPage',
      params: {
        itemId: id,
        // 剧详情页 id：播某一集时播放页的 itemId 是集 id，返回刷新信号需要这个来对上详情页（任务#1565）
        seriesId: this.itemId,
        // 播放页据此决定"硬解失败后是否先让服务器转码"（见 PlayerPage.prefersServerTranscode）：
        // 电影/剧集优先转码，其余类型沿用直连→软解。
        itemType: this.itemTypeOf(id),
        title: this.item.name,
        playbackOptions: this.buildPlaybackOptions(),
        startPositionMs: resumeMs,
        // 把可切换的流列表带给播放页，使其能在**播放中**切换音频/字幕
        // （Jellyfin 的轨道选择是 PlaybackInfo 参数，切换后按原位置重新拉起播放即可，
        //   对硬解与软解两条路径都成立）
        mediaStreams: JSON.stringify(this.mediaStreams)
      }
    });
  }

  /** 该条目（或它的第一集）的续播位置（毫秒）；没有进度时返回 0 */
  /**
   * 主播放按钮文案。
   *
   * 有观看进度时显示「继续播放 · mm:ss」：既说明会从上次位置接着播，
   * 也把"上次看到哪儿"直接告诉用户（此前只有进度条，按钮永远写"播放"，点了却从头开始）。
   */
  private playButtonLabel(): string {
    const resumeMs: number = Math.floor(this.item.playbackPositionTicks / 10000);
    const compact: boolean = this.item.type === 'Series' || this.item.type === 'Episode';
    if (resumeMs > 1000) {
      // 剧集类按钮是固定宽度（150vp），带上时间会被裁掉，因此只在整行按钮上显示时间
      return compact ? '继续播放'
                     : `继续播放 · ${formatTicks(this.item.playbackPositionTicks)}`;
    }
    // 剧集（Series）按钮点下去播的是**当前选中季的第一集**（见 `startPlayback`），
    // 说成"本集"并不成立（详情页没有"当前集"这个概念）；单集（Episode）才是真的本集。
    if (this.item.type === 'Series') {
      return '播放';
    }
    return compact ? '播放本集' : '播放';
  }

  private resumeMsForItem(id: string): number {
    if (id === this.item.id) {
      return Math.floor(this.item.playbackPositionTicks / 10000);
    }
    for (let i = 0; i < this.episodes.length; i++) {
      if (this.episodes[i].id === id) {
        return Math.floor(this.episodes[i].playbackPositionTicks / 10000);
      }
    }
    return 0;
  }

  /**
   * 播放动作统一入口。
   *
   * 剧集（Series）**不能直接播放**：设备实测服务端对 `/Items/{seriesId}/PlaybackInfo`
   * 返回 **HTTP 500**（同一服务器对剧集条目 `/Items/{episodeId}/PlaybackInfo` 返回 200 并给出播放地址）。
   * 因此这里先解析出"第一季第一集"再交给播放器，与各 Jellyfin 客户端的行为一致。
   */
  private async startPlayback(): Promise<void> {
    if (this.item.type === 'Series') {
      // 优先播"当前选中那一季的第一集"：用户在第 3 季标签下按播放，播的应该是第 3 季，
      // 而不是被跳回第 1 季（旧实现固定取 `seasons[0]`，与界面上选中的季无关）。
      if (this.episodes.length > 0) {
        this.playItem(this.episodes[0].id);
        return;
      }
      if (this.seasons.length === 0) {
        this.errorMsg = '该剧集暂无可播放的分集';
        return;
      }
      const raw: string = await JellyfinNative.getSeasonEpisodes(this.item.id, this.seasons[0].id);
      const result: NativeResult = JellyfinNative.parseResult(raw);
      if (!result.ok) {
        this.errorMsg = result.message.length > 0 ? result.message : '加载分集失败';
        return;
      }
      const episodes: MediaItem[] = MediaItem.fromArray(JsonUtil.extractItems(result.data));
      if (episodes.length === 0) {
        this.errorMsg = '该剧集暂无可播放的分集';
        return;
      }
      this.playItem(episodes[0].id);
      return;
    }
    // 容器类条目（合集/播放列表/季/文件夹）**本身不是可播放媒体**：
    // 直接拿它的 id 去请求播放信息必然失败（与剧集同因）。
    // 这里解析出"第一个可播放子项"再交给播放器，与各 Jellyfin 客户端行为一致。
    if (this.item.type === 'BoxSet' || this.item.type === 'Playlist' ||
        this.item.type === 'Season' || this.item.type === 'Folder' || this.item.isFolder) {
      const firstId: string = await this.resolveFirstPlayableChild();
      if (firstId.length === 0) {
        this.errorMsg = '该条目暂无可播放的内容';
        return;
      }
      this.playItem(firstId);
      return;
    }
    this.playItem(this.item.id);
  }

  /** 取容器条目的第一个可播放子项 id；取不到返回空串 */
  private async resolveFirstPlayableChild(): Promise<string> {
    if (this.item.type === 'Playlist') {
      const raw: string = await JellyfinNative.getPlaylistItems(this.item.id, 0, 1);
      const result: NativeResult = JellyfinNative.parseResult(raw);
      if (!result.ok) {
        return '';
      }
      const items: MediaItem[] = MediaItem.fromArray(JsonUtil.extractItems(result.data));
      return items.length > 0 ? items[0].id : '';
    }
    // 季 → 分集；合集/文件夹 → 任意可播放子项（按名称排序取第一个）
    const query: Record<string, Object> = {
      'parentId': this.item.id,
      'startIndex': 0,
      'limit': 1,
      'recursive': true,
      'sortBy': 'SortName',
      'sortOrder': 'Ascending',
      'includeItemTypes': this.item.type === 'Season' ? 'Episode' : ''
    };
    const raw: string = await JellyfinNative.queryItems(JSON.stringify(query));
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      return '';
    }
    const items: MediaItem[] = MediaItem.fromArray(JsonUtil.extractItems(result.data));
    return items.length > 0 ? items[0].id : '';
  }

  private mediaInfoLabels(): string[] {
    const info: string[] = [];
    for (let i = 0; i < this.mediaStreams.length; i++) {
      const stream: ESObject = this.mediaStreams[i] as ESObject;
      const type: string = JsonUtil.getString(stream, 'Type', '').toLowerCase();
      const codec: string = JsonUtil.getString(stream, 'Codec', '');
      const width: number = JsonUtil.getNumber(stream, 'Width', 0);
      const height: number = JsonUtil.getNumber(stream, 'Height', 0);
      const bitRate: number = JsonUtil.getNumber(stream, 'BitRate', 0);
      if (type === 'video' && width > 0 && height > 0 && info.indexOf(`${width}x${height}`) < 0) {
        info.push(`${width}x${height}`);
      }
      if (codec.length > 0 && info.indexOf(codec.toUpperCase()) < 0) {
        info.push(codec.toUpperCase());
      }
      if (type === 'video' && bitRate > 0) {
        const rate: string = `${(bitRate / 1000000).toFixed(1)} Mbps`;
        if (info.indexOf(rate) < 0) {
          info.push(rate);
        }
      }
    }
    return info.slice(0, 6);
  }

  private personId(person: Object): string {
    return JsonUtil.itemId(person);
  }

  private personName(person: Object): string {
    const name: string = JsonUtil.itemName(person);
    return name.length > 0 ? name : '\u672a\u77e5';
  }

  /**
   * 演职人员头像 URL。
   *
   * **必须解析 `getImageUrl` 的返回值**：该桥接返回的是 JSON 信封
   * `{"ok":true,"status":200,"message":"ok","data":{"url":"…"}}`，不是裸 URL。
   * 早期实现写成 `return JellyfinNative.getImageUrl(...).trim()` —— 把整串 JSON
   * 当 URL 传给 `JellyfinImage`，取图必然失败，于是演员位只显示占位人形图标。
   * （海报/背景图走 `MediaItem.imageUrl()`，那里一直是 parseResult 后取 `data.url`，
   * 所以只有详情页的演员头像坏。）
   *
   * 服务端侧已排除：`People[].PrimaryImageTag` 有值，且
   * `GET /Items/{personId}/Images/Primary` 返回 200 image/jpeg。
   */
  private personImageUrl(person: Object): string {
    const id: string = this.personId(person);
    if (id.length === 0) {
      return '';
    }
    const tag: string = JsonUtil.getString(person as ESObject, 'PrimaryImageTag', '');
    const raw: string = JellyfinNative.getImageUrl(id, 'Primary', 200, tag);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      return '';
    }
    return JsonUtil.getString(result.data as ESObject, 'url', '');
  }

  private openPerson(person: Object): void {
    const id: string = this.personId(person);
    if (id.length > 0) {
      // 一并带上姓名：人物页直接用这个名字渲染头部，
      // 无需请求 /Users/{uid}/Items/{personId}（实测部分 Jellyfin 版本对该端点会挂起不响应）
      router.pushUrl({
        url: 'pages/PersonPage',
        params: { personId: id, personName: this.personName(person) }
      });
    }
  }

  /** 按类型取媒体流（与播放页 `streamsOfType` 同一口径） */
  private streamsOfType(type: string): Object[] {
    const out: Object[] = [];
    for (let i = 0; i < this.mediaStreams.length; i++) {
      const s: ESObject = this.mediaStreams[i] as ESObject;
      if (JsonUtil.getString(s, 'Type', '') === type) {
        out.push(this.mediaStreams[i]);
      }
    }
    return out;
  }

  private audioStreams(): Object[] {
    return this.streamsOfType('Audio');
  }

  private subtitleStreams(): Object[] {
    return this.streamsOfType('Subtitle');
  }

  /** 下拉项下标 → 媒体流真实 Index（下标 0 固定是「未选择」，不参与映射） */
  private streamIndexAt(list: Object[], optionIndex: number): number {
    if (optionIndex < 0 || optionIndex >= list.length) {
      return -1;
    }
    return JsonUtil.getNumber(list[optionIndex] as ESObject, 'Index', -1);
  }

  /** 当前选中的流在下拉里的位置（0 = 未选择） */
  private optionIndexOf(list: Object[], streamIndex: number): number {
    if (streamIndex < 0) {
      return 0;
    }
    for (let i = 0; i < list.length; i++) {
      if (JsonUtil.getNumber(list[i] as ESObject, 'Index', -1) === streamIndex) {
        return i + 1;
      }
    }
    return 0;
  }

  /** 下拉项标题：DisplayTitle 优先，缺失时退回 `Audio 1` / `Subtitle 2` 这类可读文本 */
  private streamOptionValue(stream: ESObject, kind: string): string {
    const displayTitle: string = JsonUtil.getString(stream, 'DisplayTitle',
      JsonUtil.getString(stream, 'Language', ''));
    if (displayTitle.length > 0) {
      return displayTitle;
    }
    return `${kind} ${JsonUtil.getNumber(stream, 'Index', -1)}`;
  }

  /**
   * 「音频」下拉：第 0 项固定「未选择」（不指定音轨，服务端按默认音轨起播），
   * 之后只列 Audio 流 —— 此前把视频流、字幕流也一并列了出来，
   * 与播放页按 `streamsOfType('Audio')` 取轨的口径不一致。
   */
  private audioOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: TRACK_DEFAULT_AUDIO }];
    const list: Object[] = this.audioStreams();
    for (let i = 0; i < list.length; i++) {
      options.push({ value: this.streamOptionValue(list[i] as ESObject, 'Audio') });
    }
    return options;
  }

  /** 「字幕」下拉：第 0 项「未选择」取代原来的「关闭」（两者含义同为不指定字幕轨） */
  private subtitleOptions(): SelectOption[] {
    const options: SelectOption[] = [{ value: TRACK_DEFAULT_SUBTITLE }];
    const list: Object[] = this.subtitleStreams();
    for (let i = 0; i < list.length; i++) {
      options.push({ value: this.streamOptionValue(list[i] as ESObject, 'Subtitle') });
    }
    return options;
  }

  /**
   * 关闭态按钮上的文字。
   *
   * 注意：`Select` 的 `.selected(n)` 只决定"选中第几项"，按钮上显示的文本由 `.value()` 给定
   * （SDK：value "Sets the text display of the select button itself"）。不设 `.value()` 时按钮是空的，
   * 于是"未选择"这个状态在界面上完全看不出来。
   */
  private audioOptionText(): string {
    const list: Object[] = this.audioStreams();
    const index: number = this.optionIndexOf(list, this.audioStreamIndex);
    return index === 0 ? TRACK_DEFAULT_AUDIO
                       : this.streamOptionValue(list[index - 1] as ESObject, 'Audio');
  }

  private subtitleOptionText(): string {
    const list: Object[] = this.subtitleStreams();
    const index: number = this.optionIndexOf(list, this.subtitleStreamIndex);
    return index === 0 ? TRACK_DEFAULT_SUBTITLE
                       : this.streamOptionValue(list[index - 1] as ESObject, 'Subtitle');
  }

  /**
   * 电视上 Select 的下拉弹层打不开（DPAD_CENTER 不转成点击），确定键改为循环切换。
   * 选项 0 固定是「未选择」，参与循环：切回它即恢复由服务端决定。
   */
  private cycleAudioTrack(): void {
    const list: Object[] = this.audioStreams();
    const next: number = (this.optionIndexOf(list, this.audioStreamIndex) + 1) % (list.length + 1);
    this.audioStreamIndex = next === 0 ? -1 : this.streamIndexAt(list, next - 1);
  }

  private cycleSubtitleTrack(): void {
    const list: Object[] = this.subtitleStreams();
    const next: number = (this.optionIndexOf(list, this.subtitleStreamIndex) + 1) % (list.length + 1);
    this.subtitleStreamIndex = next === 0 ? -1 : this.streamIndexAt(list, next - 1);
  }

  /** 构建媒体信息行 */
  @Builder
  MediaInfoRow() {
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(this.mediaInfoLabels(), (text: string) => {
        Text(text)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().textPrimary)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .backgroundColor(this.colors().surfacePressed)
          .borderRadius(8)
          .margin({ right: 8, bottom: 4 })
      }, (text: string) => text)
    }
    .width('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 12 })
  }

  /** 流信息描述文本 */
  private streamsSummary(): string {
    return this.mediaStreams.length > 0
      ? `${this.mediaStreams.length} 条媒体流`
      : '无媒体流信息';
  }

  /** 流条目数据结构 */
  private streamEntries(): StreamEntry[] {
    const entries: StreamEntry[] = [];
    for (let i = 0; i < this.mediaStreams.length; i++) {
      const s: ESObject = this.mediaStreams[i] as ESObject;
      const type: string = JsonUtil.getString(s, 'Type', '');
      const codec: string = JsonUtil.getString(s, 'Codec', '');
      const w: number = JsonUtil.getNumber(s, 'Width', 0);
      const h: number = JsonUtil.getNumber(s, 'Height', 0);
      const sizeLabel: string = (w > 0 && h > 0) ? `${w}x${h}` : '';
      entries.push({ type, codec, sizeLabel });
    }
    return entries;
  }

  /**
   * 详情页统一弹层 —— 参考项目「一个 bindSheet 节点 + sheetKind 判别」：
   * 通过 `sheetKind` 决定渲染哪一份内容，取代原来 4 套手写全屏遮罩。
   */
  @Builder
  SheetContent() {
    if (this.sheetKind === 'playOptions') {
      this.PlayOptionsSheet()
    } else if (this.sheetKind === 'mediaInfo') {
      this.MediaInfoDialog()
    } else if (this.sheetKind === 'markPlayed') {
      this.MarkPlayedSheet()
    } else if (this.sheetKind === 'playlist') {
      this.PlaylistSheet()
    }
  }

  /** 播放选项（强制转码 / 媒体信息 / 加入播放列表） */
  @Builder
  PlayOptionsSheet() {
    Column({ space: 8 }) {
      Text('\u64ad\u653e\u9009\u9879')
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
      /*
       * 强制转码行 = 「视觉层 + 透明焦点层」叠层（与 SettingsTile 同一套做法）。
       *
       * 原来这一行是 `Row().focusable(true)`，方向键根本进不来 —— 本平台只把
       * **文字标签 Button** 登记为焦点目标，可聚焦容器一律不登记。v1001085 TCL 实测：
       * 弹层打开后按方向键，焦点既不进入这一行、也不落在下方两个按钮上，而是飘到
       * 右上角一个看不见的节点（bindSheet 自带的关闭按钮，见 `showClose: false` 的注释），
       * 屏幕上只剩一个孤立蓝圈，按确定键毫无反应 —— 用户以为"弹层坏了"。
       */
      Stack({ alignContent: Alignment.Center }) {
        // ① 视觉层：标题 + 说明 + 开关（不参与焦点）
        Row() {
          Column({ space: 2 }) {
            Text('\u5f3a\u5236\u8f6c\u7801\u64ad\u653e')
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
            Text('\u4e0d\u8d70\u76f4\u63a5\u64ad\u653e\uff0c\u7531\u670d\u52a1\u5668\u8f6c\u7801\u540e\u64ad\u653e')
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.forceTranscode })
            .selectedColor(this.colors().brandPrimary)
            // 开关本身不参与焦点：它处理不了遥控器确定键（DPAD_CENTER），
            // 能聚焦会让光标停在上面却按不动（见 TvMode.handleConfirmKey）
            .focusable(false)
            .onChange((on: boolean) => {
              this.forceTranscode = on;
            })
        }
        .width('100%')
        .padding({ top: 8, bottom: 8, left: 12, right: 12 })
        /*
         * 量出内容真实高度交给焦点层。
         * 焦点层若写 `height('100%')`，在本平台会**反向撑高父容器**：v1001086 实测
         * 整张弹层卡片被拉成满屏、标题和下面两个按钮全被挤出可视区。
         * 与 `SettingCell` 同一套解法：内容 onAreaChange 量高 → 焦点层照抄。
         */
        .onAreaChange((_old: Area, now: Area) => {
          const h: number = Number(now.height);
          if (h > 0 && Math.abs(h - this.sheetRowHeight) > 1) {
            this.sheetRowHeight = h;
          }
        })

        // ② 焦点层：透明的"文字标签 Button"
        Button(' ')
          .id('sheet-play-transcode')
          .position({ x: 0, y: 0 })
          .width('100%')
          // 首帧还没量到高度时给个兜底值，避免出现 0 高焦点节点（拿到焦点却看不见环）
          .height(this.sheetRowHeight > 0 ? this.sheetRowHeight : TvMode.sz(56))
          .backgroundColor(this.focusKey === 'sheet-transcode'
            ? ThemeConstants.withAlpha(this.colors().brandPrimary, 0.12)
            : Color.Transparent)
          .border({
            width: this.focusKey === 'sheet-transcode' ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: 8
          })
          .focusable(true)
          .onFocus(() => {
            this.focusKey = 'sheet-transcode';
          })
          .onBlur(() => {
            if (this.focusKey === 'sheet-transcode') {
              this.focusKey = '';
            }
          })
          .onClick(() => {
            this.forceTranscode = !this.forceTranscode;
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.forceTranscode = !this.forceTranscode;
            })) {
              event.stopPropagation();
            }
          })
      }
      .width('100%')
      SecondaryButton({
        label: '\u5a92\u4f53\u4fe1\u606f',
        controlId: 'sheet-media-info',
        onTap: () => {
          this.sheetKind = 'mediaInfo';
        }
      })
      SecondaryButton({
        label: '\u52a0\u5165\u64ad\u653e\u5217\u8868',
        controlId: 'sheet-playlist-open',
        onTap: () => {
          this.openPlaylistPicker();
        }
      })
      TextButton({
        label: '\u5173\u95ed',
        controlId: 'sheet-play-close',
        onTap: () => {
          this.sheetShow = false;
        }
      })
        .margin({ top: 4 })
    }
    .width('100%')
    /*
     * 弹层内边距。
     *
     * `SheetSize.FIT_CONTENT` 按内容量宽，内容本身又是 `width('100%')`，等于让内容
     * 自己撑满卡片——结果卡片边缘就是内容边缘：标题、副标题、按钮全都贴着圆角，
     * 按钮左右两侧直接切在卡片弧线上（v1001084 TCL 实测，看着像被裁了一刀）。
     * 留出左右 24vp 才能让"卡片"这个概念立起来。
     */
    .padding({ left: 24, right: 24, top: 8, bottom: 16 })
    .alignItems(HorizontalAlign.Center)
    // 弹层内容创建后把光标送进来：否则遥控器焦点还停在外面的触发按钮上（被弹层卡片
    // 盖住，用户在屏上完全看不到焦点在哪），方向键第一次必然是"盲按"。
    // 走确认式申请：申请 → 等 onFocus 回执 → 没回执才补申请（假性成功在本平台很常见）。
    .onAppear(() => {
      this.focusSheetRow('sheet-play-transcode', 0);
    })
  }

  /**
   * 弹层内初始焦点的确认式申请（有界重试）。
   *
   * 判据是 `onFocus` 有没有把 `focusKey` 置上，而不是 `requestFocus` 有没有抛异常 ——
   * 本平台对未登记节点会"申请成功但不生效"（假性 HIT），只看异常会误判为已落焦。
   */
  private focusSheetRow(id: string, attempt: number): void {
    if (!TvMode.isTv() || attempt > 3) {
      return;
    }
    TvMode.requestFocus(this.getUIContext(), id);
    setTimeout(() => {
      // 只有"焦点还没到位"才补申请，已到位就绝不重申请（否则与引擎默认走焦互殴）
      if (this.focusKey.length === 0) {
        this.focusSheetRow(id, attempt + 1);
      }
    }, 150);
  }

  /** 标记已播放/未播放确认 */
  @Builder
  MarkPlayedSheet() {
    Column({ space: 8 }) {
      Text(this.item.isPlayed ? $r('app.string.play_mark_unplayed') : $r('app.string.play_mark_played'))
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
      Text(this.item.isPlayed ? '\u786e\u8ba4\u6807\u8bb0\u4e3a\u672a\u64ad\u653e\uff1f' : '\u786e\u8ba4\u6807\u8bb0\u4e3a\u5df2\u64ad\u653e\uff1f')
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontColor(this.colors().textSecondary)
        .margin({ bottom: 8 })
      PrimaryButton({
        label: this.item.isPlayed ? $r('app.string.play_mark_unplayed') : $r('app.string.play_mark_played'),
        controlId: 'sheet-mark-confirm',
        onTap: () => {
          this.togglePlayed();
          this.sheetShow = false;
        }
      })
      TextButton({
        label: '\u53d6\u6d88',
        controlId: 'sheet-mark-cancel',
        onTap: () => {
          this.sheetShow = false;
        }
      })
    }
    .width('100%')
    /*
     * 弹层内边距。
     *
     * `SheetSize.FIT_CONTENT` 按内容量宽，内容本身又是 `width('100%')`，等于让内容
     * 自己撑满卡片——结果卡片边缘就是内容边缘：标题、副标题、按钮全都贴着圆角，
     * 按钮左右两侧直接切在卡片弧线上（v1001084 TCL 实测，看着像被裁了一刀）。
     * 留出左右 24vp 才能让"卡片"这个概念立起来。
     */
    .padding({ left: 24, right: 24, top: 8, bottom: 16 })
    .alignItems(HorizontalAlign.Center)
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), 'sheet-mark-confirm');
    })
  }

  /** 加入播放列表（新建 + 选择已有） */
  @Builder
  PlaylistSheet() {
    Column({ space: 8 }) {
      Text('\u52a0\u5165\u64ad\u653e\u5217\u8868')
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
      TextInput({ text: this.playlistName, placeholder: '\u65b0\u5efa\u64ad\u653e\u5217\u8868\u540d\u79f0' })
        .width('100%')
        .height(ThemeConstants.INPUT_HEIGHT)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .backgroundColor(this.colors().pageBackground)
        .fontColor(this.colors().textPrimary)
        .placeholderColor(this.colors().textTertiary)
        .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.COVER_RADIUS })
        .id('sheet-playlist-input')
        .onChange((value: string) => {
          this.playlistName = value;
        })
        // 输入框会吞掉方向键（移动光标），DOWN 必须手动交给下方按钮，否则遥控器走不出去
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '',
            'sheet-playlist-create')) {
            event.stopPropagation();
          }
        })
      if (this.playlistMessage.length > 0) {
        Text(this.playlistMessage)
          .fontSize(ThemeConstants.META_MEDIUM)
          .fontColor(this.colors().error)
          .width('100%')
      }
      PrimaryButton({
        label: '\u65b0\u5efa\u5e76\u6dfb\u52a0',
        controlId: 'sheet-playlist-create',
        onTap: () => {
          this.addToPlaylist('');
        }
      })
      if (this.playlistItems.length > 0) {
        List({ space: 4 }) {
          ForEach(this.playlistItems, (playlist: MediaItem) => {
            ListItem() {
              /*
               * 叠层结构（同 PlayOptionsSheet 的强制转码行、UserSwitchRow、TrackRow）：
               * bindSheet 内容在 Android 侧是独立 APPLICATION_PANEL 子窗口，
               * `Button({type}) { 子节点 }` 在弹层里不登记进焦点树
               * （v1001085 转码行、UsersPage 编辑弹层两次实测），所以视觉行不参与焦点，
               * 上面盖透明**标签**按钮承担焦点/确定键，并登记 id（弹层内
               * requestFocus 只能按 id 直达，见 docs「弹层关闭后焦点失效」）。
               */
              Stack({ alignContent: Alignment.TopStart }) {
                // ① 视觉层
                Row() {
                  Text(playlist.name)
                    .fontSize(ThemeConstants.BODY_MEDIUM)
                    .fontColor(this.colors().textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .width('100%')
                .padding({ top: 10, bottom: 10 })
                .borderRadius(ThemeConstants.CHIP_RADIUS)
                .onAreaChange((_old: Area, now: Area) => {
                  // 焦点层不能用 '100%'（List 里会解析成整个列表视口，同 SettingCell 在 Scroll 的坑）
                  const h: number = Number(now.height);
                  if (h > 0 && Math.abs(h - this.playlistRowHeight) > 1) {
                    this.playlistRowHeight = h;
                  }
                })

                // ② 焦点层：透明标签按钮
                Button(' ')
                  .id(`sheet-pl-${playlist.id}`)
                  .width('100%')
                  .height(this.playlistRowHeight > 0 ? this.playlistRowHeight : TvMode.sz(44))
                  .padding({ left: 0, right: 0 })
                  .backgroundColor(Color.Transparent)
                  .borderRadius(ThemeConstants.CHIP_RADIUS)
                  .border({
                    width: this.focusKey === `sheet-pl-${playlist.id}` ? TvMode.focusRingWidth() : 0,
                    color: this.colors().brandPrimary,
                    radius: ThemeConstants.CHIP_RADIUS
                  })
                  .focusable(true)
                  .onFocus(() => {
                    this.focusKey = `sheet-pl-${playlist.id}`;
                  })
                  .onBlur(() => {
                    if (this.focusKey === `sheet-pl-${playlist.id}`) {
                      this.focusKey = '';
                    }
                  })
                  .onClick(() => {
                    this.addToPlaylist(playlist.id);
                  })
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleConfirmKey(event, () => {
                      this.addToPlaylist(playlist.id);
                    })) {
                      event.stopPropagation();
                    }
                  })
              }
              .width('100%')
            }
          }, (playlist: MediaItem) => playlist.id)
        }
        .width('100%')
        .height(Math.min(180, this.playlistItems.length * 44))
        .scrollBar(BarState.Auto)
      }
      TextButton({
        label: '\u53d6\u6d88',
        controlId: 'sheet-playlist-cancel',
        onTap: () => {
          this.sheetShow = false;
        }
      })
    }
    .width('100%')
    /*
     * 弹层内边距。
     *
     * `SheetSize.FIT_CONTENT` 按内容量宽，内容本身又是 `width('100%')`，等于让内容
     * 自己撑满卡片——结果卡片边缘就是内容边缘：标题、副标题、按钮全都贴着圆角，
     * 按钮左右两侧直接切在卡片弧线上（v1001084 TCL 实测，看着像被裁了一刀）。
     * 留出左右 24vp 才能让"卡片"这个概念立起来。
     */
    .padding({ left: 24, right: 24, top: 8, bottom: 16 })
    .alignItems(HorizontalAlign.Center)
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), 'sheet-playlist-create');
    })
  }

  /** 媒体流列表高度：按条数算（每行 ≈33vp，最多 8 行），避免固定高度切掉最后一行 */
  private streamListHeight(): number {
    const rows: number = Math.min(this.streamEntries().length, 8);
    return Math.max(1, rows) * 33;
  }

  /** 完整媒体流信息（作为 sheet 内容渲染，不再自带遮罩与卡片外壳） */
  @Builder
  MediaInfoDialog() {
    Column({ space: 8 }) {
      Text($r('app.string.media_info_title'))
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
      Text(this.streamsSummary())
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
      List({ space: 4 }) {
        ForEach(this.streamEntries(), (entry: StreamEntry) => {
          ListItem() {
            Row() {
              Text(entry.type)
                .fontSize(ThemeConstants.BADGE_LABEL)
                .fontColor(this.colors().brandPrimary)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .backgroundColor(this.colors().surfacePressed)
                .borderRadius(5)
              Text(entry.codec)
                .fontSize(ThemeConstants.META_SMALL)
                .fontColor(this.colors().textPrimary)
                .margin({ left: 8 })
              Text(entry.sizeLabel)
                .fontSize(ThemeConstants.META_SMALL)
                .fontColor(entry.sizeLabel.length > 0 ? this.colors().textSecondary : Color.Transparent)
                .margin({ left: 8 })
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
          }
        }, (_: StreamEntry, idx: number) => `${idx}`)
      }
      .width('100%')
      /*
       * 高度按条数算，不要写死。
       *
       * 原来固定 `height(200)`：v1001087 实测 7 条媒体流时，第 7 行
       * （EmbeddedImage）正好被列表底边**从中间切开**，"关闭"按钮紧贴着切面，
       * 看着像渲染错位。行高 = 6+6 内边距 + 17 字号 ≈ 29vp，加 4vp 行间距取 33vp；
       * 超过 8 条才封顶让列表自己滚。
       */
      .height(this.streamListHeight())
      .scrollBar(BarState.Auto)
      TextButton({
        label: '\u5173\u95ed',
        controlId: 'sheet-info-close',
        onTap: () => {
          this.sheetShow = false;
        }
      })
        .margin({ top: 8 })
    }
    .width('100%')
    /*
     * 弹层内边距。
     *
     * `SheetSize.FIT_CONTENT` 按内容量宽，内容本身又是 `width('100%')`，等于让内容
     * 自己撑满卡片——结果卡片边缘就是内容边缘：标题、副标题、按钮全都贴着圆角，
     * 按钮左右两侧直接切在卡片弧线上（v1001084 TCL 实测，看着像被裁了一刀）。
     * 留出左右 24vp 才能让"卡片"这个概念立起来。
     */
    .padding({ left: 24, right: 24, top: 8, bottom: 16 })
    .alignItems(HorizontalAlign.Center)
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), 'sheet-info-close');
    })
  }

  /**
   * 季标签栏（横向可滚动）。
   *
   * 用横向 `List` 而不是 `Row() + ForEach`：季数多的剧（20+ 季）在 `Row` 里会被挤到
   * 每季只剩几个字，`List` 则可以滑动。选中态 = 品牌色文字 + 品牌色下划线。
   */
  /**
   * 季标签的选中下划线（叠在 Button 上的装饰层，不参与焦点）。
   *
   * **只能用固定尺寸 + `align: Bottom` 定位**：`overlay` 里写 `width('100%')`
   * 时百分比按的是外层 List/ListItem 的宽度而不是被叠加的 Button —— v1001090 实测
   * 下划线飘到屏幕正中（x≈527，应为标签正下方 x≈48）。
   * 未选中用透明色占位，保证选中/未选中高度一致、不会跳动。
   */
  @Builder
  SeasonUnderline(on: boolean) {
    Row()
      .width(24)
      .height(2)
      .borderRadius(1)
      .backgroundColor(on ? this.colors().brandPrimary : Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  SeasonTabs() {
    List({ space: 14 }) {
      ForEach(this.seasons, (season: MediaItem, index: number) => {
        ListItem() {
          /*
           * 季标签必须是「文字标签 Button」。
           *
           * 原来这里是 `Column().focusable(true)` + 自绘焦点环 —— 方向键**永远进不来**：
           * 本平台只把文字标签 Button 登记为焦点目标，可聚焦容器不登记。
           * v1001089 TCL 实测：分集卡片按 UP，焦点直接跳过「第 1 季」冲到上面的播放按钮。
           * 单季时看不出问题（自动选中），多季剧集就是**功能死路**：没法切季。
           *
           * 标签内容本来就是一行文字，直接用 `Button(label)` 表达，不需要叠层；
           * 选中下划线用 `.overlay()` 画在最上层（装饰层，不参与焦点）。
           */
          Button(this.seasonTabLabel(season))
            .id(`season-${index}`)
            .fontSize(ThemeConstants.META_MEDIUM)
            .fontWeight(index === this.activeSeasonIndex ? FontWeight.Medium : FontWeight.Regular)
            .fontColor(index === this.activeSeasonIndex
              ? this.colors().brandPrimary
              : this.colors().textSecondary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 8, right: 8 })
            .height(seasonTabsHeight())
            .borderRadius(8)
            // 焦点环显式驱动（stateStyles.focused 本平台只加不清）
            .border({
              width: this.focusKey === `season-${index}` ? TvMode.focusRingWidth() : 0,
              color: this.colors().brandPrimary,
              radius: 8
            })
            .overlay(this.SeasonUnderline(index === this.activeSeasonIndex),
              { align: Alignment.Bottom, offset: { x: 0, y: -2 } })
            .onFocus(() => {
              this.focusKey = `season-${index}`;
            })
            .onBlur(() => {
              if (this.focusKey === `season-${index}`) {
                this.focusKey = '';
              }
            })
            .onClick(() => {
              this.selectSeason(index);
              this.refocusSeason(index);
            })
            // 遥控器确定键（ArkUI-X 不会把 DPAD_CENTER 交给 onClick）
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                this.selectSeason(index);
                this.refocusSeason(index);
              })) {
                event.stopPropagation();
              }
            })
        }
      }, (season: MediaItem, index: number) =>
        `${season.id}_${index}_${this.activeSeasonIndex === index ? 1 : 0}`)
    }
    .listDirection(Axis.Horizontal)
    .scrollBar(BarState.Off)
    .height(seasonTabsHeight())
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
    .width('100%')
  }

  /** 演职人员横滑 */
  @Builder
  PeopleRow(people: Object[]) {
    Column() {
      Text('\u6f14\u804c\u4eba\u5458')
        .fontSize(ThemeConstants.TITLE_SMALL)
        .fontColor(this.colors().textPrimary)
        .padding({ left: ThemeConstants.PAGE_PADDING, top: 8, bottom: 8 })
        .width('100%')
      List({ space: 12 }) {
        ForEach(people, (p: Object, index: number) => {
          ListItem() {
            // 根用 `Button`：容器 `.focusable(true)` 在本平台登记不进焦点树（同 MediaCard）
            Button({ type: ButtonType.Normal, stateEffect: false }) {
              Column({ space: 4 }) {
                JellyfinImage({
                  url: this.personImageUrl(p),
                  imgWidth: 72,
                  imgHeight: 72,
                  cornerRadius: 36,
                  placeholderIcon: 'person'
                })
                Text(this.personName(p))
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.colors().textPrimary)
                  .maxLines(1)
                  .width(72)
                  .textAlign(TextAlign.Center)
              }
              .width(72)
            }
            .width(72)
            .padding(0)
            .backgroundColor(Color.Transparent)
            .focusable(true)
            .stateStyles({
            })
            // 焦点环显式驱动（stateStyles.focused 本平台只加不清），键按人区分 ——
            // 原先全页共用一个布尔，导致这一排 9 个头像同时亮框（见 focusKey 说明）
            .border({
              width: this.focusKey === `person-${index}` ? TvMode.focusRingWidth() : 0,
              color: this.focusKey === `person-${index}`
                ? this.colors().brandPrimary
                : Color.Transparent,
              radius: 12
            })
            .shadow(this.focusKey === `person-${index}`
              ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
              : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
            .animation({ duration: 160, curve: Curve.EaseOut })
            .onFocus(() => {
              this.focusKey = `person-${index}`;
            })
            .onBlur(() => {
              if (this.focusKey === `person-${index}`) {
                this.focusKey = '';
              }
            })
            .onClick(() => {
              this.openPerson(p);
            })
            // 遥控器确定键（ArkUI-X 不会把 DPAD_CENTER 交给 onClick）
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                this.openPerson(p);
              })) {
                event.stopPropagation();
              }
            })
          }
        }, (p: Object, index: number) => `${this.personId(p)}_${index}`)
      }
      .listDirection(Axis.Horizontal)
      .height(110)
      .scrollBar(BarState.Off)
      .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
      // 横向 List 的宽度默认随内容自适应：演职人员少时整排会缩成内容宽，
      // 再被外层 Column 的默认居中排到屏幕中间。这里显式占满宽度，
      // 让第一位始终贴 16vp 左边界（与海报/简介/标题以及货架列表一致）。
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack() {
      if (this.status !== UiState.SUCCESS) {
        Column() {
          PageHeader({
            title: '\u8be6\u60c5',
            onBack: () => {
              router.back();
            }
          })
          if (this.status === UiState.LOADING || this.status === UiState.REFRESHING) {
            LoadingState()
          } else if (this.status === UiState.ERROR) {
            EmptyState({
              message: this.errorMsg.length > 0 ? this.errorMsg : '加载失败',
              actionLabel: '重试',
              onAction: () => {
                this.loadDetail();
              }
            })
          } else if (this.status === UiState.EMPTY) {
            EmptyState({ message: '暂无数据' })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().pageBackground)
      } else {
        Scroll() {
          Column() {
            // 顶部背景横幅（BackdropBanner）—— 影院级首屏：剧照铺底、顶栏浮在图上、
            // 海报与信息块整体上移压住背景底部，形成"海报浮在剧照前"的层次。
            Stack({ alignContent: Alignment.TopStart }) {
              // 与页面其余封面一致，经 JellyfinImage 取图：避免 Image(远程URL) 走 ArkUI
              // 自带网络栈（大图库下 fd 逼近上限会 abort），也避免把请求 URL 交给外部组件。
              JellyfinImage({
                url: this.item.imageUrl(900, 'Backdrop'),
                fillMode: true
              })
                .width('100%')
                .height(heroHeight())
              // 三段渐变：顶部压暗（托住返回键，亮剧照上也能看清）→ 中部保留画面
              // → 底部收进页面底色（与下方内容无缝衔接，不再出现硬边）
              Column()
                .width('100%')
                .height(heroHeight())
                .linearGradient({
                  angle: 180,
                  colors: [
                    [this.colors().scrim, 0.0],
                    ['#00000000', 0.26],
                    [this.colors().posterScrim, 0.74],
                    [this.colors().pageBackground, 1.0]
                  ]
                })
              // 透明顶栏：返回键直接浮在剧照上，不再单独占一行、也不打断画面
              PageHeader({
                title: '',
                transparent: true,
                // 本页的主操作是「播放」：数据加载完成后由播放键接管初始焦点。
                // 顶栏若继续按默认时机（0/160/340ms）申请返回键，会把刚落上的播放键顶掉 ——
                // TCL 实机就是这个表现：进详情页光标停在左上角返回键，一按确定就退出页面。
                autoFocusBack: false,
                onBack: () => {
                  router.back();
                }
              })
            }
            .width('100%')
            .height(heroHeight())

            // 海报 + 信息区
            Row({ space: 16 }) {
              JellyfinImage({
                url: this.item.imageUrl(600, 'Primary'),
                imgWidth: ThemeConstants.DETAIL_POSTER_WIDTH,
                imgHeight: ThemeConstants.DETAIL_POSTER_HEIGHT,
                cornerRadius: ThemeConstants.POSTER_RADIUS
              })
                // 海报抬升投影 + 细描边：压住背景剧照时两者不会糊成一片
                .shadow(TvMode.restingCardShadow(this.colors().posterShadow))
                .border({
                  width: 1,
                  color: this.colors().divider,
                  radius: ThemeConstants.POSTER_RADIUS
                })
              Column({ space: 8 }) {
                Text(this.item.name)
                  .fontSize(ThemeConstants.TITLE_LARGE)
                  .fontColor(this.colors().textPrimary)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(this.item.metaLine())
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.colors().textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  if (this.item.hasTypeLabel()) {
                    Text(this.item.typeLabel())
                      .fontSize(ThemeConstants.LABEL_SMALL)
                      .fontColor(this.colors().textPrimary)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.colors().surfacePressed)
                      .borderRadius(8)
                      .margin({ right: 8, bottom: 4 })
                  }
                  ForEach(this.item.genres.slice(0, 3), (genre: string) => {
                    Text(genre)
                      .fontSize(ThemeConstants.LABEL_SMALL)
                      .fontColor(this.colors().textPrimary)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .backgroundColor(this.colors().surfacePressed)
                      .borderRadius(8)
                      .margin({ right: 8, bottom: 4 })
                  }, (genre: string) => genre)
                }
                .width('100%')
                // 播放按钮行 —— 主操作按参考项目规格（48vp / 12vp 圆角 / 品牌实底 + 微光投影），
                // 其余操作用 40vp 圆形图标按钮 + 系统符号（原来用的是 ▼ ★ ⏱ ⋮ 文本字符）
                Flex({ wrap: FlexWrap.Wrap }) {
                  Button(this.playButtonLabel(),
                    { type: ButtonType.Normal, stateEffect: false })
                    .id('detail-play')
                    .height(ThemeConstants.BUTTON_HEIGHT)
                    // 电视上不再撑满整行：1920px 宽的主按钮像一条横幅，
                    // 既压掉了右侧的图标操作行，也不符合"主操作是个按钮"的直觉
                    .width(this.item.type === 'Series' || this.item.type === 'Episode'
                      ? 150
                      : (TvMode.isTv() ? TvMode.sz(240) : '100%'))
                    .fontSize(ThemeConstants.TITLE_MEDIUM)
                    .fontWeight(FontWeight.Medium)
                    .backgroundColor(this.colors().brandPrimary)
                    .fontColor(this.colors().onBrand)
                    .borderRadius(ThemeConstants.BUTTON_RADIUS)
                    .shadow({
                      radius: 10,
                      color: this.colors().buttonShadow,
                      offsetX: 0,
                      offsetY: 4
                    })
                    // 可聚焦：详情页的主操作，遥控器进入本页后光标直接落在这里
                    .focusable(true)
                    .stateStyles({
                      pressed: {
                        .backgroundColor(this.colors().brandPrimaryPressed)
                      }
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清）；主按钮用高亮白描边 + 品牌外发光
      .border({
        width: this.focusKey === 'detail-play' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'detail-play' ? this.colors().textPrimary : Color.Transparent,
        radius: ThemeConstants.BUTTON_RADIUS
      })
      .shadow(this.focusKey === 'detail-play'
        ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
        : { radius: 10, color: this.colors().buttonShadow, offsetX: 0, offsetY: 4 })
      .animation({ duration: 160, curve: Curve.EaseOut })
      .onFocus(() => {
        this.focusKey = 'detail-play';
      })
      .onBlur(() => {
        if (this.focusKey === 'detail-play') {
          this.focusKey = '';
        }
      })
                    .margin({ right: 4, bottom: 4 })
                    .onClick(() => {
                      // 走统一入口：剧集会先解析分集（系列条目本身无法直接播放）
                      this.startPlayback();
                    })
                    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
                    .onKeyEvent((event: KeyEvent) => {
                      if (TvMode.handleConfirmKey(event, () => {
                        this.startPlayback();
                      })) {
                        event.stopPropagation();
                      }
                    })
                    // 详情数据异步返回后按钮才创建：创建时主动要焦点（页面 onAppear 时按钮还不存在）
                    .onAppear(() => {
                      // 确认式多轮申请：单发会"假性成功"（本平台通病），
                      // 而顶栏返回键也会在 0/160/340ms 申请焦点 —— 主操作必须后到且更坚决。
                      // 顶栏那边已关掉 autoFocusBack（见上面加载完成态的 PageHeader），不会来回抢。
                      TvMode.requestFocus(this.getUIContext(), 'detail-play');
                      setTimeout(() => {
                        if (this.focusKey !== 'detail-play') {
                          TvMode.requestFocus(this.getUIContext(), 'detail-play');
                        }
                      }, 200);
                      setTimeout(() => {
                        if (this.focusKey !== 'detail-play') {
                          TvMode.requestFocus(this.getUIContext(), 'detail-play');
                        }
                      }, 450);
                    })
                  AppIconButton({
                    icon: $r('sys.symbol.chevron_down'),
                    variant: 'surface',
                    iconSize: 18,
                    controlId: 'detail-play-options',
                    onTap: () => {
                      this.openSheet('playOptions', 'detail-play-options');
                    }
                  })
                    .margin({ right: 4, bottom: 4 })
                  AppIconButton({
                    icon: this.favorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'),
                    variant: this.favorite ? 'soft' : 'surface',
                    iconSize: 19,
                    controlId: 'detail-favorite',
                    onTap: () => {
                      this.toggleFavorite();
                    }
                  })
                    .margin({ right: 4, bottom: 4 })
                  AppIconButton({
                    icon: $r('sys.symbol.clock'),
                    variant: 'surface',
                    iconSize: 18,
                    iconColorOverride: this.played ? this.colors().success : '',
                    controlId: 'detail-mark-played',
                    onTap: () => {
                      this.openSheet('markPlayed', 'detail-mark-played');
                    }
                  })
                    .margin({ right: 4, bottom: 4 })
                  if (AppViewModel.getInstance().isAdmin) {
                    AppIconButton({
                      icon: $r('sys.symbol.doc_text'),
                      variant: 'surface',
                      iconSize: 18,
                      controlId: 'detail-metadata',
                      onTap: () => {
                        this.openMetadataEditor();
                      }
                    })
                      .margin({ right: 4, bottom: 4 })
                  }
                  AppIconButton({
                    icon: $r('sys.symbol.ellipsis_circle'),
                    variant: 'surface',
                    iconSize: 18,
                    controlId: 'detail-more',
                    onTap: () => {
                      // 更多菜单：直接打开媒体信息弹层
                      this.openSheet('mediaInfo', 'detail-more');
                    }
                  })
                    .margin({ bottom: 4 })
                }
                .width('100%')
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            // 整块上移压住剧照底部（负边距不参与布局分配，只做层叠观感）
            .margin({ top: -TvMode.sz(44) })
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 0, bottom: 4 })

            // 音频/字幕选择器（如果有多个音轨或字幕轨）
            if (this.mediaStreams.length > 1) {
              Column() {
                Text('\u97f3\u9891 / \u5b57\u5e55')
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.colors().textSecondary)
                  .padding({ left: ThemeConstants.PAGE_PADDING, bottom: 4 })
                  .width('100%')
                Row({ space: 12 }) {
                  // 音频轨选择（未选择 = 不指定音轨，由服务端用默认音轨）
                  // 外裹 Button：容器 `.focusable(true)` 在本平台登记不进焦点树
                  Button({ type: ButtonType.Normal, stateEffect: false }) {
                    Column() {
                      Select(this.audioOptions())
                        .value(this.audioOptionText())
                        .selected(this.optionIndexOf(this.audioStreams(), this.audioStreamIndex))
                        .backgroundColor(this.colors().surfacePressed)
                        .fontColor(this.colors().textPrimary)
                        .height(40)
                        .width('100%')
                        .border({ width: 1, color: this.colors().divider, radius: 4 })
                        .padding({ left: 12, right: 12 })
                        .focusable(false)
                        .onSelect((index: number, _value: string) => {
                          this.audioStreamIndex = index === 0
                            ? -1
                            : this.streamIndexAt(this.audioStreams(), index - 1);
                        })
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .focusable(true)
                  .stateStyles({
                  })
                  // 焦点环显式驱动（stateStyles.focused 本平台只加不清），键分音轨/字幕轨
                  .border({
                    width: this.focusKey === 'detail-audio' ? TvMode.focusRingWidth() : 0,
                    color: this.focusKey === 'detail-audio'
                      ? this.colors().brandPrimary
                      : Color.Transparent,
                    radius: 4
                  })
                  .onFocus(() => {
                    this.focusKey = 'detail-audio';
                  })
                  .onBlur(() => {
                    if (this.focusKey === 'detail-audio') {
                      this.focusKey = '';
                    }
                  })
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleConfirmKey(event, () => {
                      this.cycleAudioTrack();
                    })) {
                      event.stopPropagation();
                    }
                  })
                  // 字幕轨选择（未选择 = 不指定字幕轨，由服务端决定）
                  // 外裹 Button：容器 `.focusable(true)` 在本平台登记不进焦点树
                  Button({ type: ButtonType.Normal, stateEffect: false }) {
                    Column() {
                      Select(this.subtitleOptions())
                        .value(this.subtitleOptionText())
                        .selected(this.optionIndexOf(this.subtitleStreams(), this.subtitleStreamIndex))
                        .backgroundColor(this.colors().surfacePressed)
                        .fontColor(this.colors().textPrimary)
                        .height(40)
                        .width('100%')
                        .border({ width: 1, color: this.colors().divider, radius: 4 })
                        .padding({ left: 12, right: 12 })
                        .focusable(false)
                        .onSelect((index: number, _value: string) => {
                          this.subtitleStreamIndex = index === 0
                            ? -1
                            : this.streamIndexAt(this.subtitleStreams(), index - 1);
                        })
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .focusable(true)
                  .stateStyles({
                  })
                  // 焦点环显式驱动（stateStyles.focused 本平台只加不清），键分音轨/字幕轨
                  .border({
                    width: this.focusKey === 'detail-subtitle' ? TvMode.focusRingWidth() : 0,
                    color: this.focusKey === 'detail-subtitle'
                      ? this.colors().brandPrimary
                      : Color.Transparent,
                    radius: 4
                  })
                  .onFocus(() => {
                    this.focusKey = 'detail-subtitle';
                  })
                  .onBlur(() => {
                    if (this.focusKey === 'detail-subtitle') {
                      this.focusKey = '';
                    }
                  })
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleConfirmKey(event, () => {
                      this.cycleSubtitleTrack();
                    })) {
                      event.stopPropagation();
                    }
                  })
                }
                .width('100%')
                .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 4, bottom: 8 })
              }
              .width('100%')
            }

            // 简介
            if (this.item.overview.length > 0) {
              Text(this.item.overview)
                .fontSize(ThemeConstants.BODY_MEDIUM)
                .fontColor(this.colors().textPrimary)
                .lineHeight(TvMode.sz(22))
                .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 4, bottom: 16 })
                .width('100%')
            }

            // 演职人员
            if (this.people.length > 0) {
              this.PeopleRow(this.people)
            }

            // 媒体信息
            if (this.mediaInfoLabels().length > 0) {
              this.MediaInfoRow();
            }

            // 季-集浏览（Series 类型）：季用 TAB 切换，分集横向排列
            if (this.item.type === 'Series' && this.seasons.length > 0) {
              Column() {
                Text('\u5b63\u4e0e\u96c6')
                  .fontSize(ThemeConstants.TITLE_SMALL)
                  .fontColor(this.colors().textPrimary)
                  .padding({ left: ThemeConstants.PAGE_PADDING, top: 8, bottom: 4 })
                  .width('100%')

                this.SeasonTabs()

                if (this.episodesStatus === UiState.LOADING) {
                  Row() {
                    LoadingProgress()
                      .width(28)
                      .height(28)
                      .color(this.colors().brandPrimary)
                  }
                  .width('100%')
                  .height(episodeShelfHeight())
                  .justifyContent(FlexAlign.Center)
                } else if (this.episodes.length === 0) {
                  Row() {
                    Text(this.episodesStatus === UiState.ERROR
                      ? '\u5206\u96c6\u52a0\u8f7d\u5931\u8d25\uff0c\u70b9\u51fb\u91cd\u8bd5'
                      : '\u672c\u5b63\u6682\u65e0\u53ef\u64ad\u653e\u7684\u5206\u96c6')
                      .fontSize(ThemeConstants.META_SMALL)
                      .fontColor(this.episodesStatus === UiState.ERROR
                        ? this.colors().brandPrimary
                        : this.colors().textTertiary)
                  }
                  .width('100%')
                  .height(episodeShelfHeight())
                  .justifyContent(FlexAlign.Center)
                  .onClick(() => {
                    // 只有"加载失败"值得重试；"本季没有分集"重试也不会有变化
                    if (this.episodesStatus === UiState.ERROR) {
                      this.retrySeasonEpisodes();
                    }
                  })
                  // 只有失败态可聚焦：电视上确定键才能重试
                  .focusable(this.episodesStatus === UiState.ERROR)
                  .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清）
      .border({
        width: this.focusKey === 'episodes-retry' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'episodes-retry'
          ? this.colors().brandPrimary
          : Color.Transparent,
        radius: 8
      })
      .onFocus(() => {
        this.focusKey = 'episodes-retry';
      })
      .onBlur(() => {
        if (this.focusKey === 'episodes-retry') {
          this.focusKey = '';
        }
      })
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleConfirmKey(event, () => {
                      if (this.episodesStatus === UiState.ERROR) {
                        this.retrySeasonEpisodes();
                      }
                    })) {
                      event.stopPropagation();
                    }
                  })
                } else {
                  List({ space: ThemeConstants.CARD_GAP }) {
                    ForEach(this.episodes, (ep: MediaItem) => {
                      ListItem() {
                        EpisodeCard({
                          item: ep,
                          cardWidth: episodeCardWidth(),
                          controlId: `episode-${ep.id}`,
                          onTap: (target: MediaItem) => {
                            this.playItem(target.id);
                          }
                        })
                      }
                    }, (ep: MediaItem) => `${ep.id}_${ep.isPlayed ? 1 : 0}`)
                  }
                  .listDirection(Axis.Horizontal)
                  .scrollBar(BarState.Off)
                  .height(episodeShelfHeight())
                  .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
                  .width('100%')
                }
              }
              .width('100%')
              .padding({ bottom: 8 })
            }

            // 相关推荐
            if ((this.item.type === 'Movie' || this.item.type === 'Series') && this.similar.length > 0) {
              HorizontalShelf({
                title: '\u76f8\u4f3c\u63a8\u8350',
                icon: '',
                items: this.similar,
                shelfHeight: 235,
                onItemTap: (it: MediaItem) => {
                  router.pushUrl({ url: 'pages/DetailPage', params: { itemId: it.id } });
                }
              })
            }
          }
          .width('100%')
          .padding({ bottom: 32 })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
      }

      // 所有弹层统一由根节点的 bindSheet + sheetKind 承载（见文件末尾），
      // 原来这里的 4 套「全屏遮罩 + 居中卡片 + 点遮罩关闭」已删除
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
    .bindSheet($$this.sheetShow, this.SheetContent(), {
      height: SheetSize.FIT_CONTENT,
      dragBar: false,
      /*
       * 关掉 bindSheet 自带的右上角关闭按钮（默认 `true`）。
       *
       * 本平台上这个按钮**图标不渲染、但节点是可聚焦的**：v1001086~1088 实测，
       * 从触发按钮按方向键进弹层时焦点先落到它身上 —— 屏幕上只出现一个孤零零的
       * 蓝色焦点环（右上角，约 40px 圆），下面没有任何内容、按确定键也没有反应，
       * 用户会判定"弹层卡死了"。每个弹层我们都有自己的「关闭」文字按钮，
       * 这个隐形热区没有任何存在价值。
       */
      showClose: false,
      /*
       * 弹层底色取「抬升面」而不是普通卡片色：`cardBackground`(#15181E) 与页面底
       * `pageBackground`(#0B0D11) 只差 10 个灰阶，电视面板上几乎看不出浮层边界
       * （v1001083 实测就是「弹层和背景糊成一片」）。`elevatedSurface`(#1B1F27)
       * 才是语义上的"压在卡片之上的第二层次"，配合下面的遮罩形成明确前后关系。
       */
      backgroundColor: this.colors().elevatedSurface,
      /*
       * **必须显式关闭子窗口**。
       *
       * ArkUI-X 的 Android 实现默认把 bindSheet 放进独立的 APPLICATION_PANEL 子窗口；
       * 电视上该子窗口以 `Requested w=0 h=1080` 建立（FIT_CONTENT 在 1280vp 宽的电视上
       * 量不出内容宽度），随后主窗口的渲染表面被整体右移 —— 详情页只画在屏幕右半边、
       * 左半边露出窗口纯白底，**返回上一页也不恢复**，只有杀进程重启才能复位
       * （v1001077 TCL 实测：详情页偏移 960px，返回后媒体库页偏移 360px）。
       */
      showInSubWindow: false,
      /*
       * 弹层遮罩。默认遮罩在本平台上几乎不可见（v1001083 实测：打开「媒体信息」后
       * 弹层卡片与背后的详情页**同色同亮度**，看不出哪里是浮层、哪里是背景），
       * 电视上又没有鼠标指针可作层次线索，只能靠遮罩压暗背景。
       * 取主题里的 `scrim`（53% 黑），与管理页各处弹窗保持一致。
       */
      maskColor: this.colors().scrim,
      onDisappear: () => {
        // 关闭后清空判别字段，下次打开时不会残留上次的内容
        this.sheetKind = '';
        // 焦点回到打开弹层的按钮：弹层节点的卸载会带走焦点，电视遥控器随之失效
        if (this.sheetFocusReturn.length > 0) {
          TvMode.requestFocus(this.getUIContext(), this.sheetFocusReturn);
        }
      }
    })
  }
}
