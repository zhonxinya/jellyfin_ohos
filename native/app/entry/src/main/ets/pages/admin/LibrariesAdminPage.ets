import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../../plugins/JellyfinNative';
import { JsonUtil } from '../../common/JsonUtil';
import { UiState } from '../../common/UiState';
import { ThemeColors, ThemeConstants } from '../../common/ThemeConstants';
import { AppViewModel } from '../../viewmodel/AppViewModel';
import {
  LibraryCollectionType,
  LibraryEntry,
  LIBRARY_COLLECTION_TYPES,
  collectionTypeColor,
  collectionTypeLabel,
  parseLibraryEntries
} from '../../common/LibraryModels';
import { PageHeader } from '../../components/PageHeader';
import { LoadingState } from '../../components/LoadingState';
import { EmptyState } from '../../components/EmptyState';
import { JellyfinImage } from '../../components/JellyfinImage';
import { ChipButton } from '../../components/ChipButton';
import { PrimaryButton } from '../../components/PrimaryButton';
import { SecondaryButton } from '../../components/SecondaryButton';
import { DangerButton } from '../../components/DangerButton';
import { TextButton } from '../../components/TextButton';
import { AppIconButton } from '../../components/AppIconButton';
import { TvMode } from '../../common/TvMode';
import { SettingCell } from '../../components/SettingCell';

/** 每个媒体库卡片上的操作（对应服务端 LibraryStructureController 的各个端点） */
class LibraryAction {
  key: string;
  label: string;
  /** 系统符号名：图标与文字一起出现，扫一眼就能分辨哪个是危险操作 */
  icon: Resource;
  danger: boolean;

  constructor(key: string, label: string, icon: Resource, danger: boolean) {
    this.key = key;
    this.label = label;
    this.icon = icon;
    this.danger = danger;
  }
}

const ACTIONS: LibraryAction[] = [
  new LibraryAction('paths', '路径', $r('sys.symbol.folder'), false),
  new LibraryAction('cover', '封面', $r('sys.symbol.save'), false),
  new LibraryAction('options', '媒体库选项', $r('sys.symbol.list_bullet'), false),
  // 注意：系统符号里没有 rotate（`rotate` 在 media 段，不是符号），扫描用"循环箭头"
  new LibraryAction('scan', '扫描', $r('sys.symbol.arrow_2_circlepath'), false),
  new LibraryAction('rename', '重命名', $r('sys.symbol.textformat'), false),
  new LibraryAction('delete', '删除', $r('sys.symbol.xmark_circle_fill'), true)
];

/**
 * 设置 → 媒体库管理。
 *
 * 对照服务端（`docs/jellyfin-10.8.12`）实现的完整能力：
 * - `GET  /Library/VirtualFolders`                    列表（名称/类型/路径/刷新进度/选项）
 * - `POST /Library/VirtualFolders`                    新增（名称 + 集合类型 + 路径，可带完整选项）
 * - `POST /Library/VirtualFolders/Name`               重命名
 * - `DELETE /Library/VirtualFolders`                  删除
 * - `POST /Library/VirtualFolders/Paths`              加路径
 * - `POST /Library/VirtualFolders/Paths/Update`       改路径（含网络路径映射）
 * - `DELETE /Library/VirtualFolders/Paths`            移除路径
 * - `POST /Library/VirtualFolders/LibraryOptions`     整体替换媒体库选项
 * - `POST /Library/Refresh`                           扫描全部媒体库
 * - `POST /Items/{itemId}/Refresh`                    只扫描一个媒体库
 * - `GET  /Items/{itemId}/Images`                     封面信息（类型/尺寸）
 * - `POST /Items/{itemId}/RemoteImages/Download`      由服务器抓取 URL 图片作为封面
 * - `DELETE /Items/{itemId}/Images/{imageType}`       删除封面
 *
 * 请求构造与响应解析都在 C++（`core/api/library_admin_api.*`），本页只管展示与表单状态。
 */
@Entry
@Component
struct LibrariesAdminPage {
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private folders: LibraryEntry[] = [];
  /**
   * 列表版本号。
   * ArkUI 的 `ForEach` 按 key 复用条目：key 不变时条目不会重建，
   * 于是"同一个库扫描进度变了 / 路径增删了"这类**内容变化但 key 不变**的情况就会显示旧内容。
   * 这里把版本号拼进 key，让每次重新拉取都强制重建卡片。
   */
  @State private listRev: number = 0;
  @State private actionMessage: string = '';
  @State private actionOk: boolean = false;
  @State private actionBusy: boolean = false;

  /** 新增表单 */
  @State private showAddForm: boolean = false;
  @State private newName: string = '';
  @State private newTypeIndex: number = 0;
  @State private newPath: string = '';
  @State private newRefresh: boolean = true;

  /** 重命名表单 */
  @State private showRenameForm: boolean = false;
  @State private renameTarget: string = '';
  @State private renameValue: string = '';

  /** 删除确认 */
  @State private showDeleteConfirm: boolean = false;
  @State private deleteTarget: LibraryEntry | null = null;
  @State private deleteRefresh: boolean = true;

  /** 扫描菜单（选一次扫描力度） */
  @State private showScanSheet: boolean = false;
  @State private scanTarget: LibraryEntry | null = null;

  /** 封面浮层 */
  @State private showCoverSheet: boolean = false;
  @State private coverTarget: LibraryEntry | null = null;
  @State private coverUrl: string = '';
  /** 服务端已有的图片摘要（如 `Primary 1280×720`） */
  @State private coverInfo: string = '';

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * 弹层关闭后要把光标还给谁（打开弹层的那个 chip / 「+」）。
   * 弹层里的节点随 `if` 一起卸载，焦点不会自动回收 —— 电视上弹一次再关掉，整页遥控器失效。
   */
  private focusReturnId: string = 'library-create';

  /** 当前弹层的初始焦点锚点：都先落在「取消」上（危险操作不预置到确认键） */
  private dialogEntryId(): string {
    if (this.showAddForm) {
      return 'library-add-cancel';
    }
    if (this.showRenameForm) {
      return 'library-rename-cancel';
    }
    if (this.showScanSheet) {
      return 'library-scan-cancel';
    }
    if (this.showCoverSheet) {
      return 'library-cover-cancel';
    }
    return 'library-delete-cancel';
  }

  private refocus(id: string = ''): void {
    TvMode.requestFocusRetry(id.length > 0 ? id : this.focusReturnId);
  }

  /** 关闭全部弹层并回焦（取消按钮与点遮罩共用）。 */
  private closeDialogs(): void {
    this.showAddForm = false;
    this.showRenameForm = false;
    this.showDeleteConfirm = false;
    this.showScanSheet = false;
    this.showCoverSheet = false;
    this.scanTarget = null;
    this.deleteTarget = null;
    this.coverTarget = null;
    this.notice('', true);
    this.refocus();
  }

  aboutToAppear(): void {
    this.reload();
  }

  onPageShow(): void {
    // 从「路径」「媒体库选项」子页返回后要刷新列表（选项摘要/路径数会变）
    if (this.status === UiState.SUCCESS) {
      this.reload();
    }
  }

  private async reload(): Promise<void> {
    if (this.folders.length === 0) {
      this.status = UiState.LOADING;
    }
    this.errorMsg = '';
    const raw: string = await JellyfinNative.libraryVirtualFolders();
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      this.status = UiState.ERROR;
      this.errorMsg = result.message.length > 0 ? result.message : '加载失败';
      return;
    }
    this.folders = parseLibraryEntries(result.data);
    this.listRev = this.listRev + 1;
    this.status = this.folders.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
  }

  private notice(message: string, ok: boolean): void {
    this.actionMessage = message;
    this.actionOk = ok;
  }

  private errorOf(raw: string, fallback: string): string {
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (result.ok) {
      return '';
    }
    return result.message.length > 0 ? result.message : fallback;
  }

  // ── 新增 ────────────────────────────────────────────────────────────────

  private async addLibrary(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const name: string = this.newName.trim();
    const path: string = this.newPath.trim();
    if (name.length === 0) {
      this.notice('请输入媒体库名称', false);
      return;
    }
    // 服务端要求路径在服务器本机真实存在（LibraryManager.AddVirtualFolder 里 Directory.Exists），
    // 这里只做空值校验：路径是否存在只有服务器知道，交给服务端报错更准确。
    const type: LibraryCollectionType = LIBRARY_COLLECTION_TYPES[this.newTypeIndex];
    const paths: string[] = path.length > 0 ? [path] : [];
    this.actionBusy = true;
    this.notice('', true);
    const raw: string = await JellyfinNative.libraryAddVirtualFolder(
      name, type.value, JSON.stringify(paths), '{}', this.newRefresh);
    const message: string = this.errorOf(raw, '添加媒体库失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.showAddForm = false;
    this.newName = '';
    this.newPath = '';
    this.refocus('library-create');
    this.notice(`已添加「${name}」，可在卡片上继续配置选项`, true);
    this.reload();
  }

  // ── 重命名 ──────────────────────────────────────────────────────────────

  private requestRename(folder: LibraryEntry): void {
    if (this.actionBusy) {
      return;
    }
    this.renameTarget = folder.name;
    this.renameValue = folder.name;
    this.focusReturnId = `library-action-${folder.key()}-rename`;
    this.notice('', true);
    this.showRenameForm = true;
  }

  private async renameLibrary(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const newName: string = this.renameValue.trim();
    if (newName.length === 0 || newName === this.renameTarget) {
      this.closeDialogs();
      return;
    }
    const oldName: string = this.renameTarget;
    this.actionBusy = true;
    const raw: string = await JellyfinNative.libraryRenameVirtualFolder(oldName, newName, false);
    const message: string = this.errorOf(raw, '重命名失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.closeDialogs();
    this.notice(`「${oldName}」已重命名为「${newName}」`, true);
    this.reload();
  }

  // ── 扫描 ────────────────────────────────────────────────────────────────

  private requestScan(folder: LibraryEntry): void {
    if (this.actionBusy) {
      return;
    }
    if (folder.itemId.length === 0) {
      this.notice('该媒体库缺少 ItemId，无法单独扫描；请用「扫描全部」', false);
      return;
    }
    this.scanTarget = folder;
    this.focusReturnId = `library-action-${folder.key()}-scan`;
    this.notice('', true);
    this.showScanSheet = true;
  }

  /**
   * 只扫描一个媒体库。参数含义（`ItemRefreshController`）：
   * - `ValidationOnly`：只补新增/缺失的文件，不动已有元数据（默认，最轻）
   * - `FullRefresh`：重新抓取元数据；`replaceMetadata` 才会覆盖已存在的字段
   */
  private async scanFolder(full: boolean, replaceMetadata: boolean, replaceImages: boolean): Promise<void> {
    const target: LibraryEntry | null = this.scanTarget;
    if (target === null || this.actionBusy) {
      return;
    }
    this.showScanSheet = false;
    this.refocus();
    this.actionBusy = true;
    const mode: string = full ? 'FullRefresh' : 'ValidationOnly';
    const raw: string = await JellyfinNative.libraryScanFolder(
      target.itemId, mode, mode, replaceMetadata, replaceImages);
    const message: string = this.errorOf(raw, '启动扫描失败');
    this.actionBusy = false;
    this.scanTarget = null;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.notice(`已排队扫描「${target.name}」，进度见卡片上的刷新状态`, true);
    this.reload();
  }

  private async scanAll(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    this.actionBusy = true;
    const raw: string = await JellyfinNative.libraryScanAll();
    const message: string = this.errorOf(raw, '启动扫描失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.notice('已排队扫描全部媒体库', true);
    this.reload();
  }

  // ── 删除 ────────────────────────────────────────────────────────────────

  private requestDelete(folder: LibraryEntry): void {
    if (this.actionBusy) {
      return;
    }
    this.deleteTarget = folder;
    this.focusReturnId = `library-action-${folder.key()}-delete`;
    this.notice('', true);
    this.showDeleteConfirm = true;
  }

  private async deleteLibrary(): Promise<void> {
    const target: LibraryEntry | null = this.deleteTarget;
    if (target === null || this.actionBusy) {
      return;
    }
    this.actionBusy = true;
    const raw: string = await JellyfinNative.libraryRemoveVirtualFolder(target.name, this.deleteRefresh);
    const message: string = this.errorOf(raw, '删除媒体库失败');
    this.actionBusy = false;
    this.showDeleteConfirm = false;
    this.deleteTarget = null;
    // 被删的卡片连同它的 chip 一起消失，光标回到「+」
    this.refocus('library-create');
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.notice(`已删除「${target.name}」`, true);
    this.reload();
  }

  // ── 跳转 ────────────────────────────────────────────────────────────────

  /** 子页只需要库名 + ItemId + 类型 + 选项，用 router 参数整体带过去（避免子页再拉一次列表） */
  private openChild(url: string, folder: LibraryEntry): void {
    router.pushUrl({
      url: url,
      params: {
        name: folder.name,
        itemId: folder.itemId,
        collectionType: folder.collectionType,
        options: folder.options.toJson()
      }
    });
  }

  private handleAction(actionKey: string, folder: LibraryEntry): void {
    if (actionKey === 'paths') {
      this.openChild('pages/admin/LibraryPathsPage', folder);
    } else if (actionKey === 'cover') {
      this.openCoverSheet(folder);
    } else if (actionKey === 'options') {
      this.openChild('pages/admin/LibraryOptionsPage', folder);
    } else if (actionKey === 'scan') {
      this.requestScan(folder);
    } else if (actionKey === 'rename') {
      this.requestRename(folder);
    } else if (actionKey === 'delete') {
      this.requestDelete(folder);
    }
  }

  // ── 封面 ────────────────────────────────────────────────────────────────

  /**
   * 打开封面浮层，并先问服务端要"当前有哪些图片、多大"。
   *
   * 为什么先查一次：卡片上只显示"有没有封面"，进了浮层要能说清"当前是 1280×720 的 Primary"，
   * 用户才知道自己是在替换什么。查询失败不阻断（浮层照常可用，只是尺寸行不显示）。
   */
  private async openCoverSheet(folder: LibraryEntry): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    if (folder.itemId.length === 0) {
      this.notice('该媒体库还没有被服务器索引（缺少 ItemId），无法设置封面；请先「扫描全部」', false);
      return;
    }
    this.coverTarget = folder;
    this.coverUrl = '';
    this.coverInfo = '';
    this.focusReturnId = `library-action-${folder.key()}-cover`;
    this.notice('', true);
    this.showCoverSheet = true;
    const raw: string = await JellyfinNative.libraryCoverInfo(folder.itemId);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      this.coverInfo = '';
      return;
    }
    const items: Object[] = JsonUtil.extractItems(result.data);
    const parts: string[] = [];
    for (let i = 0; i < items.length; i++) {
      const info: ESObject = items[i] as ESObject;
      const type: string = JsonUtil.getString(info, 'ImageType', '');
      const width: number = JsonUtil.getNumber(info, 'Width', 0);
      const height: number = JsonUtil.getNumber(info, 'Height', 0);
      if (type.length > 0) {
        parts.push(width > 0 && height > 0 ? `${type} ${width}×${height}` : type);
      }
    }
    this.coverInfo = parts.length > 0 ? parts.join('、') : '当前没有封面';
  }

  private async setCover(): Promise<void> {
    const target: LibraryEntry | null = this.coverTarget;
    if (target === null || this.actionBusy) {
      return;
    }
    const url: string = this.coverUrl.trim();
    if (url.length === 0) {
      this.notice('请输入图片地址（http/https）', false);
      return;
    }
    if (url.indexOf('http://') !== 0 && url.indexOf('https://') !== 0) {
      this.notice('图片地址必须以 http:// 或 https:// 开头', false);
      return;
    }
    this.actionBusy = true;
    const raw: string =
      await JellyfinNative.librarySetCoverFromUrl(target.itemId, 'Primary', url);
    const message: string = this.errorOf(raw, '设置封面失败（服务器可能抓不到这个地址）');
    this.actionBusy = false;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.showCoverSheet = false;
    this.coverTarget = null;
    this.refocus();
    this.notice('封面已更新（由服务器抓取该地址）', true);
    this.reload();
  }

  private async removeCover(): Promise<void> {
    const target: LibraryEntry | null = this.coverTarget;
    if (target === null || this.actionBusy) {
      return;
    }
    this.actionBusy = true;
    const raw: string = await JellyfinNative.libraryDeleteCover(target.itemId, 'Primary', -1);
    const message: string = this.errorOf(raw, '删除封面失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.notice(message, false);
      return;
    }
    this.showCoverSheet = false;
    this.coverTarget = null;
    this.refocus();
    this.notice('封面已删除，卡片会显示首字占位块', true);
    this.reload();
  }

  // ── 视图 ────────────────────────────────────────────────────────────────

  @Builder
  ActionChip(action: LibraryAction, folder: LibraryEntry) {
    ChipButton({
      label: action.label,
      icon: action.icon,
      tone: action.danger ? 'danger' : 'neutral',
      // 供弹层关闭后回焦（见 focusReturnId）
      controlId: `library-action-${folder.key()}-${action.key}`,
      onTap: () => {
        this.handleAction(action.key, folder);
      }
    })
  }

  /**
   * 卡片上的"选项摘要"。
   *
   * 改成分行 + 小胶囊：原来三项挤成一行（`实时监控开 · 章节图关 · 元数据语言 默认`），
   * 长库名/长语言码时会被挤掉；分行后每项独立，且"关"的状态用更暗的颜色，扫起来更快。
   */
  @Builder
  OptionSummary(folder: LibraryEntry) {
    Column({ space: 4 }) {
      Row({ space: 6 }) {
        Text('实时监控')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textTertiary)
        Text(folder.options.getBool('EnableRealtimeMonitor', true) ? '开' : '关')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(folder.options.getBool('EnableRealtimeMonitor', true)
            ? this.colors().success : this.colors().textSecondary)
        Text('章节图')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textTertiary)
          .margin({ left: 8 })
        Text(folder.options.getBool('EnableChapterImageExtraction', false) ? '开' : '关')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(folder.options.getBool('EnableChapterImageExtraction', false)
            ? this.colors().success : this.colors().textSecondary)
        Text('元数据语言')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textTertiary)
          .margin({ left: 8 })
        Text(folder.options.getString('PreferredMetadataLanguage', '').length > 0
          ? folder.options.getString('PreferredMetadataLanguage', '') : '默认')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  LibraryCard(folder: LibraryEntry) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        // 封面：媒体库自己设过图才有（PrimaryImageItemId），没有就渲染首字占位块
        if (folder.coverUrl.length > 0) {
          JellyfinImage({
            url: folder.coverUrl,
            imgWidth: 64,
            imgHeight: 64,
            cornerRadius: 8,
            placeholderIcon: 'folder'
          })
        } else {
          Text(folder.name.length > 0 ? folder.name.substring(0, 1) : '库')
            .fontSize(ThemeConstants.TITLE_LARGE)
            .fontColor(this.colors().onBrand)
            .width(64)
            .height(64)
            .textAlign(TextAlign.Center)
            .backgroundColor(collectionTypeColor(folder.collectionType, this.colors().brandPrimary,
              this.colors().onSurfaceVariant))
            .borderRadius(8)
        }

        Column({ space: 4 }) {
          Row() {
            Text(collectionTypeLabel(folder.collectionType))
              .fontSize(ThemeConstants.LABEL_SMALL)
              .fontColor(this.colors().onBrand)
              .padding({ left: 8, right: 8, top: 2, bottom: 2 })
              .backgroundColor(collectionTypeColor(folder.collectionType, this.colors().brandPrimary,
                this.colors().onSurfaceVariant))
              .borderRadius(6)
              .maxLines(1)
            Text(folder.name)
              .fontSize(ThemeConstants.BODY_MEDIUM)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().textPrimary)
              .layoutWeight(1)
              .margin({ left: 8 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')

          Text(`${folder.locations.length} 个路径`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (folder.locations.length > 0) {
        Column({ space: 4 }) {
          ForEach(folder.locations, (p: string) => {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.folder'))
                .fontSize(ThemeConstants.ICON_SMALL)
                .fontColor([this.colors().textTertiary])
              Text(p)
                .fontSize(ThemeConstants.META_SMALL)
                .fontColor(this.colors().textSecondary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
          }, (p: string) => p)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
      } else {
        Text('未配置媒体路径 —— 点「路径」添加（服务器上的绝对路径）')
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().warning)
          .width('100%')
      }

      this.OptionSummary(folder)

      // 扫描进度：服务端只在正在扫描时给出 RefreshProgress（0–100）
      if (folder.refreshing) {
        Row({ space: 8 }) {
          Text(`扫描中 ${Math.round(folder.refreshProgress)}%`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().brandPrimary)
          Progress({ value: folder.refreshProgress, total: 100, type: ProgressType.Linear })
            .layoutWeight(1)
            .color(this.colors().brandPrimary)
        }
        .width('100%')
      } else if (folder.refreshStatus.length > 0) {
        Text(`刷新状态：${folder.refreshStatus}`)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
          .width('100%')
      }

      /*
       * 操作行必须能换行：五个带图标的胶囊在窄屏上一行放不下，
       * 用单行 Row 会把「重命名」「删除」挤到屏幕外（实测点不到）。
       */
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(ACTIONS, (action: LibraryAction) => {
          Column() {
            this.ActionChip(action, folder)
          }
          .margin({ right: 8, bottom: 8 })
        }, (action: LibraryAction) => action.key)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .clip(true)
  }

  @Builder
  AddForm() {
    Column({ space: 12 }) {
      Text('添加媒体库')
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      TextInput({ text: this.newName, placeholder: '媒体库名称（例如：电影）' })
        .id('library-add-name')
        .width('100%')
        .onChange((value: string) => {
          this.newName = value;
        })
        // DOWN 去向是 chip（Button）→ nextIsButton=true，走 handOffFromInput（见 TvMode）
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '',
            'library-add-type-0', true)) {
            event.stopPropagation();
          }
        })
      Text('内容类型')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(LIBRARY_COLLECTION_TYPES, (item: LibraryCollectionType, index: number) => {
          Column() {
            // ChipButton 自带焦点环与确定键处理；裸 Text 在电视上既不可聚焦也点不动
            ChipButton({
              label: item.label,
              selected: index === this.newTypeIndex,
              controlId: `library-add-type-${index}`,
              onTap: () => {
                this.newTypeIndex = index;
                // key 带选中态：chip 会重建，重建后把焦点还给刚点的那个
                setTimeout(() => {
                  TvMode.requestFocus(this.getUIContext(), `library-add-type-${index}`);
                }, 120);
              }
            })
          }
          .margin({ right: 8, bottom: 8 })
        }, (item: LibraryCollectionType, index: number) =>
          `${item.value}_${this.newTypeIndex === index ? 1 : 0}`)
      }
      .width('100%')
      TextInput({ text: this.newPath, placeholder: '媒体路径（服务器上的绝对路径，可留空稍后添加）' })
        .id('library-add-path')
        .width('100%')
        .onChange((value: string) => {
          this.newPath = value;
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            'library-add-type-0', 'library-add-cancel', true)) {
            event.stopPropagation();
          }
        })
      SettingCell({
        title: '添加后立即扫描',
        showToggle: true,
        toggleOn: this.newRefresh,
        controlId: 'library-add-refresh',
        onToggle: (value: boolean) => {
          this.newRefresh = value;
        }
      })
      Text('路径必须是 Jellyfin 服务器本机能访问到的目录；不符合时服务端会直接拒绝。')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      if (this.actionMessage.length > 0) {
        Text(this.actionMessage)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.actionOk ? this.colors().success : this.colors().error)
          .width('100%')
      }
      Row({ space: 8 }) {
        SecondaryButton({
          label: '取消',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-add-cancel',
          onTap: () => { this.closeDialogs(); }
        })
          .layoutWeight(1)
        PrimaryButton({
          label: this.actionBusy ? '提交中...' : '添加',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-add-submit',
          onTap: () => {
            this.addLibrary();
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
    }
    .padding(20)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .width('85%')
    .onClick(() => {
      // 阻止点穿到遮罩
    })
  }

  @Builder
  RenameForm() {
    Column({ space: 12 }) {
      Text('重命名媒体库')
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      Text(`当前名称：${this.renameTarget}`)
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      TextInput({ text: this.renameValue, placeholder: '新名称' })
        .id('library-rename-value')
        .width('100%')
        .onChange((value: string) => {
          this.renameValue = value;
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            '', 'library-rename-cancel', true)) {
            event.stopPropagation();
          }
        })
      if (this.actionMessage.length > 0) {
        Text(this.actionMessage)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().error)
          .width('100%')
      }
      Row({ space: 8 }) {
        SecondaryButton({
          label: '取消',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-rename-cancel',
          onTap: () => { this.closeDialogs(); }
        })
          .layoutWeight(1)
        PrimaryButton({
          label: this.actionBusy ? '提交中...' : '重命名',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-rename-submit',
          onTap: () => {
            this.renameLibrary();
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
    }
    .padding(20)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .width('85%')
    .onClick(() => {
    })
  }

  @Builder
  ScanSheet() {
    Column({ space: 10 }) {
      Text(`扫描「${this.scanTarget !== null ? this.scanTarget.name : ''}」`)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      Text('缺什么补什么：只处理新增或变更的文件，不改动已有元数据。')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      PrimaryButton({
        label: '扫描新增与变更',
        controlId: 'library-scan-validation',
        onTap: () => {
          this.scanFolder(false, false, false);
        }
      })
      Text('完整刷新：重新抓取元数据，但保留服务器上已经存在的字段与图片。')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      SecondaryButton({
        label: '完整刷新（保留已有）',
        controlId: 'library-scan-full',
        onTap: () => {
          this.scanFolder(true, false, false);
        }
      })
      Text('覆盖刷新：用抓取结果覆盖已有元数据与图片。')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      SecondaryButton({
        label: '覆盖元数据与图片',
        controlId: 'library-scan-replace',
        onTap: () => {
          this.scanFolder(true, true, true);
        }
      })
      SecondaryButton({
        label: '取消',
        controlId: 'library-scan-cancel',
        onTap: () => {
          this.closeDialogs();
        }
      })
    }
    .padding(20)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .width('85%')
    .onClick(() => {
    })
  }

  @Builder
  CoverSheet() {
    Column({ space: 12 }) {
      Text(`「${this.coverTarget !== null ? this.coverTarget.name : ''}」的封面`)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      Text(this.coverInfo.length > 0 ? `服务器上现有：${this.coverInfo}` : '正在读取封面信息…')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      TextInput({ text: this.coverUrl, placeholder: '图片地址（http:// 或 https://）' })
        .id('library-cover-url')
        .width('100%')
        .onChange((value: string) => {
          this.coverUrl = value;
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            '', 'library-cover-submit', true)) {
            event.stopPropagation();
          }
        })
      Text('图片由服务器去抓取并保存，客户端只发送地址，不会让图片经过手机中转。')
        .fontSize(ThemeConstants.META_SMALL)
        .fontColor(this.colors().textTertiary)
        .width('100%')
      if (this.actionMessage.length > 0) {
        Text(this.actionMessage)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.actionOk ? this.colors().success : this.colors().error)
          .width('100%')
          .maxLines(3)
      }
      PrimaryButton({
        label: this.actionBusy ? '处理中...' : '从该地址设置封面',
        busy: this.actionBusy,
        controlId: 'library-cover-submit',
        onTap: () => {
          this.setCover();
        }
      })
      DangerButton({
        label: '删除现有封面',
        busy: this.actionBusy,
        controlId: 'library-cover-remove',
        onTap: () => {
          this.removeCover();
        }
      })
      SecondaryButton({
        label: '取消',
        controlId: 'library-cover-cancel',
        onTap: () => {
          this.closeDialogs();
        }
      })
    }
    .padding(20)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .width('88%')
    .onClick(() => {
    })
  }

  @Builder
  DeleteConfirm() {
    Column({ space: 12 }) {
      Text('删除媒体库？')
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .width('100%')
      Text(`将删除「${this.deleteTarget !== null ? this.deleteTarget.name : ''}」的媒体库配置`
        + '（服务器上的文件不会被删除，媒体条目会在下次扫描时清理）。')
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontColor(this.colors().textSecondary)
        .width('100%')
      SettingCell({
        title: '删除后立即扫描（清理媒体条目）',
        showToggle: true,
        toggleOn: this.deleteRefresh,
        controlId: 'library-delete-refresh',
        onToggle: (value: boolean) => {
          this.deleteRefresh = value;
        }
      })
      if (this.actionMessage.length > 0) {
        Text(this.actionMessage)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().error)
          .width('100%')
      }
      Row({ space: 8 }) {
        SecondaryButton({
          label: '取消',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-delete-cancel',
          onTap: () => { this.closeDialogs(); }
        })
          .layoutWeight(1)
        DangerButton({
          label: this.actionBusy ? '处理中...' : '删除',
          fullWidth: false,
          busy: this.actionBusy,
          controlId: 'library-delete-submit',
          onTap: () => {
            this.deleteLibrary();
          }
        })
          .layoutWeight(1)
      }
      .width('100%')
    }
    .padding(20)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .width('85%')
    .onClick(() => {
    })
  }

  @Builder
  Header() {
    Column() {
      PageHeader({
        title: '媒体库管理',
        onBack: () => {
          router.back();
        }
      })
      if (this.status === UiState.SUCCESS || this.status === UiState.EMPTY) {
        Row({ space: 8 }) {
          Text(`共 ${this.folders.length} 个媒体库`)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .layoutWeight(1)
          TextButton({
            label: this.actionBusy ? '处理中...' : '扫描全部',
            controlId: 'library-scan-all',
            onTap: () => {
              this.scanAll();
            }
          })
          TextButton({
            label: '刷新列表',
            controlId: 'library-reload',
            onTap: () => {
              this.reload();
            }
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 4 })
      }
      if (this.actionMessage.length > 0 && !this.showAddForm && !this.showRenameForm
        && !this.showDeleteConfirm && !this.showScanSheet) {
        Text(this.actionMessage)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.actionOk ? this.colors().success : this.colors().error)
          .width('100%')
          .padding({ left: 16, right: 16, top: 6 })
          .maxLines(3)
      }
    }
    .width('100%')
  }

  /** 电视返回键：先关弹层，再让路由出栈。 */
  onBackPress(): boolean {
    if (this.showAddForm || this.showRenameForm || this.showDeleteConfirm
      || this.showScanSheet || this.showCoverSheet) {
      this.closeDialogs();
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      Column() {
        this.Header()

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
            EmptyState({ message: '这台服务器还没有配置媒体库，点右下角「+」新建一个。' })
          }
        } else {
          List({ space: 12 }) {
            ForEach(this.folders, (folder: LibraryEntry) => {
              ListItem() {
                this.LibraryCard(folder)
              }
            }, (folder: LibraryEntry) => `${folder.key()}#${this.listRev}`)
          }
          .width('100%')
          .layoutWeight(1)
          .padding({ left: 16, right: 16, top: 12, bottom: 96 })
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().pageBackground)

      if (!this.showAddForm && !this.showRenameForm && !this.showDeleteConfirm && !this.showScanSheet) {
        // AppIconButton 自带焦点环与确定键处理（裸 Button 在电视上按确定键没反应）
        AppIconButton({
          icon: $r('sys.symbol.plus_circle'),
          variant: 'primary',
          buttonSize: 56,
          iconSize: ThemeConstants.ICON_XXL,
          controlId: 'library-create',
          onTap: () => {
            if (this.actionBusy) {
              return;
            }
            this.notice('', true);
            this.showAddForm = true;
          }
        })
          .position({ x: '90%', y: '85%' })
      }

      if (this.showAddForm || this.showRenameForm || this.showDeleteConfirm || this.showScanSheet
        || this.showCoverSheet) {
        Column() {
          if (this.showAddForm) {
            this.AddForm()
          } else if (this.showRenameForm) {
            this.RenameForm()
          } else if (this.showScanSheet) {
            this.ScanSheet()
          } else if (this.showCoverSheet) {
            this.CoverSheet()
          } else {
            this.DeleteConfirm()
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.colors().scrim)
        // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
        // 弹层节点随 if 新建，焦点不会自己落进来 —— 不申请的话遥控器在弹层里完全不动
        .onAppear(() => {
          this.refocus(this.dialogEntryId());
        })
        .onClick(() => {
          this.closeDialogs();
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
