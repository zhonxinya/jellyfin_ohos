import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';
import {
  ItemImage,
  ItemMetadataEdits,
  ItemMetadataRefreshSignal,
  isMusicItemType,
  ITEM_IMAGE_TYPES,
  LockedFieldOption,
  lockedFieldOptions,
  MetadataDraft,
  MetadataOption,
  ProviderIdEntry,
  RefreshModeOption,
  REFRESH_MODE_OPTIONS,
  RemoteSearchCandidate
} from '../common/ItemMetadataModels';
import { PageHeader } from '../components/PageHeader';
import { SectionCard } from '../components/SectionCard';
import { SettingCell } from '../components/SettingCell';
import { SettingsToggleRow } from '../components/SettingsToggleRow';
import { ChipButton } from '../components/ChipButton';
import { PrimaryButton } from '../components/PrimaryButton';
import { TvMode } from '../common/TvMode';
import { SecondaryButton } from '../components/SecondaryButton';
import { TextButton } from '../components/TextButton';
import { LoadingState } from '../components/LoadingState';
import { EmptyState } from '../components/EmptyState';
import { JellyfinImage } from '../components/JellyfinImage';

/** 下拉里"不设置"那一项的文案（`Select` 必须至少有一个选项，所以用首项承载"清空"） */
const UNSET_LABEL: string = '不设置';

/**
 * 影视条目元数据管理页（电影 / 剧集 / 分集…）。
 *
 * 服务端三个控制器（`ItemUpdateController` / `ItemLookupController` / `ItemRefreshController`）
 * 都是 `RequiresElevation`，所以入口只在管理员可见（详情页门禁），本页再兜一道
 * `isAdmin` 检查；NAPI 侧还有 `RequireAdmin()`。
 *
 * **保存是"整体替换"**（`POST /Items/{itemId}`）：请求体必须以服务端条目原文为底，
 * 由 `MetadataDraft.buildBody` 把用户改动合并进去 —— 只提交被改的字段会让服务端
 * 把其它字段写空（`LockData` 缺失还会静默解锁）。请求形状与兜底都在 core，
 * 见 `native/core/api/item_metadata_api.*` 与 `docs/item-metadata-management.md`。
 */
@Entry
@Component
struct ItemMetadataPage {

  @State private focusKey: string = '';
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private actionMessage: string = '';
  @State private actionOk: boolean = false;

  @State private itemId: string = '';
  @State private itemType: string = '';
  /** 服务端条目**原文**（JSON 文本）：表单回填与整体回传的唯一依据 */
  @State private rawItem: string = '';
  /** 可用的 `RemoteSearch` 端点类型；空串 = 该类型不支持识别（10.8 没有 Episode） */
  @State private remoteSearchType: string = '';
  @State private editorError: string = '';
  @State private metadataTitle: string = '';

  // 编辑器下拉数据源（core `normalizeMetadataEditorInfo` 的形状）
  @State private parentalRatings: MetadataOption[] = [];
  @State private countries: MetadataOption[] = [];
  @State private cultures: MetadataOption[] = [];
  @State private contentTypeOptions: MetadataOption[] = [];
  @State private externalIdInfos: MetadataOption[] = [];
  @State private lockedFieldChoices: LockedFieldOption[] = [];

  // ── 表单字段 ──────────────────────────────────────────────────────────
  @State private name: string = '';
  @State private originalTitle: string = '';
  @State private forcedSortName: string = '';
  @State private overview: string = '';
  @State private productionYear: string = '';
  @State private premiereDate: string = '';
  @State private officialRating: string = '';
  @State private customRating: string = '';
  @State private communityRating: string = '';
  @State private criticRating: string = '';
  @State private preferredMetadataLanguage: string = '';
  @State private preferredMetadataCountryCode: string = '';
  @State private contentType: string = '';
  @State private lockData: boolean = false;
  @State private lockedFields: string[] = [];
  @State private genresText: string = '';
  @State private tagsText: string = '';
  @State private studiosText: string = '';
  @State private locationsText: string = '';
  @State private taglinesText: string = '';
  @State private providerEntries: ProviderIdEntry[] = [];

  // ── 音乐字段（仅音乐类型显示 / 提交，见 isMusicItemType）─────────────────
  @State private albumArtistsText: string = '';
  @State private artistsText: string = '';
  @State private album: string = '';
  @State private indexNumber: string = '';
  @State private parentIndexNumber: string = '';

  @State private saving: boolean = false;
  @State private refreshing: boolean = false;

  // ── 识别（远程搜索）────────────────────────────────────────────────────
  @State private searchTerm: string = '';
  @State private searchYear: string = '';
  /** 用条目当前的外部 ID 精确搜索（改错 ID 后纠正时用） */
  @State private searchByIdentifier: boolean = false;
  @State private searching: boolean = false;
  @State private candidates: RemoteSearchCandidate[] = [];
  @State private searched: boolean = false;
  @State private replaceImagesOnApply: boolean = false;

  // ── 刷新 ─────────────────────────────────────────────────────────────
  @State private refreshMode: string = 'ValidationOnly';
  @State private replaceAllMetadata: boolean = false;
  @State private replaceAllImages: boolean = false;

  // ── 封面 ─────────────────────────────────────────────────────────────
  @State private coverImages: ItemImage[] = [];
  @State private coverType: string = 'Primary';
  @State private coverUrl: string = '';
  @State private coverBusy: boolean = false;

  // ── 二次确认弹层 ──────────────────────────────────────────────────────
  @State private confirmKind: string = '';
  /** 打开确认框的控件 id：弹层卸载会带走焦点，关闭后要还给它 */
  @State private confirmReturnId: string = '';
  @State private pendingCandidate: RemoteSearchCandidate | null = null;
  @State private pendingDeleteType: string = '';
  @State private pendingDeleteIndex: number = 0;

  /** 本次进入页面是否真的改过数据（决定返回时要不要让详情页重载一次） */
  private mutated: boolean = false;
  /** 载入时的内容类型：内容类型走单独端点，只有用户改过才提交 */
  private loadedContentType: string = '';

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    const params: Record<string, Object> = router.getParams() as Record<string, Object>;
    if (params !== undefined && params !== null) {
      const idVal: Object | undefined = params['itemId'];
      if (typeof idVal === 'string') {
        this.itemId = idVal;
      }
      const typeVal: Object | undefined = params['itemType'];
      if (typeof typeVal === 'string') {
        this.itemType = typeVal;
      }
      const titleVal: Object | undefined = params['title'];
      if (typeof titleVal === 'string') {
        this.metadataTitle = titleVal;
      }
    }
    this.load();
  }

  private goBack(): void {
    if (this.mutated) {
      ItemMetadataRefreshSignal.markChanged(this.itemId);
    }
    router.back();
  }

  // ── 读取 ────────────────────────────────────────────────────────────────

  private async load(): Promise<void> {
    this.status = UiState.LOADING;
    this.errorMsg = '';
    const raw: string = await JellyfinNative.itemMetadata(this.itemId);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      this.failLoad(result.message.length > 0 ? result.message : '读取条目元数据失败');
      return;
    }
    const data: ESObject = result.data as ESObject;
    const item: ESObject | null = JsonUtil.getObject(data, 'item');
    if (item === null) {
      this.failLoad('服务端没有返回条目内容');
      return;
    }
    this.rawItem = JsonUtil.toPretty(item);
    this.remoteSearchType = JsonUtil.getString(data, 'remoteSearchType', '');
    this.editorError = JsonUtil.getString(data, 'editorError', '');
    const serverFields: string[] = [];
    const fieldValues: Object[] = JsonUtil.getArray(data, 'metadataFields');
    for (let i = 0; i < fieldValues.length; i++) {
      serverFields.push(`${fieldValues[i]}`);
    }
    this.lockedFieldChoices = lockedFieldOptions(serverFields);

    const editor: ESObject | null = JsonUtil.getObject(data, 'editor');
    this.parentalRatings = MetadataOption.fromArray(JsonUtil.getArray(editor, 'parentalRatings'));
    this.countries = MetadataOption.fromArray(JsonUtil.getArray(editor, 'countries'));
    this.cultures = MetadataOption.fromArray(JsonUtil.getArray(editor, 'cultures'));
    this.externalIdInfos = MetadataOption.fromArray(JsonUtil.getArray(editor, 'externalIdInfos'));
    this.contentTypeOptions = MetadataOption.fromArray(
      JsonUtil.getArray(editor, 'contentTypeOptions'));
    // 内容类型不在条目 DTO 上，只在编辑器信息里（`MetadataEditorInfo.ContentType`）
    this.contentType = JsonUtil.getString(editor, 'contentType', '');
    this.loadedContentType = this.contentType;

    this.applyItemToForm(item);
    this.status = UiState.SUCCESS;
    await this.loadCoverImages();
  }

  /**
   * 读取失败的统一出口。
   *
   * 单独一个方法是为了把 `this.status` 的赋值次数压到每函数 2 次以内 ——
   * codelinter 的 `hp-arkui-use-local-var-to-replace-state-var` 要求"函数内状态变量赋值
   * 不超过 2 次"（状态赋值会触发组件刷新）。`load()` 本来有 4 处，现在 2 处。
   */
  private failLoad(message: string): void {
    this.errorMsg = message;
    this.status = UiState.ERROR;
  }

  /** 把条目原文摊到表单字段上（没请求到的字段按"空"处理，与服务端行为一致） */
  private applyItemToForm(item: ESObject): void {
    if (this.metadataTitle.length === 0) {
      this.metadataTitle = JsonUtil.getString(item, 'Name', '');
    }
    if (this.itemType.length === 0) {
      this.itemType = JsonUtil.getString(item, 'Type', '');
    }
    this.name = JsonUtil.getString(item, 'Name', '');
    this.originalTitle = JsonUtil.getString(item, 'OriginalTitle', '');
    this.forcedSortName = JsonUtil.getString(item, 'ForcedSortName', '');
    this.overview = JsonUtil.getString(item, 'Overview', '');
    this.productionYear = this.numberText(item, 'ProductionYear');
    this.premiereDate = MetadataDraft.dateOnly(JsonUtil.getString(item, 'PremiereDate', ''));
    this.officialRating = JsonUtil.getString(item, 'OfficialRating', '');
    this.customRating = JsonUtil.getString(item, 'CustomRating', '');
    this.communityRating = this.numberText(item, 'CommunityRating');
    this.criticRating = this.numberText(item, 'CriticRating');
    this.preferredMetadataLanguage = JsonUtil.getString(item, 'PreferredMetadataLanguage', '');
    this.preferredMetadataCountryCode =
      JsonUtil.getString(item, 'PreferredMetadataCountryCode', '');
    this.lockData = JsonUtil.getBoolean(item, 'LockData', false);
    this.lockedFields = this.stringList(item, 'LockedFields');
    this.genresText = MetadataDraft.toLines(this.stringList(item, 'Genres'));
    this.tagsText = MetadataDraft.toLines(this.stringList(item, 'Tags'));
    this.studiosText = MetadataDraft.toLines(this.studioNames(item));
    this.locationsText = MetadataDraft.toLines(this.stringList(item, 'ProductionLocations'));
    this.taglinesText = MetadataDraft.toLines(this.stringList(item, 'Taglines'));
    this.providerEntries = ProviderIdEntry.build(this.externalIdOptions(),
      JsonUtil.getObject(item, 'ProviderIds'));
    // 音乐字段总是从原文读出来（即使当前类型不显示），这样"不显示"就等于"不改"
    this.albumArtistsText = MetadataDraft.toLines(MetadataDraft.nameList(item, 'AlbumArtists'));
    this.artistsText = MetadataDraft.toLines(MetadataDraft.nameList(item, 'ArtistItems'));
    this.album = JsonUtil.getString(item, 'Album', '');
    this.indexNumber = this.numberText(item, 'IndexNumber');
    this.parentIndexNumber = this.numberText(item, 'ParentIndexNumber');
    // 识别默认值：搜索词 = 条目名，年份 = 条目年份（Jellyfin 各客户端的惯例）
    this.searchTerm = this.name;
    this.searchYear = this.productionYear;
    this.candidates = [];
    this.searched = false;
  }

  /** 当前条目是否属于音乐（决定是否显示 / 提交音乐字段） */
  private isMusic(): boolean {
    return isMusicItemType(this.itemType);
  }

  /**
   * 是否显示「音乐」分区。
   *
   * 比 `isMusic()` 窄一档：`MusicArtist` 是 `IItemByName`，服务端对它一个音乐字段都不赋值
   * （`AlbumArtists`/`ArtistItems` 有 `item is IHasAlbumArtist` / `IHasArtist` 守卫，
   * `Album` 只认 Audio/MusicVideo），所以它只显示分区标题会得到一张空卡片。
   *
   * 注意：**提交**仍按 `isMusic()` 走 —— `IndexNumber` / `ParentIndexNumber` 是无条件赋值，
   * 不把原文读到的值带回去就等于把它们清成 null。
   */
  private showsMusicRows(): boolean {
    return this.itemType === 'MusicAlbum' || this.itemType === 'Audio'
      || this.itemType === 'MusicVideo';
  }

  /** 「搜索名称」那一行的说明：提供方随类型不同（影视 TMDb/TVDB，音乐 MusicBrainz） */
  private searchHint(): string {
    if (this.isMusic()) {
      return '去服务端内置的 MusicBrainz 搜候选条目（音乐类型没有 TMDb/TVDB 提供方）';
    }
    return '去外部提供方（TMDb / TVDB…）搜候选条目';
  }

  /**
   * 「同时替换图片」的说明。
   *
   * 音乐必须区别对待：`replaceAllImages` 会先删掉条目的图片再抓取候选的图，
   * 而音乐候选（MusicBrainz）**没有图** —— 打开它等于纯删除，封面会丢。
   */
  private replaceImagesHint(): string {
    if (this.isMusic()) {
      return '音乐候选没有图片（MusicBrainz 不返回封面）：开启后会删除现有封面且抓不回新的，'
        + '请保持关闭';
    }
    return '把候选条目的图片一并抓取覆盖（`replaceAllImages`）';
  }

  /**
   * 候选封面高度：专辑是方图（1:1），其余按海报比例。
   *
   * 实际多数音乐候选没有图（MusicBrainz 不返回 `ImageUrl`），`CandidateRow` 会整块不画 —— 
   * 这里只是"万一有图"时的比例。
   */
  private candidateImageHeight(): number {
    return this.remoteSearchType === 'MusicAlbum' ? 60 : 90;
  }

  /**
   * 该类型没有「识别」端点时的说明。
   *
   * 分集与单曲的原因不一样，不能共用一句话：分集是"跟着剧走"，单曲是"跟着专辑走"，
   * 而 `Audio` 恰恰是音乐类型里唯一**没有**端点的一个（`ItemLookupController` 只到
   * MusicAlbum/MusicArtist/MusicVideo）。
   */
  private noRemoteSearchReason(): string {
    const label: string = this.itemType.length > 0 ? this.itemType : '该类型';
    if (this.itemType === 'Audio') {
      return `服务端没有为「${label}」（单曲）提供远程搜索端点 —— 10.8 的 ItemLookupController`
        + ' 只到 MusicAlbum / MusicArtist / MusicVideo。曲目的元数据跟着专辑走，'
        + '可在专辑详情页对专辑做「识别」；本页仍可直接编辑字段。';
    }
    if (this.itemType === 'Episode' || this.itemType === 'Season') {
      return `服务端没有为「${label}」提供远程搜索端点（10.8 的 ItemLookupController 不含`
        + ' Episode/Season），因此本页不提供识别。分集的元数据跟着剧走，可在剧集详情页操作。';
    }
    return `服务端没有为「${label}」提供远程搜索端点，因此本页不提供识别。`;
  }

  /**
   * 专辑艺术家（`AlbumArtists`）为空时退回曲目艺术家（`ArtistItems`）。
   *
   * 为什么需要：`AlbumInfo.GetAlbumArtist()` 会先在 `AlbumArtists` 里找，找不到就返回 null；
   * 而部分专辑的 `AlbumArtists` 是空的（元数据不完整）。用 `ArtistItems` 兜底比让搜索
   * 退化成 `artist:""` 好。
   */
  private searchAlbumArtists(): string[] {
    const albumArtists: string[] = MetadataDraft.fromLines(this.albumArtistsText);
    if (albumArtists.length > 0) {
      return albumArtists;
    }
    return MetadataDraft.fromLines(this.artistsText);
  }

  /**
   * 外部 ID 的提供方定义。
   *
   * 编辑器信息读不到时退化成"只用条目已有的外部 ID"（`ProviderIdEntry.build` 会补上定义外的键），
   * 这样至少不会因为一个下拉数据源失败就让外部 ID 没法看、没法改。
   */
  private externalIdOptions(): MetadataOption[] {
    return this.externalIdInfos;
  }

  private stringList(item: ESObject, key: string): string[] {
    const out: string[] = [];
    const values: Object[] = JsonUtil.getArray(item, key);
    for (let i = 0; i < values.length; i++) {
      const value: string = `${values[i]}`;
      if (value.length > 0) {
        out.push(value);
      }
    }
    return out;
  }

  /** `Studios` 在条目里是 `[{ Name }]`，表单按字符串列表编辑 */
  private studioNames(item: ESObject): string[] {
    const out: string[] = [];
    const studios: Object[] = JsonUtil.getArray(item, 'Studios');
    for (let i = 0; i < studios.length; i++) {
      const src: ESObject = studios[i] as ESObject;
      const name: string = JsonUtil.getString(src, 'Name', '');
      if (name.length > 0) {
        out.push(name);
      }
    }
    return out;
  }

  private numberText(item: ESObject, key: string): string {
    const text: string = JsonUtil.valueText(item, key);
    return text;
  }

  // ── 保存 ────────────────────────────────────────────────────────────────

  private currentEdits(): ItemMetadataEdits {
    return {
      name: this.name,
      originalTitle: this.originalTitle,
      forcedSortName: this.forcedSortName,
      overview: this.overview,
      productionYear: this.productionYear,
      premiereDate: this.premiereDate,
      officialRating: this.officialRating,
      customRating: this.customRating,
      communityRating: this.communityRating,
      criticRating: this.criticRating,
      preferredMetadataLanguage: this.preferredMetadataLanguage,
      preferredMetadataCountryCode: this.preferredMetadataCountryCode,
      lockData: this.lockData,
      lockedFields: this.lockedFields,
      genres: MetadataDraft.fromLines(this.genresText),
      tags: MetadataDraft.fromLines(this.tagsText),
      studios: MetadataDraft.fromLines(this.studiosText),
      productionLocations: MetadataDraft.fromLines(this.locationsText),
      taglines: MetadataDraft.fromLines(this.taglinesText),
      providerIds: this.providerEntries,
      albumArtists: MetadataDraft.fromLines(this.albumArtistsText),
      artists: MetadataDraft.fromLines(this.artistsText),
      album: this.album,
      indexNumber: this.indexNumber,
      parentIndexNumber: this.parentIndexNumber
    } as ItemMetadataEdits;
  }

  private async save(): Promise<void> {
    if (this.saving) {
      return;
    }
    if (this.name.trim().length === 0) {
      this.notice('名称不能为空（服务端会把它写成 null）', false);
      return;
    }
    const body: string = MetadataDraft.buildBody(this.rawItem, this.currentEdits(), this.isMusic());
    if (body.length === 0) {
      this.notice('条目原文不可解析，已中止保存（避免发一个空请求体把条目清空）', false);
      return;
    }
    this.saving = true;
    this.notice('', true);
    const failure: string = await this.pushEdits(body);
    this.saving = false;
    if (failure.length > 0) {
      this.notice(failure, false);
      return;
    }
    this.mutated = true;
    this.notice('元数据已保存（服务端为整体替换，本次提交了完整条目）', true);
    await this.load();
  }

  /**
   * 把改动提交给服务端：先整体替换条目，再单独提交内容类型（它不在整体替换里）。
   *
   * 返回空串 = 全部成功；否则是给用户看的失败说明。把这一段单独拆出来是为了让
   * `save()` 里 `this.saving` 的赋值只有 2 次（见 `failLoad` 的说明）。
   */
  private async pushEdits(body: string): Promise<string> {
    const raw: string = await JellyfinNative.itemUpdateMetadata(this.itemId, body);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      return result.message.length > 0 ? `保存失败：${result.message}` : '保存失败';
    }
    // 内容类型走单独端点（不在整体替换里）：字段保存成功后再提交
    if (this.loadedContentType !== this.contentType) {
      const typeRaw: string =
        await JellyfinNative.itemUpdateContentType(this.itemId, this.contentType);
      const typeResult: NativeResult = JellyfinNative.parseResult(typeRaw);
      if (!typeResult.ok) {
        this.mutated = true;
        return '字段已保存，但内容类型设置失败（服务端按路径写入，需管理员权限）';
      }
    }
    return '';
  }

  // ── 刷新元数据 ──────────────────────────────────────────────────────────

  private async refresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    this.notice('', true);
    const raw: string = await JellyfinNative.itemRefreshMetadata(this.itemId, this.refreshMode,
      this.refreshMode, this.replaceAllMetadata, this.replaceAllImages);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.refreshing = false;
    if (!result.ok) {
      this.notice(result.message.length > 0 ? `刷新失败：${result.message}` : '刷新失败', false);
      return;
    }
    this.mutated = true;
    this.notice('已请求服务端刷新（异步执行，稍后重新进入本页可看到结果）', true);
    await this.load();
  }

  // ── 识别（远程搜索）────────────────────────────────────────────────────

  private async search(): Promise<void> {
    if (this.searching || this.remoteSearchType.length === 0) {
      return;
    }
    this.searching = true;
    this.searched = false;
    this.notice('', true);
    const providerIds: string = this.searchByIdentifier
      ? JsonUtil.toPretty(JsonUtil.getObject(JsonUtil.parseObject(this.rawItem), 'ProviderIds'))
      : '';
    const year: number | null = MetadataDraft.nullableNumber(this.searchYear);
    // 专辑搜索必须带专辑艺术家：服务端 `MusicBrainzAlbumProvider` 的查询是
    // 「名称 AND 专辑艺术家」，而专辑艺术家只从 `AlbumInfo.AlbumArtists` 取
    // （见 `AlbumInfoExtensions.GetAlbumArtist()`）—— 不带它查询退化成 `artist:""`。
    const isAlbumSearch: boolean = this.remoteSearchType === 'MusicAlbum';
    const albumArtistsJson: string =
      isAlbumSearch ? JSON.stringify(this.searchAlbumArtists()) : '';
    const artistProviderIdsJson: string = isAlbumSearch
      ? MetadataDraft.albumArtistProviderIds(
        JsonUtil.getObject(JsonUtil.parseObject(this.rawItem), 'ProviderIds'))
      : '';
    const raw: string = await JellyfinNative.itemRemoteSearch(this.remoteSearchType,
      this.searchTerm, providerIds, year === null ? 0 : year,
      this.preferredMetadataLanguage, this.preferredMetadataCountryCode, this.itemId,
      albumArtistsJson, artistProviderIdsJson);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.searching = false;
    this.searched = true;
    if (!result.ok || result.data === null) {
      this.notice(result.message.length > 0 ? `搜索失败：${result.message}` : '搜索失败', false);
      return;
    }
    this.candidates = RemoteSearchCandidate.fromArray(JsonUtil.extractItems(result.data));
    if (this.candidates.length === 0) {
      this.notice('没有找到候选条目：可以换个名字或填上发行年再试', false);
    }
  }

  private askApply(candidate: RemoteSearchCandidate): void {
    this.pendingCandidate = candidate;
    this.confirmReturnId = `meta-apply-${candidate.name}`;
    this.confirmKind = 'apply';
  }

  /**
   * 关闭确认框并把焦点还给打开它的控件。
   *
   * 确认框由 `if` 渲染，关闭时焦点所在的按钮直接卸载 —— 不补一次申请，
   * 遥控器就停在"没有焦点的页面"上（方向键与确定键全无响应）。
   */
  private closeConfirm(): void {
    this.confirmKind = '';
    this.pendingCandidate = null;
    TvMode.requestFocusActivateRetry(this.getUIContext(), this.confirmReturnId);
  }

  /** 「应用识别结果」确认文案（`@Builder` 里不好做可空收窄，文案在这里拼好） */
  private applyConfirmBody(): string {
    const candidate: RemoteSearchCandidate | null = this.pendingCandidate;
    if (candidate === null) {
      return '';
    }
    let body: string = `将用「${candidate.name}」的元数据覆盖当前条目`
      + (this.replaceImagesOnApply ? '，并替换图片' : '')
      + '。服务端会执行完整刷新（FullRefresh + ReplaceAllMetadata），你手改过的字段会被覆盖。';
    if (this.remoteSearchType === 'MusicAlbum') {
      // 服务端 `AlbumMetadataService.UpdateMetadataFromChildren`：完整刷新时专辑的名称/
      // 专辑艺术家/艺术家会被内部曲目的值重算，所以"应用"的结果不一定会留下来
      body += '专辑还会用内部曲目的值重算名称 / 专辑艺术家 / 艺术家，结果可能与候选不一致。';
    }
    return body;
  }

  private async applyCandidate(): Promise<void> {
    const candidate: RemoteSearchCandidate | null = this.pendingCandidate;
    this.closeConfirm();
    if (candidate === null) {
      return;
    }
    this.notice('', true);
    const raw: string = await JellyfinNative.itemApplyRemoteSearch(this.itemId, candidate.raw,
      this.replaceImagesOnApply);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      this.notice(result.message.length > 0 ? `应用失败：${result.message}` : '应用失败', false);
      return;
    }
    this.mutated = true;
    this.candidates = [];
    this.searched = false;
    this.notice(`已应用「${candidate.name}」的元数据（原有字段已被覆盖）`, true);
    await this.load();
  }

  // ── 封面 ────────────────────────────────────────────────────────────────

  private async loadCoverImages(): Promise<void> {
    const raw: string = await JellyfinNative.libraryCoverInfo(this.itemId);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      this.coverImages = [];
      return;
    }
    this.coverImages = ItemImage.fromArray(JsonUtil.extractItems(result.data),
      (type: string, tag: string) => this.imageUrlOf(type, tag));
  }

  private imageUrlOf(type: string, tag: string): string {
    const raw: string = JellyfinNative.getImageUrl(this.itemId, type, 320, tag);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      return '';
    }
    return JsonUtil.getString(result.data as ESObject, 'url', '');
  }

  private async setCoverFromUrl(): Promise<void> {
    if (this.coverBusy) {
      return;
    }
    const url: string = this.coverUrl.trim();
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      this.notice('图片地址必须以 http:// 或 https:// 开头', false);
      return;
    }
    this.coverBusy = true;
    this.notice('', true);
    const raw: string =
      await JellyfinNative.librarySetCoverFromUrl(this.itemId, this.coverType, url);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.coverBusy = false;
    if (!result.ok) {
      this.notice(result.message.length > 0
        ? `设置封面失败（服务器可能抓不到这个地址）：${result.message}` : '设置封面失败', false);
      return;
    }
    this.coverUrl = '';
    this.mutated = true;
    this.notice('封面已更新（由服务器抓取该地址）', true);
    await this.loadCoverImages();
  }

  private askDeleteImage(image: ItemImage): void {
    this.pendingDeleteType = image.type;
    this.pendingDeleteIndex = image.index;
    this.confirmReturnId = `meta-delete-${image.type}-${image.index}`;
    this.confirmKind = 'deleteImage';
  }

  private async deleteImage(): Promise<void> {
    const type: string = this.pendingDeleteType;
    const index: number = this.pendingDeleteIndex;
    this.closeConfirm();
    if (type.length === 0) {
      return;
    }
    this.coverBusy = true;
    this.notice('', true);
    const raw: string = await JellyfinNative.libraryDeleteCover(this.itemId, type, index);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.coverBusy = false;
    if (!result.ok) {
      this.notice(result.message.length > 0 ? `删除失败：${result.message}` : '删除失败', false);
      return;
    }
    this.mutated = true;
    this.notice('图片已删除', true);
    await this.loadCoverImages();
  }

  // ── 小工具 ──────────────────────────────────────────────────────────────

  private notice(message: string, ok: boolean): void {
    this.actionMessage = message;
    this.actionOk = ok;
  }

  private toggleLockedField(value: string): void {
    const next: string[] = [];
    let removed: boolean = false;
    for (let i = 0; i < this.lockedFields.length; i++) {
      if (this.lockedFields[i] === value) {
        removed = true;
      } else {
        next.push(this.lockedFields[i]);
      }
    }
    if (!removed) {
      next.push(value);
    }
    this.lockedFields = next;
    this.notice('', true);
  }

  private imageTypeOptions(): MetadataOption[] {
    const out: MetadataOption[] = [];
    for (let i = 0; i < ITEM_IMAGE_TYPES.length; i++) {
      const option: MetadataOption = new MetadataOption();
      option.name = ITEM_IMAGE_TYPES[i];
      option.displayName = ITEM_IMAGE_TYPES[i];
      option.value = ITEM_IMAGE_TYPES[i];
      out.push(option);
    }
    return out;
  }

  private selectOptions(options: MetadataOption[], unsetLabel: string): SelectOption[] {
    const out: SelectOption[] = [];
    out.push({ value: unsetLabel });
    for (let i = 0; i < options.length; i++) {
      out.push({ value: options[i].displayName });
    }
    return out;
  }

  /** 当前值在 `Select` 选项里的下标（0 = "不设置"；-1 表示值不在选项里） */
  private selectIndex(options: MetadataOption[], current: string): number {
    for (let i = 0; i < options.length; i++) {
      if (options[i].value === current) {
        return i + 1;
      }
    }
    return 0;
  }

  private selectLabel(options: MetadataOption[], current: string, unsetLabel: string): string {
    const index: number = this.selectIndex(options, current);
    return index === 0 ? unsetLabel : options[index - 1].displayName;
  }

  // ── 视图 ────────────────────────────────────────────────────────────────

  /**
   * 表单的电视上下键链（见 `inputPrev` / `inputNext`）。
   *
   * 只有 `TextInput` / `TextArea` 会把上下键吃成光标移动，所以只需要给输入框接线；
   * 但"上一个/下一个落点"必须是**输入框上下紧邻**的控件（含 Select 行、开关行、按钮），
   * 否则光标从输入框出来会跳过中间控件。这里按页面**真实的渲染顺序**列出全部落点，
   * 条件必须与各 Section 构造器里的 `if` 保持同步（`contentTypeOptions`、
   * `showsMusicRows`/`itemType`、`providerEntries`、`remoteSearchType`）。
   * 锁字段/刷新模式的 chip 排不列入链：它们与输入框之间隔着整块面板，
   * 焦点一旦落到 chip 上，几何导航（不经过输入框）就能继续走。
   */
  private inputChain(): string[] {
    const ids: string[] = [
      'meta-in-name', 'meta-in-original-title', 'meta-in-sort-title',
      'meta-ta-overview', 'meta-in-production-year', 'meta-in-premiere-date'
    ];
    if (this.contentTypeOptions.length > 0) {
      ids.push('meta-sel-content-type');
    }
    ids.push('meta-ta-genres', 'meta-ta-tags', 'meta-ta-studios', 'meta-ta-locations',
      'meta-ta-taglines');
    if (this.showsMusicRows()) {
      if (this.itemType === 'MusicAlbum' || this.itemType === 'Audio') {
        ids.push('meta-ta-album-artists');
      }
      ids.push('meta-ta-artists');
      if (this.itemType === 'Audio' || this.itemType === 'MusicVideo') {
        ids.push('meta-in-album');
      }
      if (this.itemType === 'Audio') {
        ids.push('meta-in-index-number', 'meta-in-parent-index-number');
      }
    }
    ids.push('meta-sel-official-rating', 'meta-in-custom-rating', 'meta-in-community-rating',
      'meta-in-critic-rating');
    for (let i = 0; i < this.providerEntries.length; i++) {
      ids.push(`meta-extid-${this.providerEntries[i].key}`);
    }
    ids.push('meta-sel-metadata-language', 'meta-sel-metadata-country', 'meta-toggle-lock');
    if (this.remoteSearchType.length > 0) {
      ids.push('meta-in-search-term', 'meta-in-search-year', 'meta-toggle-search-id',
        'meta-search-go');
    }
    ids.push('meta-sel-cover-type', 'meta-in-cover-url', 'meta-cover-fetch', 'meta-save');
    return ids;
  }

  /** 输入框 UP 的落点（链首返回空串 = 交给默认行为） */
  private inputPrev(inputId: string): string {
    const chain: string[] = this.inputChain();
    const index: number = chain.indexOf(inputId);
    return index > 0 ? chain[index - 1] : '';
  }

  /** 输入框 DOWN 的落点（链尾返回空串） */
  private inputNext(inputId: string): string {
    const chain: string[] = this.inputChain();
    const index: number = chain.indexOf(inputId);
    return index >= 0 && index < chain.length - 1 ? chain[index + 1] : '';
  }

  /**
   * 文本输入行。
   *
   * `inputKind` 决定键盘类型：`text` / `number`（整数）/ `decimal`（带小数点）。
   * 社区评分是小数，用 `number` 会把 `6.2` 过滤成 `62`（设备实测），所以必须区分。
   *
   * `inputId` 是电视上下键链的锚点（见 `inputChain`）：TextInput 会把方向键吃成
   * 光标移动，遥控器进了输入框就出不来，必须由输入框自己把 UP/DOWN 改写为
   * "聚焦相邻控件"（`TvMode.handleInputVerticalNav`）。
   */
  @Builder
  TextRow(inputId: string, title: string, hint: string, value: string, placeholder: string,
          inputKind: string, onChange: (value: string) => void) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      if (hint.length > 0) {
        Text(hint)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      }
      TextInput({ text: value, placeholder: placeholder })
        .id(inputId)
        .width('100%')
        .height(ThemeConstants.INPUT_HEIGHT)
        .type(inputKind === 'number'
          ? InputType.Number
          : (inputKind === 'decimal' ? InputType.NUMBER_DECIMAL : InputType.Normal))
        .backgroundColor(this.colors().surfacePressed)
        .fontColor(this.colors().textPrimary)
        .borderRadius(8)
        .onChange((text: string) => {
          onChange(text);
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            this.inputPrev(inputId), this.inputNext(inputId))) {
            event.stopPropagation();
          }
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 8,
      bottom: 8 })
  }

  /** 多行文本输入行 —— `inputId` 同 `TextRow`。 */
  @Builder
  TextAreaRow(inputId: string, title: string, hint: string, value: string, placeholder: string,
              onChange: (value: string) => void) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      if (hint.length > 0) {
        Text(hint)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      }
      TextArea({ text: value, placeholder: placeholder })
        .id(inputId)
        .width('100%')
        .height(ThemeConstants.TEXTAREA_HEIGHT)
        .backgroundColor(this.colors().surfacePressed)
        .fontColor(this.colors().textPrimary)
        .borderRadius(8)
        .onChange((text: string) => {
          onChange(text);
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            this.inputPrev(inputId), this.inputNext(inputId))) {
            event.stopPropagation();
          }
        })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 8,
      bottom: 8 })
  }

  /**
   * 下拉选择行 —— `controlId` 供上下键链作为落点（见 `inputChain`）。
   *
   * 外层 Button 的登记问题：本页主体内容不是弹层/条件覆盖层，
   * `Button({type}) { 子节点 }` 与 `MediaCard` 同形态（真机已验证可聚焦）；
   * 若上机发现落点失效，按 SettingCell 换「视觉层 + 透明标签按钮」叠层。
   */
  @Builder
  SelectRow(controlId: string, title: string, hint: string, options: MetadataOption[],
            current: string, onPick: (value: string) => void) {
    Column({ space: 6 }) {
      Text(title)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      if (hint.length > 0) {
        Text(hint)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      }
      // 行容器登记不进焦点树 → 外裹 Button 承接焦点（同 SettingCell）
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Row() {
          Select(this.selectOptions(options, UNSET_LABEL))
            .value(this.selectLabel(options, current, UNSET_LABEL))
            .selected(this.selectIndex(options, current))
            .width('100%')
            .height(ThemeConstants.INPUT_HEIGHT)
            .backgroundColor(this.colors().surfacePressed)
            .fontColor(this.colors().textPrimary)
            .border({ width: 1, color: this.colors().divider, radius: 8 })
            // 遥控器确定键打不开 Select 的弹层（DPAD_CENTER 不转点击），焦点交给外层行，
            // 电视上确定键循环切换选项（首项「不设置」也参与循环）
            .focusable(false)
            .onSelect((index: number, _value: string) => {
              onPick(index === 0 ? '' : options[index - 1].value);
            })
        }
        .width('100%')
      }
      .id(controlId)
      .width('100%')
      .padding(0)
      .backgroundColor(Color.Transparent)
      .focusable(true)
      .border({
        width: this.focusKey === controlId ? TvMode.focusRingWidth() : 0,
        color: this.colors().brandPrimary,
        radius: 8
      })
      .onFocus(() => {
        this.focusKey = controlId;
      })
      .onBlur(() => {
        if (this.focusKey === controlId) {
          this.focusKey = '';
        }
      })
      .onKeyEvent((event: KeyEvent) => {
        if (TvMode.handleConfirmKey(event, () => {
          if (options.length > 0) {
            const currentIndex: number = this.selectIndex(options, current);
            const nextIndex: number = currentIndex >= options.length ? 0 : currentIndex + 1;
            onPick(nextIndex === 0 ? '' : options[nextIndex - 1].value);
          }
        })) {
          event.stopPropagation();
        }
      })
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, top: 8,
      bottom: 8 })
  }

  /**
   * 开关行统一走 `SettingCell`。
   *
   * 原来这里是 `Row().focusable(true)` —— 本平台不把容器登记为焦点目标，遥控器根本进不来
   * （`Button({type}) { 自定义子节点 }` 同样拿不到焦点）。`SettingCell` 用「内容层 + 透明
   * 标签按钮焦点层」的叠层实现，是设置类页面的既有解法。
   */
  // 开关行直接实例化 SettingsToggleRow（@Component + @Prop）：
  // 页面内 @Builder 按值收状态，父级重渲染不会刷新开关图形。



  @Builder
  BasicSection() {
    SectionCard({ title: '基本信息', icon: $r('sys.symbol.info_circle'), showHeaderIcon: true }) {
      Column() {
        this.TextRow('meta-in-name', '名称', '条目显示名；不能为空', this.name, '影片名', 'text',
          (value: string) => {
            this.name = value;
          })
        this.TextRow('meta-in-original-title', '原始标题', '外文原名（`OriginalTitle`）',
          this.originalTitle, '可选', 'text',
          (value: string) => {
            this.originalTitle = value;
          })
        this.TextRow('meta-in-sort-title', '排序标题', '强制用于排序的标题（`ForcedSortName`）',
          this.forcedSortName,
          '留空 = 按名称排序', 'text', (value: string) => {
            this.forcedSortName = value;
          })
        this.TextAreaRow('meta-ta-overview', '简介', '展示在详情页的剧情简介', this.overview,
          '可选',
          (value: string) => {
            this.overview = value;
          })
        this.TextRow('meta-in-production-year', '发行年', '清空 = 从条目上移除年份',
          this.productionYear, '例如 2017', 'number',
          (value: string) => {
            this.productionYear = value;
          })
        this.TextRow('meta-in-premiere-date', '首播日期', 'ISO 日期，例如 2017-11-10；清空 = 移除',
          this.premiereDate, 'YYYY-MM-DD', 'text', (value: string) => {
            this.premiereDate = value;
          })
        if (this.contentTypeOptions.length > 0) {
          this.SelectRow('meta-sel-content-type', '内容类型',
            '覆盖从媒体库继承的类型（服务端单独一个端点保存）',
            this.contentTypeOptions, this.contentType, (value: string) => {
              this.contentType = value;
            })
        }
      }
      .width('100%')
    }
  }

  @Builder
  CategorySection() {
    SectionCard({ title: '分类', icon: $r('sys.symbol.list_bullet'), showHeaderIcon: true }) {
      Column() {
        this.TextAreaRow('meta-ta-genres', '类型', '每行一项，例如：悬疑 / 犯罪', this.genresText,
          '每行一项',
          (value: string) => {
            this.genresText = value;
          })
        this.TextAreaRow('meta-ta-tags', '标签', '每行一项，用于筛选与分类', this.tagsText,
          '每行一项',
          (value: string) => {
            this.tagsText = value;
          })
        this.TextAreaRow('meta-ta-studios', '制片公司', '每行一家（服务端存为名称）',
          this.studiosText, '每行一家',
          (value: string) => {
            this.studiosText = value;
          })
        this.TextAreaRow('meta-ta-locations', '拍摄地点', '每行一个', this.locationsText,
          '每行一个',
          (value: string) => {
            this.locationsText = value;
          })
        this.TextAreaRow('meta-ta-taglines', '宣传语',
          '服务端只保留第一行（`Taglines.FirstOrDefault()`）',
          this.taglinesText, '每行一句', (value: string) => {
            this.taglinesText = value;
          })
      }
      .width('100%')
    }
  }

  /**
   * 音乐专属字段。
   *
   * 每一行都按**服务端实际会赋值的类型**显示（`ItemUpdateController.UpdateItem`）：
   * - `AlbumArtists` → `item is IHasAlbumArtist`：MusicAlbum / Audio；
   * - `ArtistItems` → `item is IHasArtist`：MusicAlbum / Audio / MusicVideo；
   * - `Album` → `switch (item)` 里只有 `Audio` / `MusicVideo`；
   * - `IndexNumber` / `ParentIndexNumber` → 所有条目无条件赋值，但只有曲目上语义明确。
   *
   * MusicArtist 一个都不适用（它是 `IItemByName`，只有名称/简介/类型/标签/封面），
   * 所以整个分区对它不渲染（见 `showsMusicRows`）。
   */
  @Builder
  MusicSection() {
    SectionCard({ title: '音乐', icon: $r('sys.symbol.music'), showHeaderIcon: true }) {
      Column() {
        if (this.itemType === 'MusicAlbum' || this.itemType === 'Audio') {
          this.TextAreaRow('meta-ta-album-artists', '专辑艺术家',
            '每行一位（`AlbumArtists`）；专辑「识别」按它精确匹配',
            this.albumArtistsText, '每行一位', (value: string) => {
              this.albumArtistsText = value;
            })
        }
        if (this.itemType !== 'MusicArtist') {
          this.TextAreaRow('meta-ta-artists', '艺术家',
            '每行一位（`ArtistItems`）；参与演唱/演奏的艺术家',
            this.artistsText, '每行一位', (value: string) => {
              this.artistsText = value;
            })
        }
        if (this.itemType === 'Audio' || this.itemType === 'MusicVideo') {
          this.TextRow('meta-in-album', '所属专辑',
            '这一首/这支 MV 归属的专辑（`Album`）；专辑条目请改「名称」',
            this.album, '可选', 'text', (value: string) => {
              this.album = value;
            })
        }
        if (this.itemType === 'Audio') {
          this.TextRow('meta-in-index-number', '音轨号', '专辑内序号（`IndexNumber`）；清空 = 移除',
            this.indexNumber, '例如 3', 'number', (value: string) => {
              this.indexNumber = value;
            })
          this.TextRow('meta-in-parent-index-number', '碟号',
            '多碟专辑的碟序号（`ParentIndexNumber`）；清空 = 移除',
            this.parentIndexNumber, '例如 1', 'number', (value: string) => {
              this.parentIndexNumber = value;
            })
        }
      }
      .width('100%')
    }
  }

  @Builder
  RatingSection() {
    SectionCard({ title: '分级与评分', icon: $r('sys.symbol.star'), showHeaderIcon: true }) {
      Column() {
        this.SelectRow('meta-sel-official-rating', '官方分级', this.parentalRatings.length > 0
          ? '来自服务端的家长分级表' : '服务端没有下发分级表，可改用下面的自定义分级',
          this.parentalRatings, this.officialRating, (value: string) => {
            this.officialRating = value;
          })
        this.TextRow('meta-in-custom-rating', '自定义分级', '服务端按字符串存（`CustomRating`）',
          this.customRating, '可选',
          'text', (value: string) => {
            this.customRating = value;
          })
        this.TextRow('meta-in-community-rating', '社区评分', '0~10 的分数；清空 = 移除',
          this.communityRating, '例如 7.8',
          'decimal', (value: string) => {
            this.communityRating = value;
          })
        this.TextRow('meta-in-critic-rating', '影评人评分', '0~100 的分数；清空 = 移除',
          this.criticRating, '例如 60',
          'number', (value: string) => {
            this.criticRating = value;
          })
      }
      .width('100%')
    }
  }

  @Builder
  ExternalIdSection() {
    SectionCard({ title: '外部 ID', icon: $r('sys.symbol.key'), showHeaderIcon: true }) {
      Column() {
        if (this.providerEntries.length === 0) {
          Text('服务端没有为这个条目提供任何外部 ID 定义。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
            .padding(ThemeConstants.PAGE_PADDING)
        }
        ForEach(this.providerEntries, (entry: ProviderIdEntry, index: number) => {
          Column({ space: 6 }) {
            Text(entry.label)
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
              .width('100%')
            TextInput({ text: entry.value, placeholder: `例如 ${entry.key} 的 ID` })
              .id(`meta-extid-${entry.key}`)
              .width('100%')
              .height(ThemeConstants.INPUT_HEIGHT)
              .backgroundColor(this.colors().surfacePressed)
              .fontColor(this.colors().textPrimary)
              .borderRadius(8)
              .onChange((text: string) => {
                // 直接改实例字段：`providerEntries` 本身不参与渲染，保存时读的是同一批对象
                entry.value = text;
              })
              .onKeyEvent((event: KeyEvent) => {
                // 电视上下键链（见 inputChain）：key 为 ASCII 提供方名，可直接作焦点 id
                const extId: string = `meta-extid-${entry.key}`;
                if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                  this.inputPrev(extId), this.inputNext(extId))) {
                  event.stopPropagation();
                }
              })
            if (index < this.providerEntries.length - 1) {
              Divider().color(this.colors().divider).strokeWidth(0.5)
            }
          }
          .width('100%')
          .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
            top: 8, bottom: 8 })
        }, (entry: ProviderIdEntry) => entry.key)
        Text('外部 ID 是「识别」按 ID 精确匹配的依据；清空某一项 = 从条目上移除它。')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textTertiary)
          .width('100%')
          .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
            bottom: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  LanguageSection() {
    SectionCard({ title: '语言与锁定', icon: $r('sys.symbol.lock'), showHeaderIcon: true }) {
      Column() {
        this.SelectRow('meta-sel-metadata-language', '元数据语言',
          '抓取元数据时优先使用的语言（三字母码）',
          this.cultures, this.preferredMetadataLanguage, (value: string) => {
            this.preferredMetadataLanguage = value;
          })
        this.SelectRow('meta-sel-metadata-country', '元数据国家/地区', '影响分级与首播信息（两字母码）',
          this.countries, this.preferredMetadataCountryCode, (value: string) => {
            this.preferredMetadataCountryCode = value;
          })
        SettingsToggleRow({
          title: '锁定条目',
          subtitle: '锁定后服务端不再用抓取结果覆盖它（`LockData`）',
          isOn: this.lockData,
          controlId: 'meta-toggle-lock',
          onChange: (value: boolean) => {
            this.lockData = value;
          }
        })
        Column({ space: 8 }) {
          Text('锁定的字段')
            .fontSize(ThemeConstants.TITLE_MEDIUM)
            .fontColor(this.colors().textPrimary)
            .width('100%')
          Text('选中的字段在刷新时不会被覆盖；取值来自服务端的 MetadataField 枚举。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(this.lockedFieldChoices, (option: LockedFieldOption) => {
              ChipButton({
                label: option.label,
                selected: this.lockedFields.indexOf(option.value) >= 0,
                onTap: () => {
                  this.toggleLockedField(option.value);
                }
              })
                .margin({ right: 8, bottom: 8 })
            }, (option: LockedFieldOption) => option.value)
          }
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(ThemeConstants.PAGE_PADDING)
      }
      .width('100%')
    }
  }

  @Builder
  IdentifySection() {
    SectionCard({ title: '识别（远程搜索）', icon: $r('sys.symbol.magnifyingglass'),
      showHeaderIcon: true }) {
      Column() {
        this.TextRow('meta-in-search-term', '搜索名称', this.searchHint(), this.searchTerm,
          this.name, 'text', (value: string) => {
            this.searchTerm = value;
          })
        this.TextRow('meta-in-search-year', '发行年', '填了更准；留空 = 不限', this.searchYear,
          '可选', 'number',
          (value: string) => {
            this.searchYear = value;
          })
        SettingsToggleRow({
          title: '用当前外部 ID 精确搜索',
          subtitle: '按 ID 查比按名字查准得多（改错 ID 后纠正时用）',
          isOn: this.searchByIdentifier,
          controlId: 'meta-toggle-search-id',
          onChange: (value: boolean) => {
            this.searchByIdentifier = value;
          }
        })
        Row({ space: 12 }) {
          SecondaryButton({
            label: this.searching ? '搜索中…' : '开始搜索',
            fullWidth: false,
            buttonEnabled: !this.searching,
            controlId: 'meta-search-go',
            onTap: () => {
              this.search();
            }
          })
          Blank()
        }
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
          bottom: 8 })

        if (this.remoteSearchType === 'MusicAlbum') {
          Text('音乐元数据由服务端内置的 MusicBrainz 提供方返回：专辑按「专辑名 + 专辑艺术家」'
            + '搜索，专辑艺术家取自上面「音乐」分区里的字段（为空时退回「艺术家」）。'
            + 'MusicBrainz 不返回封面图，所以候选没有缩略图。\n'
            + '另注意：服务端在「完全刷新」时会用专辑内曲目的值重算名称 / 专辑艺术家 / 艺术家'
            + '（`AlbumMetadataService.UpdateMetadataFromChildren`），'
            + '因此「应用」之后这几项可能又被曲目里的值覆盖。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textTertiary)
            .width('100%')
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
              bottom: 8 })
        } else if (this.remoteSearchType === 'MusicArtist') {
          Text('艺术家同样来自服务端内置的 MusicBrainz；候选只带 MusicBrainz 的艺术家 ID，'
            + '不含图片。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textTertiary)
            .width('100%')
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
              bottom: 8 })
        }

        if (this.candidates.length > 0) {
          Text(`候选（${this.candidates.length}）—— 「应用」会用该结果覆盖当前元数据`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
              bottom: 4 })
          SettingsToggleRow({
            title: '同时替换图片',
            subtitle: this.replaceImagesHint(),
            isOn: this.replaceImagesOnApply,
            controlId: 'meta-toggle-replace-images',
            onChange: (value: boolean) => {
              this.replaceImagesOnApply = value;
            }
          })
          ForEach(this.candidates, (candidate: RemoteSearchCandidate) => {
            this.CandidateRow(candidate)
          }, (candidate: RemoteSearchCandidate) => `${candidate.name}-${candidate.raw.length}`)
        } else if (this.searched && !this.searching) {
          Text('没有候选条目。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
            .padding(ThemeConstants.PAGE_PADDING)
        }
      }
      .width('100%')
    }
  }

  @Builder
  CandidateRow(candidate: RemoteSearchCandidate) {
    Row({ space: 12 }) {
      // 音乐候选（MusicBrainz）没有图片，画一个空框只会让人以为加载失败 —— 整块不画
      if (candidate.imageUrl.length > 0) {
        JellyfinImage({
          url: candidate.imageUrl,
          imgWidth: 60,
          imgHeight: this.candidateImageHeight(),
          cornerRadius: 8
        })
      }
      Column({ space: 4 }) {
        Text(candidate.name)
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontColor(this.colors().textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(candidate.subtitle())
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().textSecondary)
          .maxLines(2)
        if (candidate.overview.length > 0) {
          Text(candidate.overview)
            .fontSize(ThemeConstants.LABEL_SMALL)
            .fontColor(this.colors().textTertiary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      TextButton({
        label: '应用',
        controlId: `meta-apply-${candidate.name}`,
        onTap: () => {
          this.askApply(candidate);
        }
      })
    }
    .width('100%')
    .padding(ThemeConstants.PAGE_PADDING)
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  RefreshSection() {
    SectionCard({ title: '刷新元数据', icon: $r('sys.symbol.arrow_2_circlepath'),
      showHeaderIcon: true }) {
      Column() {
        Column({ space: 8 }) {
          Text('刷新模式')
            .fontSize(ThemeConstants.TITLE_MEDIUM)
            .fontColor(this.colors().textPrimary)
            .width('100%')
          Text('「仅补缺失」只填服务端认为缺的字段；「完全刷新」重新抓取并按下面两项决定是否覆盖。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
          Row({ space: 8 }) {
            ForEach(REFRESH_MODE_OPTIONS, (option: RefreshModeOption) => {
              ChipButton({
                label: option.label,
                selected: this.refreshMode === option.value,
                onTap: () => {
                  this.refreshMode = option.value;
                  this.notice('', true);
                }
              })
            }, (option: RefreshModeOption) => option.value)
            Blank()
          }
          .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(ThemeConstants.PAGE_PADDING)

        SettingsToggleRow({
          title: '替换全部元数据',
          subtitle: '仅在「完全刷新」下生效：会覆盖你手改过的字段',
          isOn: this.replaceAllMetadata,
          controlId: 'meta-toggle-replace-all-meta',
          onChange: (value: boolean) => {
            this.replaceAllMetadata = value;
          }
        })
        SettingsToggleRow({
          title: '替换全部图片',
          subtitle: '仅在「完全刷新」下生效：会删除并重新抓取图片',
          isOn: this.replaceAllImages,
          controlId: 'meta-toggle-replace-all-images',
          onChange: (value: boolean) => {
            this.replaceAllImages = value;
          }
        })
        Row({ space: 12 }) {
          SecondaryButton({
            label: this.refreshing ? '已请求…' : '刷新这个条目',
            fullWidth: false,
            buttonEnabled: !this.refreshing,
            controlId: 'meta-refresh',
            onTap: () => {
              if (this.refreshMode === 'FullRefresh' && this.replaceAllMetadata) {
                this.confirmReturnId = 'meta-refresh';
                this.confirmKind = 'refreshFull';
              } else {
                this.refresh();
              }
            }
          })
          Blank()
        }
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
          bottom: 8 })
      }
      .width('100%')
    }
  }

  @Builder
  CoverSection() {
    SectionCard({ title: '封面与图片', icon: $r('sys.symbol.display'), showHeaderIcon: true }) {
      Column() {
        if (this.coverImages.length === 0) {
          Text('这个条目当前没有图片。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
            .padding(ThemeConstants.PAGE_PADDING)
        }
        ForEach(this.coverImages, (image: ItemImage) => {
          Row({ space: 12 }) {
            JellyfinImage({
              url: image.url,
              imgWidth: 80,
              imgHeight: 120,
              cornerRadius: 8
            })
            Column({ space: 4 }) {
              Text(image.typeLabel())
                .fontSize(ThemeConstants.TITLE_MEDIUM)
                .fontColor(this.colors().textPrimary)
              Text(`${image.type} · ${image.sizeLabel()}`)
                .fontSize(ThemeConstants.LABEL_SMALL)
                .fontColor(this.colors().textSecondary)
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            TextButton({
              label: '删除',
              tone: 'danger',
              controlId: `meta-delete-${image.type}-${image.index}`,
              onTap: () => {
                this.askDeleteImage(image);
              }
            })
          }
          .width('100%')
          .padding(ThemeConstants.PAGE_PADDING)
          .alignItems(VerticalAlign.Top)
        }, (image: ItemImage) => `${image.type}-${image.index}-${image.url}`)

        Divider().color(this.colors().divider).strokeWidth(0.5)
        this.SelectRow('meta-sel-cover-type', '图片类型', '「海报」就是 Primary',
          this.imageTypeOptions(), this.coverType,
          (value: string) => {
            this.coverType = value.length > 0 ? value : 'Primary';
          })
        this.TextRow('meta-in-cover-url', '从地址添加',
          '由**服务器**去抓取这个地址的图片并保存', this.coverUrl,
          'https://…', 'text', (value: string) => {
            this.coverUrl = value;
          })
        Row({ space: 12 }) {
          SecondaryButton({
            label: this.coverBusy ? '处理中…' : '抓取并设为封面',
            fullWidth: false,
            buttonEnabled: !this.coverBusy,
            controlId: 'meta-cover-fetch',
            onTap: () => {
              this.setCoverFromUrl();
            }
          })
          Blank()
        }
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
          bottom: 8 })
        Text('本地上传（`POST /Items/{itemId}/Images/{type}`，二进制体）暂未实现：'
          + '模拟器上没有可验证的图片来源。')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textTertiary)
          .width('100%')
          .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
            bottom: 12 })
      }
      .width('100%')
    }
  }

  @Builder
  ConfirmOverlay(title: string, body: string, confirmLabel: string,
                 onConfirm: () => void) {
    Column() {
      Column({ space: 16 }) {
        Text(title)
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .width('100%')
        Text(body)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          .fontColor(this.colors().textSecondary)
          .width('100%')
        Row({ space: 8 }) {
          Blank()
          TextButton({
            label: '取消',
            onTap: () => {
              this.closeConfirm();
            }
          })
          Button(confirmLabel)
            .height(40)
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.colors().brandPrimary)
            .fontColor(this.colors().onBrand)
            .id('meta-confirm')
            .focusable(true)
            .stateStyles({
              // 焦点环只在**真正聚焦**时画：无条件描边会让电视上每个控件都常挂一圈框
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusKey === 'meta-confirm' ? TvMode.focusRingWidth() : 0,
        color: this.colors().textPrimary,
        radius: 8
      })
      .onFocus(() => {
        this.focusKey = 'meta-confirm';
      })
      .onBlur(() => {
        if (this.focusKey === 'meta-confirm') {
          this.focusKey = '';
        }
      })
            .onAppear(() => {
              TvMode.requestFocus(this.getUIContext(), 'meta-confirm');
            })
            .onClick(() => {
              onConfirm();
            })
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => { onConfirm(); })) {
                event.stopPropagation();
              }
            })
        }
        .width('100%')
      }
      .padding(24)
      .backgroundColor(this.colors().cardBackground)
      .borderRadius(28)
      .width('80%')
      .onClick(() => {
        // 阻断冒泡到遮罩，避免点卡片误关闭
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.colors().scrim)
    // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
    .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
    .onClick(() => {
      this.closeConfirm();
    })
  }

  @Builder
  Content() {
    Scroll() {
      Column() {
        if (this.editorError.length > 0) {
          Text(`编辑器信息读取失败：${this.editorError}（分级/语言下拉退化为不可选，字段仍可编辑）`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().error)
            .width('100%')
            .padding(ThemeConstants.PAGE_PADDING)
        }
        this.BasicSection()
        this.CategorySection()
        if (this.showsMusicRows()) {
          this.MusicSection()
        }
        this.RatingSection()
        this.ExternalIdSection()
        this.LanguageSection()
        if (this.remoteSearchType.length > 0) {
          this.IdentifySection()
        } else {
          SectionCard({ title: '识别（远程搜索）', icon: $r('sys.symbol.magnifyingglass'),
            showHeaderIcon: true }) {
            Text(this.noRemoteSearchReason())
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
              .width('100%')
              .padding(ThemeConstants.PAGE_PADDING)
          }
        }
        this.RefreshSection()
        this.CoverSection()
        Blank().height(24)
      }
      .width('100%')
      .constraintSize({ maxWidth: ThemeConstants.SETTINGS_MAX_WIDTH })
    }
    .width('100%')
    .layoutWeight(1)
    .scrollBar(BarState.Auto)
  }

  build() {
    Stack() {
      Column() {
        PageHeader({
          title: this.metadataTitle.length > 0 ? `编辑元数据 · ${this.metadataTitle}` : '编辑元数据',
          onBack: () => {
            this.goBack();
          }
        })

        if (!AppViewModel.getInstance().isAdmin) {
          EmptyState({
            message: '需要管理员权限',
            detail: '编辑元数据、识别与刷新在服务端都是 RequiresElevation 操作。',
            icon: $r('sys.symbol.lock')
          })
        } else if (this.status === UiState.LOADING || this.status === UiState.REFRESHING) {
          LoadingState({ hint: '读取条目元数据…' })
        } else if (this.status === UiState.ERROR) {
          EmptyState({
            message: this.errorMsg.length > 0 ? this.errorMsg : '加载失败',
            actionLabel: '重试',
            onAction: () => {
              this.load();
            }
          })
        } else {
          if (this.actionMessage.length > 0) {
            Text(this.actionMessage)
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.actionOk ? this.colors().success : this.colors().error)
              .width('100%')
              .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
                top: 8, bottom: 8 })
          }
          this.Content()
          Row() {
            PrimaryButton({
              label: this.saving ? '保存中…' : '保存',
              buttonEnabled: !this.saving,
              controlId: 'meta-save',
              onTap: () => {
                this.save();
              }
            })
          }
          .width('100%')
          .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
            top: 8, bottom: 12 })
          .backgroundColor(this.colors().cardBackground)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().pageBackground)

      if (this.confirmKind === 'apply') {
        this.ConfirmOverlay('应用识别结果', this.applyConfirmBody(), '覆盖', () => {
          this.applyCandidate();
        })
      } else if (this.confirmKind === 'deleteImage') {
        this.ConfirmOverlay('删除图片',
          `确定删除 ${this.pendingDeleteType} 吗？该操作不可撤销（服务端会删掉图片文件）。`,
          '删除', () => {
            this.deleteImage();
          })
      } else if (this.confirmKind === 'refreshFull') {
        this.ConfirmOverlay('完全刷新并替换元数据',
          '「完全刷新」+「替换全部元数据」会重新抓取并覆盖当前所有字段，包括你手改过的内容。',
          '继续', () => {
            this.closeConfirm();
            this.refresh();
          })
      }
    }
    .width('100%')
    .height('100%')
  }
}
