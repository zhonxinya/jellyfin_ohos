import router from '@ohos.router';
import promptAction from '@ohos.promptAction';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { SessionStore } from '../services/SessionStore';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { PageHeader } from '../components/PageHeader';
import { SettingCell } from '../components/SettingCell';
import { SettingMenuRow } from '../components/SettingMenuRow';
import { SettingsTile, TvTileData } from '../components/SettingsTile';
import { SettingsTileGroup } from '../components/SettingsTileGroup';
import { SectionCard } from '../components/SectionCard';
import { JsonUtil } from '../common/JsonUtil';
import { SessionUtil } from '../services/SessionUtil';
import { ShortVideoPrefs } from '../common/ShortVideoPrefs';

interface SettingsItem {
  /** 系统符号名，映射见 iconResource()；info 行忽略 */
  icon: string;
  title: string;
  subtitle: string;
  /** info=true 时渲染为无图标、值右对齐的 InfoTile（对应 Flutter _InfoTile） */
  info?: boolean;
  route?: string;
  action?: string;
  /** 电视上进页时是否由该行自己申请焦点（每个页面只应有一个） */
  autoFocus?: boolean;
  titleParam?: string;
  pathParam?: string;
}

/** 电视设置页的分类瓦片数据 */
interface TvTile {
  icon: string;
  title: string;
  subtitle: string;
  route?: string;
  action?: string;
  titleParam?: string;
}

interface PlayerOption {
  value: string;
  label: string;
  description: string;
}

const PLAYER_OPTIONS: PlayerOption[] = [
  { value: 'native', label: '\u539f\u751f\u64ad\u653e\u5668', description: '\u539f\u751f ArkTS \u64ad\u653e\u5668\uff08XComponent \u786c\u89e3\uff09' },
  { value: 'external', label: '\u5916\u90e8\u64ad\u653e\u5668', description: '\u8c03\u8d77\u7cfb\u7edf\u5916\u90e8\u64ad\u653e\u5668\u6253\u5f00' }
];

/** 持久化偏好并落盘 session（session JSON 携带 preferences） */
function persistPreference(key: string, value: string): void {
  JellyfinNative.setPreference(key, JSON.stringify(value));
  SessionStore.saveSession(JellyfinNative.getSession());
}


@Component
export struct SettingsPage {

  /**
   * 当前持有遥控器焦点的控件键（`''` = 没有）。
   *
   * 与 DetailPage/PlayerPage 同一修法：原先全页共用一个 `focusedRing` 布尔，
   * 弹层里「取消」和「确认」会同时亮框、播放器单选列表整列亮框。
   */
  @State private focusKey: string = '';
  /** 当前真正持有焦点的设置行 id（由 SettingMenuRow.onRowFocus 回报，用于确认式申请） */
  @State private focusedRowId: string = '';
  @State private themeMode: string = 'dark';
  @State private accent: string = 'ocean';
  @State private message: string = '';
  @State private status: string = UiState.INITIAL;
  @State private serverVersion: string = '';
  /** 服务器名称与地址：来自活跃会话（权威来源），避免显示陈旧的持久化值 */
  @State private serverName: string = '';
  @State private serverAddress: string = '';
  @State private showLogoutConfirm: boolean = false;
  @State private showChangeServerConfirm: boolean = false;
  @State private showClearDataConfirm: boolean = false;
  @State private showPlayerPicker: boolean = false;
  @State private defaultPlayer: string = 'native';
  // 服务器用户配置开关
  @State private hidePlayedInLatest: boolean = false;
  @State private enableNextEpisodeAutoPlay: boolean = false;
  @State private rememberAudioSelections: boolean = false;
  @State private displayMissingEpisodes: boolean = false;
  /** 服务端当前值（`loadUserConfig` 里填）：用来跳过与服务器相同的写入 */
  private serverValues: Record<string, Object> = {};

  @Link themeTick: number;
  @Prop embedded: boolean = false;
  /**
   * 「设置」页签被选中时由 MainShell 自增。
   *
   * 设置页是嵌在 Tabs 里的普通组件：从子页返回、或从别的页签切回来时**不会重建**，
   * 而本页有几行是"现读本地偏好"算出来的（例如短视频模式的「已选 N 个媒体库」）——
   * 没有这个信号的话，改完偏好返回看到的还是旧数字（设备实测过）。
   */
  @Prop @Watch('onSettingsTickChanged') settingsTick: number = 0;

  /**
   * 电视上进入本页时的焦点落点 id。
   *
   * 为什么必须有：遥控器方向键从"当前焦点节点"出发，设置页是嵌在 Tabs 里的普通组件，
   * 切到本页签时焦点仍在顶部菜单栏 —— 引擎要从几百个节点里找"正下方"的第一个，
   * 而本页首屏是**不可聚焦**的用户卡与卡片标题，落点判断经常直接失败
   * （TCL 实机：在设置页反复按 DOWN，画面完全不动）。显式给一个落点最稳。
   */
  private firstFocusId(): string {
    // 电视布局是瓦片网格：落点是第一个瓦片。手机布局没有瓦片，返回行 id（仅桌面端调试用）。
    return TvMode.isTv() ? 'settings-tile-local-0'
      : (AppViewModel.getInstance().isAdmin ? 'settings-row-内容管理-0' : 'settings-display-theme');
  }

  /** 页签被切到本页（settingsTick 自增）时把光标放进内容区 */
  private onSettingsTickChanged(): void {
    this.settingsTick;
    if (!TvMode.isTv()) {
      return;
    }
    this.requestSettingsFocus(0);
  }

  /**
   * 确认式焦点申请：`requestFocus` 返回 HIT 不代表焦点真的驻留
   * （本平台已知的"假性成功"，见 TvMode.requestCardFocusOnce 的长注释）——
   * 申请后等行的 `onRowFocus` 回报，没回报就再申请一次。
   *
   * 第一轮之前先 `clearFocus()`：切换页签时焦点可能悬挂在被销毁的旧子树节点上，
   * 悬挂状态下任何显式申请都会被静默吞掉（外壳关抽屉也是同一套处理）。
   */
  private requestSettingsFocus(attempt: number): void {
    const target: string = this.firstFocusId();
    if (attempt > 3) {
      TvMode.logFocus(`设置页落焦失败(${target})，回退到外壳页签`);
      TvMode.requestFocus(this.getUIContext(), 'shell-tab-3');
      return;
    }
    TvMode.requestFocus(this.getUIContext(), target);
    // 页签切换后内容要晚一帧才完成布局，多申请两轮即可（幂等）
    setTimeout(() => {
      this.requestSettingsFocus(attempt + 1);
    }, 250);
  }
  async aboutToAppear(): Promise<void> {
    const vm: AppViewModel = AppViewModel.getInstance();
    this.themeMode = vm.themeMode;
    this.accent = vm.accent;
    const sysRaw: string = await JellyfinNative.adminGetSystemInfo();
    const sys: NativeResult = JellyfinNative.parseResult(sysRaw);
    if (sys.ok && sys.data !== null) {
      this.serverVersion = JsonUtil.getString(sys.data, 'Version', '');
      // 服务器名称取自服务端信息（会话里的 serverName 可能为空，此前该行错误地显示成地址）
      const nameFromServer: string = JsonUtil.getString(sys.data, 'ServerName', '');
      if (nameFromServer.length > 0) {
        this.serverName = nameFromServer;
      }
    }
    // 会话中的 baseUrl / serverName 是权威值（API 客户端实际使用）
    const sessionRaw: string = SessionUtil.exportSessionJson();
    const sessionObj: ESObject | null = JsonUtil.parseObject(sessionRaw);
    if (sessionObj !== null) {
      this.serverAddress = JsonUtil.getString(sessionObj, 'baseUrl', '');
      this.serverName = JsonUtil.getString(sessionObj, 'serverName', '');
    }
    const prefsRaw: string = JellyfinNative.getPreferences();
    const prefs: NativeResult = JellyfinNative.parseResult(prefsRaw);
    if (prefs.ok && prefs.data !== null) {
      this.defaultPlayer = JsonUtil.getString(prefs.data as ESObject, 'defaultPlayer', 'native');
    }
    this.loadUserConfig();
  }

  /** 读取当前用户服务器配置（含所有开关字段） */
  private async loadUserConfig(): Promise<void> {
    const raw: string = await JellyfinNative.getUserById(this.getUserId());
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok || result.data === null) {
      return;
    }
    const cfg: ESObject | null = JsonUtil.getObject(result.data, 'Configuration');
    if (cfg === null) {
      return;
    }
    // 记下"服务端当前值"：用来跳过与服务器相同的写入（见 saveUserField）
    const values: Record<string, Object> = {};
    values['HidePlayedInLatest'] = JsonUtil.getBoolean(cfg, 'HidePlayedInLatest', false);
    values['EnableNextEpisodeAutoPlay'] = JsonUtil.getBoolean(cfg, 'EnableNextEpisodeAutoPlay', false);
    values['RememberAudioSelections'] = JsonUtil.getBoolean(cfg, 'RememberAudioSelections', false);
    values['DisplayMissingEpisodes'] = JsonUtil.getBoolean(cfg, 'DisplayMissingEpisodes', false);
    this.serverValues = values;

    this.hidePlayedInLatest = values['HidePlayedInLatest'] as boolean;
    this.enableNextEpisodeAutoPlay = values['EnableNextEpisodeAutoPlay'] as boolean;
    this.rememberAudioSelections = values['RememberAudioSelections'] as boolean;
    this.displayMissingEpisodes = values['DisplayMissingEpisodes'] as boolean;
  }

  private getUserId(): string {
    const raw: string = JellyfinNative.getSession();
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (result.ok && result.data !== null) {
      return JsonUtil.getString(result.data as ESObject, 'userId',
        JsonUtil.getString(result.data as ESObject, 'UserId', ''));
    }
    return '';
  }

  /**
   * 保存单个用户配置字段。
   *
   * 传增量对象即可：原生侧负责 GET 当前配置、合并、整体提交。
   * （旧实现直接把 `{field: value}` 当完整配置 POST 到 `/Users/Configuration?userId=`，
   * 那个路由在 10.8.12 上不存在 —— userId 被当成字面量 "Configuration"，服务端直接 400，
   * 所以这些开关以前根本没能保存到服务器。）
   *
   * 两个"别白写请求"的细节：
   * - 值与服务端当前值相同就直接返回 —— `Toggle` 在**创建时**就会用它拿到的值回调一次
   *   （实测每次进设置页都会给两个"开着"的开关各触发一次 `onChange`），
   *   那不是用户操作，照发就是每次进页面白写几个 PATCH（每个还是 GET+POST）；
   * - 保存成功后把"已知的服务端值"更新掉，避免同一次会话里重复提交同一个值。
   */
  private async saveUserField(field: string, value: boolean | string | number): Promise<void> {
    const known: Object | undefined = this.serverValues[field];
    if (known !== undefined && `${known}` === `${value}`) {
      // 与服务器相同：不发请求（开关在创建时回调一次，那不是用户操作）
      return;
    }
    const patch: Record<string, Object> = {};
    patch[field] = value;
    const result: NativeResult = JellyfinNative.parseResult(
      await JellyfinNative.patchUserConfiguration(JSON.stringify(patch)));
    if (!result.ok) {
      if (result.message.length > 0) {
        this.message = result.message;
      }
      // 失败时不更新已知值，用户再点一次仍会发请求
      return;
    }
    this.serverValues[field] = value;
  }

  /** 本机设置瓦片（所有用户可见） */
  private readonly tvLocalTiles: TvTile[] = [
    { icon: 'paintpalette', title: '显示与主题', subtitle: '明暗模式、强调色', route: 'pages/settings/ThemeSettingsPage' },
    { icon: 'speaker_wave_2', title: '播放与音频', subtitle: '播放器、音轨与音量', route: 'pages/settings/AudioSettingsPage' },
    { icon: 'doc_text', title: '字幕', subtitle: '字幕语言、字号与样式', route: 'pages/settings/SubtitleSettingsPage' },
    { icon: 'gamecontroller', title: '控制', subtitle: '遥控器与播放手势', route: 'pages/settings/ControlsSettingsPage' },
    { icon: 'rectangle_stack', title: '首页', subtitle: '首页区块与推荐', route: 'pages/settings/HomeSettingsPage' },
    { icon: 'video', title: '短视频模式', subtitle: '选择进入短视频的媒体库', route: 'pages/settings/ShortVideoSettingsPage' },
  ];

  /** 服务器设置瓦片（仅管理员） */
  private readonly tvServerTiles: TvTile[] = [
    { icon: 'folder', title: '媒体库', subtitle: '路径、显示与元数据', route: 'pages/admin/LibrariesAdminPage' },
    { icon: 'person_2', title: '用户', subtitle: '账号与权限', route: 'pages/admin/UsersPage' },
    { icon: 'play_circle', title: '服务器播放', subtitle: '码率上限与转码', route: 'pages/admin/PlaybackSettingsPage' },
    { icon: 'puzzle', title: '插件', subtitle: '已安装插件', route: 'pages/admin/PluginsPage' },
    { icon: 'display', title: '控制台', subtitle: '服务器信息与操作', route: 'pages/admin/AdminHubPage' },
    { icon: 'gearshape', title: '常规', subtitle: '名称、语言与性能', route: 'pages/admin/GeneralSettingsPage' },
    { icon: 'wifi', title: '网络', subtitle: '端口、HTTPS 与代理', route: 'pages/admin/NetworkSettingsPage' },
    { icon: 'paintpalette', title: '品牌', subtitle: '启动图与自定义 CSS', route: 'pages/admin/BrandingSettingsPage' },
    { icon: 'key', title: 'API 密钥', subtitle: '第三方访问密钥', route: 'pages/admin/ApiKeysPage' },
    { icon: 'timer', title: '计划任务', subtitle: '定时任务与执行记录', route: 'pages/admin/TasksPage' },
    { icon: 'clock', title: '活动', subtitle: '服务器活动日志', route: 'pages/admin/ActivityPage' },
    { icon: 'externaldrive', title: '设备', subtitle: '已连接设备', route: 'pages/admin/DevicesPage' },
    { icon: 'doc_text', title: '日志', subtitle: '服务器日志文件', route: 'pages/admin/LogsPage' },
  ];

  /** 账号与关于瓦片 */
  private readonly tvAccountTiles: TvTile[] = [
    { icon: 'power', title: '退出登录', subtitle: '清除本机账号', action: 'logout' },
    { icon: 'arrow_2_circlepath', title: '更换服务器', subtitle: '重新连接新服务器', action: 'changeServer' },
    { icon: 'xmark_circle_fill', title: '清除本地数据', subtitle: '会话、地址与偏好', action: 'clearLocalData' },
    { icon: 'doc_text', title: '隐私政策', subtitle: '信息处理说明', route: 'pages/LegalPage', titleParam: 'privacy' },
    { icon: 'doc_text', title: '用户协议', subtitle: '使用条款与免责', route: 'pages/LegalPage', titleParam: 'terms' },
    { icon: 'info_circle', title: '版本', subtitle: JellyfinNative.getVersion(), action: 'version' },
  ];

  /** 电视瓦片网格的分组标题 */
  @Builder
  TvGroupLabel(text: string) {
    Text(text)
      .fontSize(ThemeConstants.TITLE_SECTION)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.colors().textPrimary)
      .width('100%')
      .padding({ left: TvMode.sz(4), top: TvMode.sz(10), bottom: TvMode.sz(2) })
  }

  /** 把页面瓦片数据转成组件需要的 TvTileData（解析图标） */
  private toTileData(list: TvTile[]): TvTileData[] {
    const out: TvTileData[] = [];
    for (let i = 0; i < list.length; i++) {
      const t: TvTile = list[i];
      out.push({
        icon: this.iconResource(t.icon),
        title: t.title,
        subtitle: t.subtitle,
        route: t.route,
        action: t.action,
        titleParam: t.titleParam,
      });
    }
    return out;
  }

  private onTileTapData(t: TvTileData): void {
    this.onTileTap({
      icon: '',
      title: t.title,
      subtitle: t.subtitle,
      route: t.route,
      action: t.action,
      titleParam: t.titleParam,
    });
  }

  /** 瓦片点击分发：路由 / 本页对话框 */
  private onTileTap(t: TvTile): void {
    if (t.action === 'logout') {
      this.showLogoutConfirm = true;
      return;
    }
    if (t.action === 'changeServer') {
      this.showChangeServerConfirm = true;
      return;
    }
    if (t.action === 'clearLocalData') {
      this.showClearDataConfirm = true;
      return;
    }
    if (t.action === 'version') {
      promptAction.showToast({ message: `Jellyfin 非官方客户端 ${JellyfinNative.getVersion()}`, duration: 2000 });
      return;
    }
    if (t.route !== undefined && t.route.length > 0) {
      router.pushUrl({ url: t.route, params: { titleParam: t.titleParam } });
    }
  }

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  /**
   * 「主题与显示」这一行的副标题。
   *
   * 读的是 `AppViewModel` 里的**当前**主题，而不是本页 `aboutToAppear` 时抄下来的副本 ——
   * 用副本的话，在主题页改完主题、返回设置页时这一行还显示改之前的主题（设备实测：
   * 选「浅色」返回后仍写着「深色」，只有重启应用才会对上）。`this.themeTick` 用来
   * 建立"主题变了要重算"的依赖（与 `colors()` 同一套路）。
   */
  private themeSubtitle(): string {
    this.themeTick;
    const vm: AppViewModel = AppViewModel.getInstance();
    const modeLabel: string =
      vm.themeMode === 'light' ? '\u6d45\u8272' : (vm.themeMode === 'dark' ? '\u6df1\u8272' : '\u8ddf\u968f\u7cfb\u7edf');
    const accentLabel: string =
      vm.accent === 'jade' ? '\u7fe1\u7fe0\u7eff'
        : (vm.accent === 'amber' ? '\u7425\u73c0' : (vm.accent === 'coral' ? '\u73ca\u7469' : '\u6d77\u6d0b\u84dd'));
    return `${modeLabel} \u00b7 ${accentLabel}`;
  }

  private playerLabel(): string {
    for (let i = 0; i < PLAYER_OPTIONS.length; i++) {
      if (PLAYER_OPTIONS[i].value === this.defaultPlayer) {
        return PLAYER_OPTIONS[i].label;
      }
    }
    return '\u539f\u751f\u64ad\u653e\u5668';
  }

  /**
   * 「短视频模式」这一行的副标题：直接说清"当前选了几个库"。
   *
   * 为什么读偏好而不是用 @State：这一行只是入口，勾选发生在子页里。
   * 但**只靠"每次渲染现读"是不够的** —— 从子页返回时本页并不会重建（页面还在路由栈里），
   * 于是副标题会一直显示进子页之前的旧数字（设备实测：取消勾选一个库、返回后仍显示「已选 2 个」）。
   * 所以这里再叠一个 `prefTick`：`onPageShow` 时自增，让这一行跟着重算。
   */
  private shortVideoSubtitle(): string {
    this.settingsTick;
    const count: number = ShortVideoPrefs.loadLibraryIds().length;
    if (count === 0) {
      return '选择进入短视频模式的媒体库（当前未设置）';
    }
    return `已选 ${count} 个媒体库，「视频」页按随机顺序连播`;
  }

  private selectDefaultPlayer(value: string): void {
    this.defaultPlayer = value;
    persistPreference('defaultPlayer', value);
    this.message = `\u9ed8\u8ba4\u64ad\u653e\u5668\u5df2\u8bbe\u7f6e\u4e3a${this.playerLabel()}`;
    this.closeDialog();
  }

  /**
   * 关闭本页对话框并把焦点还给打开它的设置行。
   *
   * 对话框由 `if` 渲染，关闭时焦点所在的节点直接卸载 —— 不补一次申请，
   * 遥控器就停在"没有焦点的页面"上（方向键与确定键全无响应）。
   * 落点用 `focusedRowId`（最后真正持焦的设置行，`onBlur` 不清它）。
   */
  private closeDialog(): void {
    this.showClearDataConfirm = false;
    this.showLogoutConfirm = false;
    this.showChangeServerConfirm = false;
    this.showPlayerPicker = false;
    TvMode.requestFocusActivateRetry(this.getUIContext(), this.focusedRowId);
  }

  private async onLogout(): Promise<void> {
    this.showLogoutConfirm = false;
    this.status = UiState.LOADING;
    JellyfinNative.logout();
    await SessionStore.clearSession();
    AppViewModel.getInstance().resetAuth();
    this.status = UiState.SUCCESS;
    router.replaceUrl({ url: 'pages/LoginPage' });
  }

  private async onChangeServer(): Promise<void> {
    this.showChangeServerConfirm = false;
    JellyfinNative.logout();
    await SessionStore.clearSession();
    AppViewModel.getInstance().resetAuth();
    router.replaceUrl({ url: 'pages/ServerPage' });
  }

  /** emoji 输入 → 系统符号资源；全部名称已在本机 SDK sysResource 核验 */
  private iconResource(name: string): Resource {
    if (name === 'externaldrive') {
      return $r('sys.symbol.externaldrive');
    }
    if (name === 'clock') {
      return $r('sys.symbol.clock');
    }
    if (name === 'folder') {
      return $r('sys.symbol.folder');
    }
    if (name === 'display') {
      return $r('sys.symbol.display');
    }
    if (name === 'timer') {
      return $r('sys.symbol.timer');
    }
    if (name === 'paintpalette') {
      return $r('sys.symbol.paintpalette');
    }
    if (name === 'person_2') {
      return $r('sys.symbol.person_2');
    }
    if (name === 'play_circle') {
      return $r('sys.symbol.play_circle');
    }
    if (name === 'gearshape') {
      return $r('sys.symbol.gearshape');
    }
    if (name === 'wifi') {
      return $r('sys.symbol.wifi');
    }
    if (name === 'puzzle') {
      return $r('sys.symbol.puzzle');
    }
    if (name === 'key') {
      return $r('sys.symbol.key');
    }
    if (name === 'doc_text') {
      return $r('sys.symbol.doc_text');
    }
    if (name === 'message') {
      return $r('sys.symbol.message');
    }
    if (name === 'gamecontroller') {
      return $r('sys.symbol.gamecontroller');
    }
    if (name === 'video') {
      return $r('sys.symbol.video');
    }
    if (name === 'info_circle') {
      return $r('sys.symbol.info_circle');
    }
    if (name === 'list_bullet') {
      return $r('sys.symbol.list_bullet');
    }
    if (name === 'speaker_wave_2') {
      return $r('sys.symbol.speaker_wave_2');
    }
    if (name === 'rectangle_stack') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.square_grid_2x2');
  }

  /** M3 AlertDialog 语义：标题 + 正文 + 右对齐动作（取消文本按钮 / 确认实心按钮） */
  @Builder
  ConfirmDialog(title: string, body: string, confirmLabel: string,
    onConfirm: () => void, onCancel: () => void) {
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
          Button(cancelLabel())
            .height(40)
            .padding({ left: 12, right: 12 })
            .backgroundColor(Color.Transparent)
            .fontColor(this.colors().brandPrimary)
            // 可聚焦：弹层打开后遥控器必须能选到「取消 / 确认」
            .focusable(true)
            .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清）
      .border({
        width: this.focusKey === 'settings-confirm-cancel' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'settings-confirm-cancel'
          ? this.colors().brandPrimary : Color.Transparent,
        radius: 8
      })
      .onFocus(() => {
        this.focusKey = 'settings-confirm-cancel';
      })
      .onBlur(() => {
        if (this.focusKey === 'settings-confirm-cancel') {
          this.focusKey = '';
        }
      })
            .onClick(() => {
              onCancel();
            })
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => { onCancel(); })) {
                event.stopPropagation();
              }
            })
          Button(confirmLabel)
            .id('settings-confirm')
            .height(40)
            .padding({ left: 16, right: 16 })
            .backgroundColor(this.colors().brandPrimary)
            .fontColor(this.colors().onBrand)
            .focusable(true)
            .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清）
      .border({
        width: this.focusKey === 'settings-confirm' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'settings-confirm'
          ? this.colors().textPrimary : Color.Transparent,
        radius: 8
      })
      .onFocus(() => {
        this.focusKey = 'settings-confirm';
      })
      .onBlur(() => {
        if (this.focusKey === 'settings-confirm') {
          this.focusKey = '';
        }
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
        // 阻断点击冒泡到遮罩层，避免误关闭
      })
      // 弹层是条件渲染的：出现时把光标放到确认按钮，否则方向键仍在背后的页面上乱走
      .onAppear(() => {
        TvMode.requestFocus(this.getUIContext(), 'settings-confirm');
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
      onCancel();
    })
  }

  /** M3 SimpleDialog 语义：标题 + 单选列表（radio 圆点 + 名称 + 描述） */
  @Builder
  PlayerPickerDialog(onCancel: () => void) {
    Column() {
      Column({ space: 12 }) {
        Text('\u9009\u62e9\u9ed8\u8ba4\u64ad\u653e\u5668')
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .width('100%')
        ForEach(PLAYER_OPTIONS, (player: PlayerOption) => {
          // 根用 `Button`：容器 `.focusable(true)` 在本平台登记不进焦点树
          Button({ type: ButtonType.Normal, stateEffect: false }) {
            Row({ space: 16 }) {
              Stack({ alignContent: Alignment.Center }) {
                Circle()
                  .width(20)
                  .height(20)
                  .fill(Color.Transparent)
                  .stroke(this.defaultPlayer === player.value ? this.colors().brandPrimary : this.colors().textSecondary)
                  .strokeWidth(2)
                if (this.defaultPlayer === player.value) {
                  Circle()
                    .width(10)
                    .height(10)
                    .fill(this.colors().brandPrimary)
                }
              }
              .width(40)
              .height(40)
              Column({ space: 2 }) {
                Text(player.label)
                  .fontSize(ThemeConstants.BODY_MEDIUM)
                  .fontColor(this.colors().textPrimary)
                Text(player.description)
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.colors().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
          .backgroundColor(Color.Transparent)
          // 可聚焦：默认播放器是单选列表，遥控器要能切换
          .id(`player-option-${player.value}`)
          .focusable(true)
          .stateStyles({
          })
          // 焦点环显式驱动（stateStyles.focused 本平台只加不清），键按选项区分
          .border({
            width: this.focusKey === `player-option-${player.value}` ? TvMode.focusRingWidth() : 0,
            color: this.focusKey === `player-option-${player.value}`
              ? this.colors().brandPrimary : Color.Transparent,
            radius: 8
          })
          .onFocus(() => {
            this.focusKey = `player-option-${player.value}`;
          })
          .onBlur(() => {
            if (this.focusKey === `player-option-${player.value}`) {
              this.focusKey = '';
            }
          })
          .onClick(() => {
            this.selectDefaultPlayer(player.value);
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.selectDefaultPlayer(player.value);
            })) {
              event.stopPropagation();
            }
          })
        }, (player: PlayerOption) => player.value)
      }
      .padding(24)
      .backgroundColor(this.colors().cardBackground)
      .borderRadius(28)
      .width('80%')
      .onClick(() => {
        // 阻断点击冒泡到遮罩层
      })
      // 弹层出现时聚焦当前选中的播放器（条件渲染后原焦点节点已不存在）
      .onAppear(() => {
        TvMode.requestFocus(this.getUIContext(), `player-option-${this.defaultPlayer}`);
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
      onCancel();
    })
  }

  /** Flutter 用户信息卡：52 圆头像 + 22 Medium 首字母 + 16 名称 + 12 副标题 */
  @Builder
  UserCard() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        Circle()
          .width(TvMode.sz(52))
          .height(TvMode.sz(52))
          .fill(this.colors().surfacePressed)
        Text(AppViewModel.getInstance().userName.length > 0 ?
          AppViewModel.getInstance().userName.substring(0, 1).toUpperCase() : '?')
          .fontSize(ThemeConstants.TITLE_XLARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
      }
      Column({ space: 4 }) {
        Text(AppViewModel.getInstance().userName.length > 0 ?
          AppViewModel.getInstance().userName : '\u672a\u767b\u5f55')
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(AppViewModel.getInstance().serverUrl.length > 0 ?
          AppViewModel.getInstance().serverUrl + (AppViewModel.getInstance().isAdmin ? ' \u00b7 \u7ba1\u7406\u5458' : '')
          : '\u672a\u77e5\u670d\u52a1\u5668')
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(16)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(12)
    .margin({ top: 16, bottom: 8 })
    .alignItems(VerticalAlign.Center)
  }

  /** 信息行 —— 对齐参考项目 `SettingCell` 的 valueText 分支（label 16fp 主色、值 14fp 次级） */
  @Builder
  InfoTile(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .layoutWeight(1)
      Text(value)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontColor(this.colors().textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .padding(ThemeConstants.PAGE_PADDING)
  }

  /** 清除全部本地数据并回到服务器配置页（上架合规入口） */
  private async clearLocalData(): Promise<void> {
    this.showClearDataConfirm = false;
    await SessionStore.clearAll();
    // 图片缓存里是上次账号的媒体缩略图（可反推观看内容），同样属于本机用户数据，
    // 必须一并清除；否则“清除全部本地数据”后磁盘上仍留着可读的封面。
    JellyfinNative.clearImageCache();
    // 同时清掉内存中的会话与服务器地址，避免刚清除后界面仍显示上一次的配置
    AppViewModel.getInstance().resetAuth();
    AppViewModel.getInstance().setServer('');
    router.replaceUrl({ url: 'pages/ServerPage' });
  }

  private serverNameText(): string {
    // 优先用 configureServer 返回的权威名称，其次会话 JSON，最后才回落到地址
    const fromVm: string = AppViewModel.getInstance().serverName;
    if (fromVm.length > 0) {
      return fromVm;
    }
    if (this.serverName.length > 0) {
      return this.serverName;
    }
    return AppViewModel.getInstance().serverUrl.length > 0 ? AppViewModel.getInstance().serverUrl : '未知';
  }

  private serverAddressText(): string {
    if (this.serverAddress.length > 0) {
      return this.serverAddress;
    }
    return AppViewModel.getInstance().serverUrl.length > 0 ? AppViewModel.getInstance().serverUrl : '未配置';
  }

  private onSectionItemTap(child: SettingsItem): void {
    const route: string = child.route === undefined ? '' : child.route;
    const action: string = child.action === undefined ? '' : child.action;
    if (action === 'logout') {
      this.showLogoutConfirm = true;
    } else if (action === 'changeServer') {
      this.showChangeServerConfirm = true;
    } else if (action === 'defaultPlayer') {
      this.showPlayerPicker = true;
    } else if (action === 'clearLocalData') {
      this.showClearDataConfirm = true;
    } else if (route.length > 0) {
      const titleParam: string = child.titleParam === undefined ? '' : child.titleParam;
      const pathParam: string = child.pathParam === undefined ? '' : child.pathParam;
      if (titleParam.length > 0 || pathParam.length > 0) {
        router.pushUrl({
          url: route,
          params: { title: titleParam, path: pathParam }
        });
      } else {
        router.pushUrl({ url: route });
      }
    } else {
      this.message = '\u8be5\u8bbe\u7f6e\u5c06\u5728\u540e\u7eed\u7248\u672c\u63d0\u4f9b';
    }
  }

  /**
   * 设置分组卡片 —— 对齐参考项目：头部「图标 + 标题 16fp Medium」，
   * 组内行为 `SettingCell` 风格、条目间一律 **0.5vp `divider`**（参考项目全站只有这一种分隔线）。
   */
  @Builder
  SectionCard(title: string, icon: string, children: SettingsItem[]) {
    Column() {
      Row({ space: 8 }) {
        SymbolGlyph(this.iconResource(icon))
          .fontSize(ThemeConstants.ICON_MEDIUM)
          .fontColor([this.colors().brandPrimary])
        Text(title)
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .layoutWeight(1)
      }
      .width('100%')
      .padding({
        left: ThemeConstants.PAGE_PADDING,
        right: ThemeConstants.PAGE_PADDING,
        top: 14,
        bottom: 10
      })
      ForEach(children, (child: SettingsItem, index: number) => {
        if (index > 0) {
          Divider()
            .color(this.colors().divider)
            .strokeWidth(0.5)
        }
        if (child.info === true) {
          this.InfoTile(child.title, child.subtitle)
        } else {
          // 必须是**独立组件**而不是 @Builder：@Builder 节点与可聚焦容器都不登记焦点，
          // 用 @Builder 的 Row 渲染时电视遥控器进不了设置页（见 SettingMenuRow 文件头）
          SettingMenuRow({
            icon: this.iconResource(child.icon),
            title: child.title,
            subtitle: child.subtitle,
            controlId: `settings-row-${title}-${index}`,
            autoFocus: child.autoFocus === true,
            onRowFocus: (id: string) => {
              this.focusedRowId = id;
            },
            onTap: () => {
              this.onSectionItemTap(child);
            }
          })
        }
      }, (_child: SettingsItem, index: number) => `${title}_${index}`)
    }
    .width('100%')
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    .clip(true)
    .margin({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      bottom: ThemeConstants.CARD_STACK_SPACE
    })
  }

  /**
   * 开关行**不再**用 `@Builder` 包一层，直接在 `build()` 里用 `SettingCell`（`@Component`）。
   *
   * 原因：`@Builder` 的按值参数不会随状态刷新。用户点开关 → 状态改掉 → 页面重建时
   * 组件又被塞回**旧值**，开关被"弹回去"，并且还会再回调一次旧值 ——
   * 设备实测点「自动播放下一集」（原本开）时回调拿到 `true`，于是又把 `true` 写回服务器，
   * 表现就是"点了没反应"（probe 日志：`saveUserField EnableNextEpisodeAutoPlay=true`）。
   * 其它设置页（网络 / 转码 / 品牌 / 音频…）一直是直接放 `SettingCell`，都是好的。
   */

  build() {
    Stack() {
      if (TvMode.isTv()) {
        Column() {
          // 压栈形态（电视入口）需要自己的页头：返回键 + 标题。
          // **必须保留 autoFocusBack**：本平台实测，整页没有任何焦点锚点时
          // 显式 requestFocus 会全部落空、方向键也完全无响应；先让返回键拿到焦点，
          // 引擎才有"当前焦点"可以据此向下走到瓦片（媒体库等压栈页正是这个形态）。
          if (!this.embedded) {
            PageHeader({
              title: $r('app.string.settings_title'),
              onBack: () => {
                router.back();
              }
            })
          }
        Scroll() {
        Column({ space: TvMode.sz(16) }) {
          SettingsTileGroup({
            tiles: this.toTileData(this.tvLocalTiles),
            idPrefix: 'settings-local',
            focusFirst: true,
            onSelect: (t: TvTileData) => {
              this.onTileTapData(t);
            }
          })

          if (AppViewModel.getInstance().isAdmin) {
            SettingsTileGroup({
              tiles: this.toTileData(this.tvServerTiles),
              idPrefix: 'settings-server',
              groupTitle: '服务器',
              onSelect: (t: TvTileData) => {
                this.onTileTapData(t);
              }
            })
          }

          SettingsTileGroup({
            tiles: this.toTileData(this.tvAccountTiles),
            idPrefix: 'settings-account',
            groupTitle: '账号与关于',
            onSelect: (t: TvTileData) => {
              this.onTileTapData(t);
            }
          })
        }
        .width('100%')
        .padding({
          left: ThemeConstants.PAGE_PADDING,
          right: ThemeConstants.PAGE_PADDING,
          top: TvMode.sz(8),
          bottom: TvMode.sz(16)
        })
        .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        }
        .width('100%')
        .height('100%')
      } else {
      Scroll() {
        Column() {
          if (!this.embedded) {
            PageHeader({
              title: $r('app.string.settings_title'),
              onBack: () => {
                router.back();
              }
            })
          } else if (!TvMode.isTv()) {
            // M3 AppBar 语义：56 高，titleLarge(22) 左对齐
            // **电视上不画**：外壳顶部菜单栏已经把「设置」作为选中页签高亮显示，
            // 再来一行同名标题既重复又白吃 84vp（1080p 下正好是一行设置的高度）。
            // 手机端没有顶部菜单栏，仍需这行标题提供页面上下文。
            Text($r('app.string.settings_title'))
              .fontSize(ThemeConstants.TITLE_XLARGE)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().textPrimary)
              .width('100%')
              .height(TvMode.sz(56))
              .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
              .backgroundColor(this.colors().cardBackground)
          }

          this.UserCard()

          /*
           * 服务器管理：仅向管理员显示，避免普通用户进入服务器管理页面。
           *
           * 以前 13 条入口塞在一张卡里，从上往下要滑很久才找得到想改的那一项；
           * 按「内容 / 服务器 / 运行状态」拆成三张卡后，每张都在一屏内可读完。
           */
          if (AppViewModel.getInstance().isAdmin) {
            this.SectionCard('内容管理', 'folder', [
            { icon: 'folder', title: '媒体库', subtitle: '媒体库管理、显示、元数据与 NFO 设置', route: 'pages/admin/LibrariesAdminPage', autoFocus: true },
            { icon: 'person_2', title: '用户', subtitle: '添加和管理服务器用户', route: 'pages/admin/UsersPage' },
            { icon: 'play_circle', title: '播放', subtitle: '服务器级播放：远程码率上限与相关设置入口', route: 'pages/admin/PlaybackSettingsPage' },
            { icon: 'puzzle', title: '插件', subtitle: '已安装的服务器插件', route: 'pages/admin/PluginsPage' },
            ])
            this.SectionCard('服务器设置', 'gearshape', [
            { icon: 'display', title: '控制台', subtitle: '服务器信息、数据统计与操作', route: 'pages/admin/AdminHubPage' },
            { icon: 'gearshape', title: '常规', subtitle: '服务器名称、语言、路径与性能限制', route: 'pages/admin/GeneralSettingsPage' },
            { icon: 'wifi', title: '网络', subtitle: '远程访问、端口、HTTPS、局域网与代理', route: 'pages/admin/NetworkSettingsPage' },
            { icon: 'paintpalette', title: '品牌', subtitle: '启动画面、登录免责声明与自定义 CSS', route: 'pages/admin/BrandingSettingsPage' },
            { icon: 'key', title: 'API 密钥', subtitle: '管理 API 访问密钥', route: 'pages/admin/ApiKeysPage' },
            ])
            this.SectionCard('运行状态', 'timer', [
            { icon: 'timer', title: '计划任务', subtitle: '查看并管理服务器计划任务', route: 'pages/admin/TasksPage' },
            { icon: 'clock', title: '活动', subtitle: '查看服务器活动日志', route: 'pages/admin/ActivityPage' },
            { icon: 'externaldrive', title: '设备', subtitle: '管理连接到服务器的设备', route: 'pages/admin/DevicesPage' },
            { icon: 'doc_text', title: '日志', subtitle: '服务器日志文件', route: 'pages/admin/LogsPage' },
            ])
          }

          /*
           * 界面语言：本应用目前只有中文界面，这里如实说明，而不是摆一个点了没用的选择器。
           * （原来还有一行「时区：自动」，但应用并不消费时区设置、日期都按设备本地格式化，
           *   留着只会让人以为可以配，所以去掉。）
           */
          this.SectionCard('界面', 'message', [
            { icon: '', title: '界面语言', subtitle: '简体中文（本应用目前只提供中文界面）', info: true },
          ])

          /*
           * 显示 / 播放 / 服务器这三张卡的副标题是**算出来的**（`themeSubtitle()` /
           * `playerLabel()` / `shortVideoSubtitle()` / 服务器信息），所以这里不把行丢进
           * `this.SectionCard(标题, 图标, 行数组)` 那种按值 `@Builder` 里 ——
           * 按值参数不会随状态刷新，行会"冻"在第一次渲染的值上（设备实测：
           * 短视频模式取消勾选一个库、返回设置页后仍显示「已选 2 个媒体库」；
           * 切页签也不会变）。改成用 `SectionCard` 组件 + 行内 `SettingCell`，
           * 内容由组件在渲染时回调，值自然是最新的。
           */
          Column() {
            SectionCard({ title: '显示', icon: $r('sys.symbol.display'), showHeaderIcon: true }) {
              SettingCell({
                // 非管理员的第一个可聚焦行：电视上进页时把光标放这里（管理员落在「内容管理」首行）
                controlId: 'settings-display-theme',
                title: '\u4e3b\u9898\u4e0e\u663e\u793a',
                subtitle: this.themeSubtitle(),
                showIcon: true,
                icon: $r('sys.symbol.paintpalette'),
                showChevron: true,
                onTap: () => {
                  router.pushUrl({ url: 'pages/settings/ThemeSettingsPage' });
                }
              })
            }
            Column() {
              SettingCell({
                title: '\u9690\u85cf\u5df2\u64ad\u653e\u7684\u6700\u65b0\u9879',
                subtitle: '\u5728\u201c\u6700\u65b0\u6dfb\u52a0\u201d\u4e2d\u9690\u85cf\u5df2\u770b\u5b8c\u7684\u5185\u5bb9',
                showToggle: true,
                toggleOn: this.hidePlayedInLatest,
                onToggle: (v: boolean) => {
                  this.hidePlayedInLatest = v;
                  this.saveUserField('HidePlayedInLatest', v);
                }
              })
            }
            .width('100%')
            .backgroundColor(this.colors().cardBackground)
            .borderRadius(ThemeConstants.CARD_RADIUS)
            .clip(true)
            .margin({ left: 16, right: 16, bottom: 8 })
          }

          // 字幕
          this.SectionCard('\u5b57\u5e55', 'doc_text', [
            { icon: 'doc_text', title: '\u5b57\u5e55\u504f\u597d', subtitle: '\u5b57\u5e55\u6a21\u5f0f\u3001\u8bb0\u4f4f\u5b57\u5e55\u9009\u62e9\u4e0e\u5b57\u5e55\u5916\u89c2',
              route: 'pages/settings/SubtitleSettingsPage' },
          ])

          // 操控
          this.SectionCard('\u64cd\u63a7', 'gamecontroller', [
            { icon: 'gamecontroller', title: '\u64cd\u63a7\u504f\u597d', subtitle: '\u6e38\u620f\u624b\u67c4\u4e0e\u5e73\u6ed1\u6eda\u52a8\u63a7\u5236',
              route: 'pages/settings/ControlsSettingsPage' },
          ])

          // 首页与音频：账号级偏好（UserConfiguration），与"服务器管理"分开
          this.SectionCard('\u9996\u9875\u4e0e\u97f3\u9891', 'rectangle_stack', [
            { icon: 'list_bullet', title: '首页与媒体库', subtitle: '媒体库顺序、首页隐藏与合并显示',
              route: 'pages/settings/HomeSettingsPage' },
            { icon: 'speaker_wave_2', title: '音频', subtitle: '优先音轨语言、默认音轨与记住音频选择',
              route: 'pages/settings/AudioSettingsPage' },
          ])

          // 播放（含服务器开关）
          Column() {
            SectionCard({ title: '\u64ad\u653e', icon: $r('sys.symbol.play_circle'),
              showHeaderIcon: true }) {
              SettingCell({
                title: '\u9ed8\u8ba4\u64ad\u653e\u5668',
                subtitle: `\u65b0\u6253\u5f00\u7684\u5a92\u4f53\u5c06\u4f7f\u7528${this.playerLabel()}`,
                showIcon: true,
                icon: $r('sys.symbol.video'),
                showChevron: true,
                onTap: () => {
                  this.showPlayerPicker = true;
                }
              })
              Divider().color(this.colors().divider).strokeWidth(0.5)
              // 短视频模式：选择哪些媒体库进入「视频」页的短视频流（承载页见 pages/ShortVideoPage）
              SettingCell({
                title: '短视频模式',
                subtitle: this.shortVideoSubtitle(),
                showIcon: true,
                icon: $r('sys.symbol.play_circle'),
                showChevron: true,
                onTap: () => {
                  router.pushUrl({ url: 'pages/settings/ShortVideoSettingsPage' });
                }
              })
            }
            Column() {
              SettingCell({
                title: '\u81ea\u52a8\u64ad\u653e\u4e0b\u4e00\u96c6',
                subtitle: '\u64ad\u653e\u5b8c\u4e00\u96c6\u540e\u81ea\u52a8\u64ad\u653e\u4e0b\u4e00\u96c6',
                showToggle: true,
                toggleOn: this.enableNextEpisodeAutoPlay,
                onToggle: (v: boolean) => {
                  this.enableNextEpisodeAutoPlay = v;
                  this.saveUserField('EnableNextEpisodeAutoPlay', v);
                }
              })
            }
            .width('100%')
            .backgroundColor(this.colors().cardBackground)
            .borderRadius(ThemeConstants.CARD_RADIUS)
            .clip(true)
            .margin({ left: 16, right: 16, bottom: 8 })
          }

          // 我的媒体（含服务器开关）
          Column() {
            this.SectionCard('\u6211\u7684\u5a92\u4f53', 'video', [
              { icon: 'video', title: '\u663e\u793a\u7f3a\u5931\u7684\u5267\u96c6', subtitle: '\u5728\u5267\u96c6\u5217\u8868\u4e2d\u663e\u793a\u5c1a\u672a\u83b7\u53d6\u7684\u5267\u96c6' },
            ])
            Column() {
              SettingCell({
                title: '\u663e\u793a\u7f3a\u5931\u7684\u5267\u96c6',
                subtitle: '\u5728\u5267\u96c6\u5217\u8868\u4e2d\u663e\u793a\u5c1a\u672a\u83b7\u53d6\u7684\u5267\u96c6',
                showToggle: true,
                toggleOn: this.displayMissingEpisodes,
                onToggle: (v: boolean) => {
                  this.displayMissingEpisodes = v;
                  this.saveUserField('DisplayMissingEpisodes', v);
                }
              })
            }
            .width('100%')
            .backgroundColor(this.colors().cardBackground)
            .borderRadius(ThemeConstants.CARD_RADIUS)
            .clip(true)
            .margin({ left: 16, right: 16, bottom: 8 })
          }

          // 服务器（Flutter：名称 InfoTile + 地址 + 版本）
          SectionCard({ title: '\u670d\u52a1\u5668', icon: $r('sys.symbol.externaldrive'),
            showHeaderIcon: true }) {
            // 名称行原来错误地显示了地址；地址行改用会话权威值（原为可能陈旧的 VM 值）
            SettingCell({ title: '\u670d\u52a1\u5668\u540d\u79f0', valueText: this.serverNameText() })
            Divider().color(this.colors().divider).strokeWidth(0.5)
            SettingCell({ title: '\u670d\u52a1\u5668\u5730\u5740', valueText: this.serverAddressText() })
            Divider().color(this.colors().divider).strokeWidth(0.5)
            // 取不到版本时显示"未知"（原来永远停在"加载中..."）
            SettingCell({ title: '\u670d\u52a1\u5668\u7248\u672c',
              valueText: this.serverVersion.length > 0 ? this.serverVersion : '\u672a\u77e5' })
          }

          // 账号
          this.SectionCard('\u8d26\u53f7', 'person_2', [
            { icon: 'power', title: '\u9000\u51fa\u767b\u5f55', subtitle: '\u6e05\u9664\u672c\u5730\u8d26\u53f7\u4fe1\u606f\uff0c\u4fdd\u7559\u670d\u52a1\u5668\u5730\u5740', action: 'logout' },
            { icon: 'arrow_2_circlepath', title: '\u66f4\u6362\u670d\u52a1\u5668', subtitle: '\u6e05\u9664\u5168\u90e8\u914d\u7f6e\u5e76\u91cd\u65b0\u8fde\u63a5', action: 'changeServer' },
            // 上架合规：提供明确的"清除全部本地数据"入口（会话、服务器地址、偏好、隐私同意记录）
            { icon: 'trash', title: '\u6e05\u9664\u5168\u90e8\u672c\u5730\u6570\u636e', subtitle: '\u5220\u9664\u672c\u673a\u4f1a\u8bdd\u3001\u670d\u52a1\u5668\u5730\u5740\u4e0e\u504f\u597d\uff08\u4e0d\u5f71\u54cd\u670d\u52a1\u5668\u4e0a\u7684\u6570\u636e\uff09', action: 'clearLocalData' },
          ])

          // 关于
          this.SectionCard('\u5173\u4e8e', 'info_circle', [
            { icon: 'doc_text', title: '\u9690\u79c1\u653f\u7b56', subtitle: '\u6211\u4eec\u5982\u4f55\u5904\u7406\u4e0e\u4fdd\u62a4\u4f60\u7684\u4fe1\u606f', route: 'pages/LegalPage', titleParam: 'privacy' },
            { icon: 'doc_text', title: '\u7528\u6237\u534f\u8bae', subtitle: '\u4f7f\u7528\u672c\u5e94\u7528\u7684\u6761\u6b3e\u4e0e\u514d\u8d23\u8bf4\u660e', route: 'pages/LegalPage', titleParam: 'terms' },
            { icon: '', title: '\u5ba2\u6237\u7aef', subtitle: 'Jellyfin \u975e\u5b98\u65b9\u7b2c\u4e09\u65b9\u5ba2\u6237\u7aef', info: true },
            { icon: '', title: '\u7248\u672c', subtitle: JellyfinNative.getVersion(), info: true },
            { icon: '', title: '\u6784\u5efa\u73af\u5883', subtitle: 'Native ArkTS 5.1.0(18)', info: true },
          ])
        }
        .width('100%')
        .constraintSize({ maxWidth: ThemeConstants.SETTINGS_MAX_WIDTH })
        .padding({ bottom: 32 })
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      // 首次装载（冷启动直接停在「设置」页签）时同样给一个落点
      .onAppear(() => {
        if (TvMode.isTv()) {
          this.requestSettingsFocus(0);
        }
      })

      }

      if (this.showClearDataConfirm) {
        this.ConfirmDialog('\u6e05\u9664\u5168\u90e8\u672c\u5730\u6570\u636e',
          '\u5c06\u5220\u9664\u672c\u673a\u4fdd\u5b58\u7684\u4f1a\u8bdd\u3001\u670d\u52a1\u5668\u5730\u5740\u3001\u504f\u597d\u4e0e\u9690\u79c1\u540c\u610f\u8bb0\u5f55\uff0c\u670d\u52a1\u5668\u4e0a\u7684\u6570\u636e\u4e0d\u53d7\u5f71\u54cd\u3002\u786e\u5b9a\u7ee7\u7eed\uff1f',
          '\u6e05\u9664', () => {
            this.clearLocalData();
          }, () => {
            this.closeDialog();
          });
      }
      if (this.showLogoutConfirm) {
        this.ConfirmDialog('\u9000\u51fa\u767b\u5f55', '\u786e\u5b9a\u8981\u9000\u51fa\u5f53\u524d\u8d26\u53f7\u5417\uff1f', '\u9000\u51fa', () => {
          this.onLogout();
        }, () => {
          this.closeDialog();
        })
      }

      if (this.showChangeServerConfirm) {
        this.ConfirmDialog('\u66f4\u6362\u670d\u52a1\u5668',
          '\u5c06\u6e05\u9664\u5f53\u524d\u670d\u52a1\u5668\u914d\u7f6e\u5e76\u8fd4\u56de\u8fde\u63a5\u9875\u9762\uff0c\u786e\u5b9a\u7ee7\u7eed\u5417\uff1f',
          '\u6e05\u9664', () => {
            this.onChangeServer();
          }, () => {
            this.closeDialog();
          })
      }

      if (this.showPlayerPicker) {
        this.PlayerPickerDialog(() => {
          this.closeDialog();
        })
      }

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().success)
          .width('80%')
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor(this.colors().cardBackground)
          .borderRadius(8)
          .position({ x: '10%', y: 56 })
          .onClick(() => {
            this.message = '';
          })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
  }
}

/** 取消按钮文案由资源提供，避免遗漏本地化 */
function cancelLabel(): string {
  return '\u53d6\u6d88';
}
