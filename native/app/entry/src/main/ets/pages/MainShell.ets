import router from '@ohos.router';
import window from '@ohos.window';
import promptAction from '@ohos.promptAction';
import common from '@ohos.app.ability.common';
import { WindowFullscreen, FullscreenResult } from '../common/WindowFullscreen';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { MusicPlayback, MusicPlaybackState } from '../common/MusicPlayback';
import { AppIconButton } from '../components/AppIconButton';
import { ShellTab } from '../components/ShellTab';
import { ShellDrawerItem } from '../components/ShellDrawerItem';
import { AppTopBar } from '../components/AppTopBar';
import { JellyfinImage } from '../components/JellyfinImage';
import { HomePage } from './HomePage';
import { ShortVideoPage } from './ShortVideoPage';
import { SettingsPage } from './SettingsPage';
import { MusicPage } from './MusicPage';

/**
 * 应用外壳 —— 按 mybooks_ohos 的 MainTabs 重构。
 *
 * 视觉规格（参考项目逐项对齐）：
 * - 顶栏 56vp，`card_background` 底色，标题 20fp/Medium/`text_primary`，底部 0.5vp 分隔线；
 * - 底部标签栏 56vp，`card_background`，选中 `brand_primary`、未选中 `text_secondary`；
 *   图标 22fp + 文字 10fp，**不再用下划线指示器**（参考项目只用颜色区分）；
 * - 图标全部用 `SymbolGlyph` 系统符号，不再用 `☰ / △ / ×` 之类文本字符；
 * - 抽屉行 52vp、标题 16fp，按下态 `surface_pressed`，分隔线 0.5vp，遮罩用 `scrimHeavy` 令牌。
 */
/** 「视频」页在底部页签中的下标（与 ShortVideoPage.kVideoTabIndex 对应） */
const kVideoTabIndex: number = 1;
/** 「音乐」页在底部页签中的下标：媒体库 / 视频 / 音乐 / 设置 —— 三个"内容"页签相邻，设置收尾 */
const kMusicTabIndex: number = 2;
/** 「设置」页在底部页签中的下标 */
const kSettingsTabIndex: number = 3;
/**
 * 挖孔（刘海/胶囊）避让高度的 `AppStorage` 键。
 *
 * 外壳把 `WindowFullscreen.insets(win, false).top` 写进来，`AppTopBar` / `PageHeader`
 * 用 `@StorageProp` 读它做顶部内缩 —— 沉浸式下系统不再替应用避让，这一步必须自己做。
 */
const kTopInsetKey: string = 'shellTopInsetVp';

@Entry
@Component
struct MainShell {
  @State private shellTabIndex: number = 0;
  /**
   * 当前获得焦点的页签下标（-1 表示页签行没有焦点）。
   *
   * 为什么不用 `stateStyles.focused`：ArkUI-X 的 Android 适配层上它**只加不清** ——
   * 实测媒体库栅格里会同时亮起三四张卡的描边，页签行同理（两个页签同时带框）。
   * 焦点环改由 `onFocus`/`onBlur` 驱动一个显式状态位，什么时候画、什么时候擦都可控。
   */
  @State private focusedTabIndex: number = -1;
  @State private themeTick: number = 0;
  @State private drawerOpen: boolean = false;
  /**
   * 「视频」页的重读信号：每次切到该页签就自增。
   *
   * 为什么需要它：`ShortVideoPage` 是嵌在 Tabs 里的普通组件，从「短视频模式」设置页
   * 返回时**不会重建**（`aboutToAppear` 不再触发），于是用户刚勾完媒体库、
   * 回到「视频」页却仍是空态 —— 必须由一个外部信号告诉它"配置可能变了"。
   */
  @State private videoTabTick: number = 0;
  /**
   * 「设置」页的重读信号：每次切到该页签就自增。
   *
   * 同样的道理：设置页里有些行是"现读本地偏好"算出来的（例如短视频模式的「已选 N 个媒体库」），
   * 而设置页是从子页返回时**不会重建**的嵌入式组件 —— 不给信号的话，
   * 用户刚在子页改完、返回设置页看到的还是旧数字（设备实测：取消勾选一个库后仍显示「已选 2 个」）。
   */
  @State private settingsTabTick: number = 0;
  /** 窗口实例：铺满整屏（全部页签）与沉浸式全屏（「视频」页）都依赖它 */
  private windowRef: window.Window | null = null;
  /** 当前是否为「视频」页应用了沉浸式全屏（记录状态，便于排查） */
  private immersiveForVideoTab: boolean = false;
  /**
   * 沉浸式下「视频」页顶部要避让的像素（vp，来自挖孔）—— 交给页面自己的工具层用。
   *
   * 为什么由外壳算并下发：窗口实例在外壳手里，而**视频层铺满、工具层内缩**是同一套规则 ——
   * 页面自己再取一次窗口既多一次异步、也可能拿到不同实例。
   */
  @State private videoTopInsetVp: number = 0;
  /**
   * 「视频」页是否处于**主动全屏**（页面按了全屏按钮：横屏 + 铺满）。
   *
   * 为什么由外壳持有：底部页签栏是**外壳**画的那一条，页面自己藏不掉。
   * 页面通过 `@Link` 回写这个信号，外壳据此决定画不画页签栏 —— 收起后
   * `Tabs`（`layoutWeight(1)`）自然拿到那 56vp，画面真正铺满整屏。
   * 只在「视频」页签下有意义，且**不持久化**（页签栏是唯一的页签入口，不能启动就没有）。
   */
  @State private videoFullscreen: boolean = false;
  /**
   * 底部「正在播放」迷你条的状态（音乐由 `MusicPlayback` 单例持有，本页只是它的一个视图）。
   *
   * 为什么外壳要持有这些：音乐播放已经与播放页解耦（见 `common/MusicPlayback`），
   * 用户离开播放页后仍在播 —— 得有个常驻入口让他看得见、暂停得了、回得去。
   */
  @State private miniVisible: boolean = false;
  @State private miniTitle: string = '';
  @State private miniArtist: string = '';
  @State private miniCover: string = '';
  @State private miniPlaying: boolean = false;
  /** 迷你条信息区是否持有遥控器焦点（显式状态驱动焦点环，见类内说明） */
  @State private miniInfoFocused: boolean = false;
  private miniTimer: number = -1;

  aboutToAppear(): void {
    AppViewModel.getInstance().onThemeChanged = () => {
      this.themeTick = this.themeTick + 1;
    };
    // 子页改了本地偏好（例如短视频模式勾选的媒体库）：给设置页一个刷新信号，
    // 否则从子页返回时设置页不会重建，那几行"现读偏好"的文字仍是旧值。
    AppViewModel.getInstance().onLocalPrefsChanged = () => {
      this.settingsTabTick = this.settingsTabTick + 1;
    };
    this.themeTick = AppViewModel.getInstance().themeVersion;
    // 先把挖孔避让的键建出来：`@StorageProp` 只在键**已存在**时才会收到后续更新，
    // 顶栏组件在本方法之后就会绑定，晚一步建键会让它们永远拿不到那个值（踩过一次）。
    AppStorage.setOrCreate(kTopInsetKey, 0);
    // 迷你条跟随播放服务：外壳存活期间一直轮询（1s 一次足够 —— 条上不显示进度），
    // 播放页与迷你条看到的是同一份状态，谁在前台都不会出现"两套播放状态"。
    this.syncMiniBar();
    this.miniTimer = setInterval(() => {
      this.syncMiniBar();
    }, 1000);
    // 窗口实例提前取回：外壳要立刻进沉浸式（三个页签都铺满整屏），
    // 不能等到用户切页签时才开始异步取
    window.getLastWindow(getContext(this) as common.UIAbilityContext).then((win: window.Window) => {
      this.windowRef = win;
      this.applyChromeForTab(this.shellTabIndex);
      // 系统底部导航条的底色跟着应用走（部分机型/窗口模式下系统条是不透明的，
      // 不改颜色就会在页签行下面压出一条异色横带）
      WindowFullscreen.styleNavigationBarWith(win, this.colors().cardBackground);
    }).catch(() => {
      // 取不到窗口时页面仍可用，只是不沉浸（不做静默假设）
    });
  }

  /**
   * 返回本页（从播放页/详情页返回）时重新应用一次窗口外观。
   *
   * 为什么需要：播放页自己也会进出沉浸式（`WindowFullscreen`），它退出时会把系统栏还回来；
   * 若用户本来就停在「视频」页签上，返回后不会触发页签变化，系统栏就会一直挂着。
   */
  onPageShow(): void {
    this.applyChromeForTab(this.shellTabIndex);
    // 系统栏刚被还回来（播放页/别的沉浸式页面退出）：底色必须按本页主题重新染一次
    WindowFullscreen.styleNavigationBarWith(this.windowRef, this.colors().cardBackground);
    // 从压栈页面返回时焦点节点已随原页面销毁：重新给外壳一个焦点锚点
    this.requestShellFocus();
  }

  /** 上一次按返回键的时刻（0=没按过）；双击返回退出用 */
  private lastBackAt: number = 0;

  /**
   * 外壳根页面的返回键语义（电视）：
   * 1. 抽屉开着 → 先收抽屉（此前 BACK 会**直接退出应用**，误按一次就退到桌面）；
   * 2. 否则 2 秒内再按一次才退出，第一次给 toast 提示 —— 电视遥控器误触返回键很常见，
   *    直接退应用对用户是"应用崩了"的体感。
   * 返回 true = 本次消费掉，不交给系统退出。
   */
  onBackPress(): boolean {
    if (this.drawerOpen) {
      this.closeDrawer();
      return true;
    }
    const now: number = Date.now();
    if (now - this.lastBackAt < 2000) {
      // 放行：系统执行退出
      return false;
    }
    this.lastBackAt = now;
    promptAction.showToast({ message: '再按一次返回键退出', duration: 1500 });
    return true;
  }

  /**
   * 外壳销毁（退出登录等）：把窗口还原成系统默认（两条系统栏都回来、取消沉浸式）。
   *
   * 为什么必须还原：沉浸式是**窗口级**状态。外壳是压栈路由的底页，一旦它带着"没有系统栏"
   * 退出，而后面的页面（服务器配置 / 登录页）仍按系统常规避让，
   * 那些页面就会顶着一个没人收拾的窗口状态 —— 它们并不走本外壳。
   */
  aboutToDisappear(): void {
    if (this.miniTimer >= 0) {
      clearInterval(this.miniTimer);
      this.miniTimer = -1;
    }
    AppStorage.setOrCreate(kTopInsetKey, 0);
    WindowFullscreen.exit(this.windowRef, this.colors().cardBackground);
  }

  /**
   * 按页签应用窗口外观。
   *
   * 现状（本轮之后）：
   * - 「视频」页：**保留系统状态栏**（隐藏导航栏 + 铺满整屏）—— 顶部 131px 让给系统，
   *   画面与浮层控件都从状态栏下方开始（用户口径："短视频顶部避免侵占系统空间"）；
   * - 「媒体库」「设置」页：全沉浸（隐藏状态栏与导航栏 + 铺满整屏）。
   *
   * 两种模式都隐藏导航栏，底部页签行都贴在屏幕最底边，PR #54/#56 的结论不受影响。
   *
   * 为什么非沉浸式页签当初也要铺满（用户口径："媒体库和设置页没有侵入底部空间，比视频页高"）：
   * 应用只能在**自身内容框**内接收点击。非沉浸式窗口的内容框被系统按可见系统栏内缩
   * （模拟器实测底部少 94px），底部页签行因此停在 y=2750，而沉浸式的「视频」页内容铺满整屏、
   * 页签行在 y=2655..2844 —— 同一个页签行在两处差了整整一个系统导航条。
   * 把它"画"下去没用：内容框外的部分**画得出来但点不动**（实测：负下边距把页签行推到
   * y=2656..2844 后，从非沉浸式页签点它的下半部分完全无响应；单独关掉系统导航条也一样）。
   *
   * 注意"铺满 + 保留状态栏"这一档**不能用在画了外壳顶栏的页签上**：实测该模式下平台会把外壳顶栏
   * 压扁（190px → 59px，标题只剩肉眼不可见的 2px），`flexShrink(0)` / `constraintSize({minHeight})`
   * / 插入 0 高度垫片都挡不住。「视频」页签不画外壳顶栏（见 build 里对 kVideoTabIndex 的判断），
   * 所以它可以用这一档；「媒体库」「设置」仍走全沉浸。
   *
   * 沉浸式下顶部不再由系统避让，挖孔（刘海/胶囊）要应用自己躲 —— 见 `kTopInsetKey` 与 `refreshTopInset`。
   *
   * 为什么每次都重新应用、不按"状态没变就跳过"提前返回：播放页 / 详情页会自己进出沉浸式，
   * 它们改的是**同一个窗口**。返回外壳时若按缓存布尔值跳过，窗口就会停在别人留下的状态上。
   * 这些调用都是幂等的，代价可接受。
   */
  private applyChromeForTab(index: number): void {
    const wantImmersive: boolean = index === kVideoTabIndex;
    // 离开「视频」页签时收回主动全屏：底部页签栏必须回来，否则用户没有切页签的入口
    // （页面自己也会在 `onTabIndexChanged` 里收回，这里是外壳侧的兜底，两条路都堵住）
    if (!wantImmersive) {
      this.videoFullscreen = false;
    }
    this.immersiveForVideoTab = wantImmersive;
    // 「视频」页保留系统状态栏（顶部 131px 让给系统，页面内容整体从状态栏下方开始），
    // 其余页签全沉浸；两种模式都隐藏导航栏，底部页签行都贴屏幕最底边。
    const win: window.Window | null = this.windowRef;
    const applied: Promise<FullscreenResult> = wantImmersive
      ? WindowFullscreen.enterWithStatusBar(win)
      : WindowFullscreen.enter(win);
    // 避让必须在系统栏状态**切换完成之后**再算：状态栏让不让出直接决定顶部安全区
    // （保留状态栏时挖孔就落在状态栏里，页面自己不用再缩）。先算一次是为了栏还没切完时也有值，
    // 切完再算一次覆盖它 —— 这两次都是幂等的。
    this.refreshTopInset(win, wantImmersive);
    applied.then(() => {
      this.refreshTopInset(win, wantImmersive);
    }).catch(() => {
      this.refreshTopInset(win, wantImmersive);
    });
  }

  /**
   * 重算并下发顶部避让。
   *
   * @param statusBarKept 该页签是否保留了系统状态栏（「视频」页）。
   *
   * 两个值分开用，**不能混**（设备实测的坑，见下）：
   *  - `cutout`：挖孔高度。沉浸式（系统栏已隐藏）的页签要避让它，否则内容被刘海/胶囊压住；
   *  - `statusBarVp`：**整条系统状态栏**的高度。保留状态栏的页签（「视频」页）要避让它。
   *
   * 为什么「视频」页要避让整条状态栏、而不是"挖孔减去状态栏"：
   * 本窗口是 `setWindowLayoutFullScreen(true)`，页面从 **y=0 全屏绘制** ——
   * `dumpLayout` 报的 root `y=132` 只是系统的内容框元数据，**不是绘制原点**。
   * 设备实测（1260×2844，density 3.375；状态栏 rect=[0,0,1260,131]）：
   * 工具行 `padding.top=10vp(34px)` 实际画在 y≈40，与系统时钟/电量（y=25..106）**重叠**；
   * 补偿整条状态栏（39vp）后，工具行落在 y≈165 —— 已在状态栏之下。
   * 挖孔就在状态栏那条里，因此保留状态栏时无需再叠加 `cutout`。
   */
  private refreshTopInset(win: window.Window | null, statusBarKept: boolean): void {
    // 系统栏隐藏后仍要避让挖孔：insets 的 visible 判定在 WindowFullscreen 里统一处理
    const cutout: number = WindowFullscreen.insets(win, false).top;
    // 压栈页面（详情/播放/设置…）与外壳顶栏都按挖孔内缩
    AppStorage.setOrCreate(kTopInsetKey, cutout);
    // 「视频」页的工具行是压在画面上的浮层，另行按整条状态栏内缩
    this.videoTopInsetVp = statusBarKept ? WindowFullscreen.statusBarTopVp(win) : cutout;
  }

  private colors(): ThemeColors {
    this.themeTick;
    return AppViewModel.getInstance().colors();
  }

  /**
   * 把播放服务状态同步到迷你条的 @State（只在值变化时回写）。
   *
   * 只取条上要显示的四项：曲名、副标题（艺术家，取不到就用专辑名）、封面、播放中。
   */
  private syncMiniBar(): void {
    const s: MusicPlaybackState = MusicPlayback.getInstance().snapshot();
    if (this.miniVisible !== s.hasTrack) {
      this.miniVisible = s.hasTrack;
    }
    const title: string = s.currentTrackName();
    if (this.miniTitle !== title) {
      this.miniTitle = title;
    }
    let artist: string = s.artistName;
    if (artist.length === 0) {
      artist = s.albumName;
    }
    if (this.miniArtist !== artist) {
      this.miniArtist = artist;
    }
    if (this.miniCover !== s.coverUrl) {
      this.miniCover = s.coverUrl;
    }
    if (this.miniPlaying !== s.playing) {
      this.miniPlaying = s.playing;
    }
  }

  private openMusicPlayer(): void {
    router.pushUrl({ url: 'pages/MusicPlayerPage' });
  }

  /**
   * 电视上把光标放回当前页签：抽屉关闭、页面首次进入时都要有个确定的落点。
   *
   * **必须延后一帧**：`onAppear` / `onPageShow` 触发时页签节点还没挂进焦点树，
   * 立即 `requestFocus(id)` 会静默失败（`getFocusController().requestFocus` 查不到 id 只返回 false，
   * 不抛异常）。电视实测表现：冷启动、以及从详情页/播放页返回后**没有任何焦点**，
   * 遥控器方向键与确定键完全无响应，用户只能重启应用。
   *
   * 单帧延后仍不够：冷启动时 Surface 与焦点树要建 0.5 秒以上，所以改成**有限次重试**，
   * 并且一旦页签真正拿到焦点（`onFocus` 回写 `focusedTabIndex`）就立刻收手 ——
   * 否则重试会把用户已经移到内容区的光标又拽回页签行。
   */
  private requestShellFocus(attempt: number = 0): void {
    const target: string = `shell-tab-${this.shellTabIndex}`;
    // 第 0 次**同步**申请：实测在本平台上，`onAppear` 里同步申请是有效的（空态页的
    // 「重试」按钮就是这么做才拿到焦点的），而 `setTimeout` 里的申请会静默落空 ——
    // 屏上 HUD 实测：连申请六次，`focusControl` 一律返回 false，页签至今 `tab=-1`。
    if (attempt === 0) {
      TvMode.logFocus(`请求外壳焦点(同步) -> ${target}`);
      TvMode.requestFocus(this.getUIContext(), target);
    } else {
      setTimeout(() => {
        if (this.focusedTabIndex >= 0) {
          return;
        }
        TvMode.logFocus(`请求外壳焦点(重试${attempt}) -> ${target}`);
        TvMode.requestFocus(this.getUIContext(), target);
        if (attempt < 4) {
          this.requestShellFocus(attempt + 1);
        }
      }, 300);
    }
  }

  private closeDrawer(): void {
    this.closeDrawerParkFocus();
    this.drawerOpen = false;
    // 抽屉关闭后原来的焦点节点已被销毁，不重新要焦点的话遥控器会彻底失灵
    TvMode.setOverlayFocusLock(false);
    this.requestShellFocus();
  }

  /**
   * 关抽屉前把焦点停到活节点上（官方语义：clearFocus 强制移至页面根容器）。
   *
   * 为什么必须先停焦点：抽屉行此刻正持有焦点，`drawerOpen = false` 会把它连着
   * 焦点一起销毁 —— 引擎焦点悬挂在已删除节点上，压栈页面的显式申请会
   * 「落上即被夺、之后静默失效」（v1001044 真机时间线：卡片 onFocus→onBlur
   * 紧邻，随后 4 轮重申请全部无声无息且无错误码）。
   */
  private closeDrawerParkFocus(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (error) {
      TvMode.logFocus(`clearFocus 失败：${TvMode.focusErrorMeaning(error)}`);
    }
  }

  /**
   * 打开抽屉：置状态后**立刻**申请首行焦点。
   *
   * 为什么不放在抽屉的 onAppear 里：抽屉是条件渲染的，`onAppear` 时机随节点创建，
   * 数据/动画未稳时申请会落空；这里连续几轮"先 activate 再申请"兜底。
   *
   * 为什么 activate 是必须的：v1001035 真机复测确认，**方向键导航（引擎行为）只在
   * 焦点系统激活后生效** —— 不激活时确定键（组件自处理）可用、方向键全死，
   * 曾被误判为"`if` 分支节点不进焦点树"。申请是幂等的，多按几次没有副作用。
   */
  private openDrawer(): void {
    // 先上弹层焦点锁：货架数据异步到位时的首卡自动聚焦不得把焦点从抽屉里夺走
    TvMode.setOverlayFocusLock(true);
    this.drawerOpen = true;
    this.requestDrawerFocus(0);
  }

  private requestDrawerFocus(attempt: number): void {
    if (!this.drawerOpen || attempt >= 5) {
      return;
    }
    TvMode.requestFocus(this.getUIContext(), 'drawer-first');
    setTimeout(() => {
      this.requestDrawerFocus(attempt + 1);
    }, 180);
  }

  /** 页签切换的唯一入口：底部页签与抽屉都走这里，避免两处逻辑漂移 */
  private selectTab(index: number): void {
    /*
     * 电视上「设置」不再是 Tabs 的页签，而是独立压栈页。
     *
     * 原因见 pages/SettingsRoutePage.ets 的注释：该 TabContent 的焦点域在本平台
     * 无法被遥控器进入（requestFocus 返回 HIT 但焦点不驻留），而压栈页 + Grid
     * 是工程里已验证可聚焦的形态。当前页签保持不变，返回后仍停在原页面。
     */
    if (index === kSettingsTabIndex && TvMode.isTv()) {
      router.pushUrl({ url: 'pages/SettingsRoutePage' });
      return;
    }
    this.shellTabIndex = index;
    if (index === kVideoTabIndex) {
      // 切到「视频」页：重读短视频媒体库配置（设置页可能刚改过）+ 进入全屏沉浸式
      this.videoTabTick = this.videoTabTick + 1;
    }
    if (index === kSettingsTabIndex) {
      // 切到「设置」页：让"读本地偏好"的那几行重算（见 settingsTabTick 的说明）
      this.settingsTabTick = this.settingsTabTick + 1;
    }
    this.applyChromeForTab(index);
  }

  /**
   * 底部「正在播放」迷你条。
   *
   * 为什么需要它：音乐播放已与播放页解耦（离开播放页继续播），没有这条就"看不到、暂停不了、
   * 回不去"。点信息区回播放页（不带参数 = 挂载到当前曲目，不会重头播），右侧是暂停/下一首/关闭。
   *
   * 关闭（×）是**停止播放并释放**：上报已停止 + 结束长时任务 + 销毁 AVSession（见 MusicPlayback.stop），
   * 不是"收起这一条"—— 否则音乐会一直在后台播着却没有任何入口。
   */
  @Builder
  MiniPlayerBar() {
    Column() {
      Divider()
        .color(this.colors().divider)
        .strokeWidth(0.5)
      Row({ space: TvMode.sz(8) }) {
        // 信息区根用 `Button` 而不是 `Row`：可聚焦容器（Row/Column）不登记焦点
        // （`focusControl.requestFocus` 对它返回 false，遥控器永远落不上去），
        // 与 `ShellTab` / `ShellDrawerItem` 同一修法；焦点环也改显式状态驱动
        // （`stateStyles.focused` 在本平台只加不清）。
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: TvMode.sz(10) }) {
            JellyfinImage({
              url: this.miniCover,
              imgWidth: TvMode.sz(40),
              imgHeight: TvMode.sz(40),
              cornerRadius: 6,
              placeholderIcon: 'music'
            })
            Column({ space: 2 }) {
              Text(this.miniTitle)
                .fontSize(ThemeConstants.META_MEDIUM)
                .fontColor(this.colors().textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
              if (this.miniArtist.length > 0) {
                Text(this.miniArtist)
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.colors().textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .height('100%')
          .padding({ left: 4, right: 4 })
        }
        .layoutWeight(1)
        .height('100%')
        .padding(0)
        .backgroundColor(this.miniInfoFocused ? this.colors().surfacePressed : Color.Transparent)
        .border({
          width: this.miniInfoFocused ? TvMode.focusRingWidth() : 0,
          color: this.colors().brandPrimary,
          radius: TvMode.sz(8)
        })
        .onFocus(() => {
          this.miniInfoFocused = true;
        })
        .onBlur(() => {
          this.miniInfoFocused = false;
        })
        .onClick(() => {
          this.openMusicPlayer();
        })
        // 遥控器确定键（ArkUI-X 不会把 DPAD_CENTER 交给 onClick）
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleConfirmKey(event, () => {
            this.openMusicPlayer();
          })) {
            event.stopPropagation();
          }
        })

        AppIconButton({
          icon: this.miniPlaying ? $r('sys.symbol.pause') : $r('sys.symbol.play_fill'),
          variant: 'ghost',
          iconSize: 22,
          onTap: () => {
            MusicPlayback.getInstance().togglePlay();
          }
        })
        AppIconButton({
          icon: $r('sys.symbol.forward_end_fill'),
          variant: 'ghost',
          iconSize: 20,
          onTap: () => {
            MusicPlayback.getInstance().playNext();
          }
        })
        AppIconButton({
          icon: $r('sys.symbol.xmark'),
          variant: 'ghost',
          iconSize: 18,
          onTap: () => {
            MusicPlayback.getInstance().stop();
            this.syncMiniBar();
          }
        })
      }
      .width('100%')
      .height(TvMode.sz(64))
      .padding({ left: ThemeConstants.PAGE_PADDING, right: 4 })
    }
    .width('100%')
    .backgroundColor(this.colors().cardBackground)
  }

  /**
   * 标签项与抽屉行都已抽成独立组件 `components/ShellTab` / `components/ShellDrawerItem`。
   *
   * 为什么不能留在这里当 `@Builder`：ArkUI-X 的 Android 引擎上 `@Builder` 生成的节点
   * **不会登记进焦点树**（同一个 id 用 `focusControl.requestFocus` 查，build() 根节点返回 true、
   * `@Builder` 里的页签/抽屉行返回 false），遥控器因此永远没有落点。
   * 此外可聚焦容器（Row/Column）同样不登记焦点，两者必须都以 `Button` 为根。
   */

  private openSearch(): void {
    this.closeDrawerKeepFocus();
    router.pushUrl({ url: 'pages/SearchPage' });
  }

  private openAdmin(): void {
    this.closeDrawerKeepFocus();
    router.pushUrl({ url: 'pages/admin/AdminHubPage' });
  }

  private pushPage(url: string): void {
    this.closeDrawerKeepFocus();
    router.pushUrl({ url: url });
  }

  /**
   * 抽屉行点了"压栈跳转"类动作时的收尾：抽屉层收起 + 清焦点锁，但不申请外壳焦点
   * （页面马上整体切换，申请了也没意义）。与 `closeDrawer` 的差别仅在于后者要
   * 把焦点还给底部页签。
   */
  private closeDrawerKeepFocus(): void {
    this.closeDrawerParkFocus();
    this.drawerOpen = false;
    TvMode.setOverlayFocusLock(false);
  }

  @Builder
  DrawerDivider() {
    Divider()
      .color(this.colors().divider)
      .strokeWidth(0.5)
      .margin({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
  }

  @Builder
  NavigationDrawer() {
    Column() {
      Row({ space: 12 }) {
        SymbolGlyph($r('sys.symbol.play_circle'))
          .fontSize(ThemeConstants.ICON_XXL)
          .fontColor([this.colors().brandPrimary])
        Text('Jellyfin')
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .layoutWeight(1)
        AppIconButton({
          icon: $r('sys.symbol.chevron_left'),
          variant: 'ghost',
          iconSize: 18,
          onTap: () => {
            this.closeDrawer();
          }
        })
      }
      .width('100%')
      .padding({ left: ThemeConstants.PAGE_PADDING, right: 8, top: 14, bottom: 10 })
      .alignItems(VerticalAlign.Center)

      this.DrawerDivider()
      ShellDrawerItem({
        controlId: 'drawer-first',
        icon: $r('sys.symbol.square_grid_2x2'),
        label: '首页',
        themeTick: this.themeTick,
        onTap: () => {
          this.selectTab(0);
          this.closeDrawer();
        }
      })
      // 原来紧跟一条「媒体库」，与「首页」指向同一个页签（首页本身就是各媒体库的瓦片列表）。
      // 两个名字、同一个落点，会让人以为点错了没反应 —— 该行已移除。
      this.DrawerDivider()
      ShellDrawerItem({
        icon: $r('sys.symbol.magnifyingglass'),
        label: '搜索',
        themeTick: this.themeTick,
        onTap: () => {
          this.openSearch();
        }
      })
      // 「视频」（短视频模式）与底部页签同一入口：抽屉里也放一个，长列表里更容易发现
      ShellDrawerItem({
        icon: $r('sys.symbol.play_circle'),
        label: '视频',
        themeTick: this.themeTick,
        onTap: () => {
          this.selectTab(kVideoTabIndex);
          this.closeDrawer();
        }
      })
      // 「音乐」同上（与底部页签同一入口）
      ShellDrawerItem({
        icon: $r('sys.symbol.music'),
        label: '音乐',
        themeTick: this.themeTick,
        onTap: () => {
          this.selectTab(kMusicTabIndex);
          this.closeDrawer();
        }
      })
      ShellDrawerItem({
        icon: $r('sys.symbol.play_circle'),
        label: '继续观看',
        themeTick: this.themeTick,
        onTap: () => {
          this.pushPage('pages/ContinueWatchingPage');
        }
      })
      ShellDrawerItem({
        icon: $r('sys.symbol.list_bullet'),
        label: '播放列表',
        themeTick: this.themeTick,
        onTap: () => {
          this.pushPage('pages/PlaylistsPage');
        }
      })
      this.DrawerDivider()
      if (AppViewModel.getInstance().isAdmin) {
        ShellDrawerItem({
          icon: $r('sys.symbol.gearshape'),
          label: '控制台',
          themeTick: this.themeTick,
          onTap: () => {
            this.openAdmin();
          }
        })
      }
      ShellDrawerItem({
        icon: $r('sys.symbol.gearshape'),
        label: '设置',
        themeTick: this.themeTick,
        onTap: () => {
          this.selectTab(kSettingsTabIndex);
          this.closeDrawer();
        }
      })

      Blank()
      Divider()
        .color(this.colors().divider)
        .strokeWidth(0.5)
      Text(AppViewModel.getInstance().userName.length > 0 ? AppViewModel.getInstance().userName : '当前用户')
        .fontSize(ThemeConstants.META_MEDIUM)
        .fontColor(this.colors().textSecondary)
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, top: 12, bottom: 16 })
    }
    .width(TvMode.sz(280))
    .height('100%')
    .backgroundColor(this.colors().cardBackground)
    .shadow({ radius: 18, color: this.colors().shadowColor, offsetX: 4, offsetY: 0 })
    // 不做横向滑入过渡（v1001038）：translate 过渡在真机上**偶发渲染残缺** ——
    // 抽屉打开后只有焦点环碎片上屏，行内容与遮罩全部不画（v1001029 首次实锤并去掉过渡，
    // v1001035 恢复过渡后 v1001038 复测再次复现，且都发生在"从压栈页返回后开抽屉"的路上）。
    // 出入场动画只有外层 Row 的整体淡入淡出兜着，观感略生硬但稳定优先。
  }

  /**
   * 页签行内容（4 个 ShellTab）。TV 顶部/手机底部两个分支共用同一套页签定义，
   * 两分支同时只存在一个，controlId 不会冲突。
   */
  @Builder
  TabBarItems() {
      ShellTab({
        index: 0, selected: this.shellTabIndex === 0, controlId: 'shell-tab-0',
        icon: $r('sys.symbol.square_grid_2x2'), label: $r('app.string.tab_home'),
        themeTick: this.themeTick,
        onSelect: () => {
          this.selectTab(0);
        },
        onFocused: () => {
          this.focusedTabIndex = 0;
        }
      })
      ShellTab({
        index: 1, selected: this.shellTabIndex === 1, controlId: 'shell-tab-1',
        icon: $r('sys.symbol.play_circle'), label: '视频',
        themeTick: this.themeTick,
        onSelect: () => {
          this.selectTab(1);
        },
        onFocused: () => {
          this.focusedTabIndex = 1;
        }
      })
      ShellTab({
        index: kMusicTabIndex, selected: this.shellTabIndex === kMusicTabIndex,
        controlId: `shell-tab-${kMusicTabIndex}`,
        icon: $r('sys.symbol.music'), label: '音乐',
        themeTick: this.themeTick,
        onSelect: () => {
          this.selectTab(kMusicTabIndex);
        },
        onFocused: () => {
          this.focusedTabIndex = kMusicTabIndex;
        }
      })
      ShellTab({
        index: kSettingsTabIndex, selected: this.shellTabIndex === kSettingsTabIndex,
        controlId: `shell-tab-${kSettingsTabIndex}`,
        icon: $r('sys.symbol.gearshape'), label: $r('app.string.nav_settings'),
        themeTick: this.themeTick,
        onSelect: () => {
          this.selectTab(kSettingsTabIndex);
        },
        onFocused: () => {
          this.focusedTabIndex = kSettingsTabIndex;
        }
      })
  }

  /**
   * 顶部菜单栏页签的左右移动（紧凑页签的 onMoveTab 回调）：
   * 引擎对 middle 插槽内同排页签的左右走焦静默失效，改为显式申请相邻页签；
   * 越界返回 false 交回引擎。只移焦点不切页（与引擎行为一致，确定键才切页）。
   */
  private moveTopBarTab(index: number, delta: number): boolean {
    const target: number = index + delta;
    if (target < 0 || target > kSettingsTabIndex) {
      return false;
    }
    TvMode.requestFocus(this.getUIContext(), `shell-tab-${target}`);
    return true;
  }

  /**
   * 电视顶部菜单栏里的页签入口（紧凑横排，经 AppTopBar 的 middle 插槽注入）。
   * 独立页签行已移除 —— 用户要求把功能入口合并进顶部菜单栏行。
   */
  @Builder
  TopBarTabs() {
    Row({ space: TvMode.sz(4) }) {      ShellTab({
        index: 0, compact: true, selected: this.shellTabIndex === 0, controlId: 'shell-tab-0',
        icon: $r('sys.symbol.square_grid_2x2'), label: $r('app.string.tab_home'),
        themeTick: this.themeTick,
        onMoveTab: (delta: number): boolean => this.moveTopBarTab(0, delta),
        onSelect: () => {
          this.selectTab(0);
        },
        onFocused: () => {
          this.focusedTabIndex = 0;
        }
      })
      ShellTab({
        index: 1, compact: true, selected: this.shellTabIndex === 1, controlId: 'shell-tab-1',
        icon: $r('sys.symbol.play_circle'), label: '视频',
        themeTick: this.themeTick,
        onMoveTab: (delta: number): boolean => this.moveTopBarTab(1, delta),
        onSelect: () => {
          this.selectTab(1);
        },
        onFocused: () => {
          this.focusedTabIndex = 1;
        }
      })
      ShellTab({
        index: kMusicTabIndex, compact: true, selected: this.shellTabIndex === kMusicTabIndex,
        controlId: `shell-tab-${kMusicTabIndex}`,
        icon: $r('sys.symbol.music'), label: '音乐',
        themeTick: this.themeTick,
        onMoveTab: (delta: number): boolean => this.moveTopBarTab(kMusicTabIndex, delta),
        onSelect: () => {
          this.selectTab(kMusicTabIndex);
        },
        onFocused: () => {
          this.focusedTabIndex = kMusicTabIndex;
        }
      })
      ShellTab({
        index: kSettingsTabIndex, compact: true, selected: this.shellTabIndex === kSettingsTabIndex,
        controlId: `shell-tab-${kSettingsTabIndex}`,
        icon: $r('sys.symbol.gearshape'), label: $r('app.string.nav_settings'),
        themeTick: this.themeTick,
        onMoveTab: (delta: number): boolean => this.moveTopBarTab(kSettingsTabIndex, delta),
        onSelect: () => {
          this.selectTab(kSettingsTabIndex);
        },
        onFocused: () => {
          this.focusedTabIndex = kSettingsTabIndex;
        }
      })
    }
    .height('100%')
    .alignItems(VerticalAlign.Center)
    // 与左侧 "Jellyfin" 标题留出呼吸位（美化前两者几乎贴在一起，标题看起来像被截断）
    .padding({ left: TvMode.sz(14) })
    // 页签挂载即申请：`onAppear` 同步申请是本平台上唯一被验证有效的时机
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), `shell-tab-${this.shellTabIndex}`);
    })
  }

  build() {
    // 外壳根容器铺满整屏，底色用页签行的颜色（`cardBackground`）。
    //
    // 为什么底色要铺到屏幕最底边：三个页签现在都是**整屏沉浸式**（见 `applyChromeForTab`），
    // 内容区就是 0..屏幕高，页签行落在最底边；根容器这一层保证页签行下方不会露出任何系统底色
    // （浅色机型上系统底是纯白，露出来就是一条突兀的白带 —— 上轮实测过）。
    Column() {
      Stack() {
        Column() {
          // 顶栏：电视上它就是**唯一的顶部菜单栏** —— 页签入口（媒体库/视频/音乐/设置）
          // 经 middle 插槽合并进来（独立页签行已按需求移除）；手机上「视频」页签
          // 仍隐藏顶栏（沉浸式省高度），页签留在底部。
          // 视频页主动全屏时整条顶栏收起（Visibility.None，理由见底部页签行注释）。
          if (TvMode.isTv() || this.shellTabIndex !== kVideoTabIndex) {
            Row() {
              AppTopBar({
                title: 'Jellyfin',
                showBack: true,
                backIcon: $r('sys.symbol.list_bullet'),
                onBackTap: () => {
                  this.openDrawer();
                },
                middle: () => {
                  this.TopBarTabs();
                },
                action: () => {
                  this.TopBarActions();
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .visibility(this.videoFullscreen ? Visibility.None : Visibility.Visible)
          }

          Tabs({ barPosition: BarPosition.End, index: this.shellTabIndex }) {
            TabContent() {
              HomePage({ themeTick: $themeTick })
            }
            .tabBar($r('app.string.tab_home'))

            // 「视频」页：短视频模式的承载页。内容来自设置里勾选的短视频媒体库（见
            // pages/settings/ShortVideoSettingsPage），因此它既不属于"媒体库浏览"，
            // 也不属于"设置"，独立成一个页签。
            TabContent() {
              ShortVideoPage({
                themeTick: $themeTick,
                refreshTick: this.videoTabTick,
                // 页签下标传进去：离开「视频」页时页面自己要暂停播放
                // （嵌入式组件不会销毁，否则会在"设置"页里继续放声音）
                activeTab: this.shellTabIndex,
                // 沉浸式下工具层按挖孔内缩（视频层仍然铺满）
                topInsetVp: this.videoTopInsetVp,
                // 主动全屏信号（双向）：页面按全屏按钮 → 外壳收起底部页签栏，画面铺满整屏
                fullscreenActive: $videoFullscreen
              })
            }
            .tabBar('视频')

            // 「音乐」页：音乐库的固定入口。音乐是本应用里少见的"点一首就播"的长内容形态，
            // 原来只能在「媒体库」页签里横滑到最右找到那张卡；四个视角的内容复用
            // `LibraryContentView`（见 MusicPage 与 LibraryPage 的壳/内容说明）。
            TabContent() {
              MusicPage({ themeTick: $themeTick })
            }
            .tabBar('音乐')

            TabContent() {
              SettingsPage({ themeTick: $themeTick, embedded: true,
                settingsTick: this.settingsTabTick })
            }
            .tabBar($r('app.string.nav_settings'))
          }
          .layoutWeight(1)
          .width('100%')
          .barMode(BarMode.Fixed)
          .barHeight(0)
          /*
           * 注意：**不要**给 Tabs 加 `.focusable(false)`。
           *
           * 那样确实能阻止 Tabs 自带的"左右键切页签"（在货架最右一张卡按右键会把整个页签切走，
           * 见下面 onChange 的说明），但副作用更严重：Tabs 退出焦点树后，引擎无法把光标
           * 从顶栏页签送进 TabContent —— 冷启动后按 DOWN 完全没反应，内容区彻底不可达
           * （v1001076 TCL 实测，已回退）。
           *
           * 当前取舍：保留内容可达，边缘按右键可能跳到相邻页签。根治办法是在各内容组件
           * 的第一/最后一列消费左右键（与 MediaCard.onUpPressed 同一套做法），见 docs 待办。
           */
          .onChange((index: number) => {
            this.shellTabIndex = index;
            this.applyChromeForTab(index);
          })

          // 「正在播放」迷你条：播放与播放页解耦后，用户离开播放页也能看到/控制/回到播放。
          // TV 上页签栏在顶部，迷你条落在内容区最底边；手机上仍紧贴底部页签栏上方。
          if (this.miniVisible && !this.videoFullscreen) {
            this.MiniPlayerBar()
          }

          // 手机：页签栏保持在底部（TV 分支见 Tabs 上方）
          if (!TvMode.isTv()) {
            Row() {
              this.TabBarItems()
            }
            .width('100%')
            .height(ThemeConstants.TAB_BAR_HEIGHT)
            .backgroundColor(this.colors().cardBackground)
            .visibility(this.videoFullscreen ? Visibility.None : Visibility.Visible)
            .onAppear(() => {
              TvMode.requestFocus(this.getUIContext(), `shell-tab-${this.shellTabIndex}`);
            })
          }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.colors().pageBackground)

        // 抽屉层条件渲染（`if`）。历史备注：曾改为常驻挂载 + `Visibility.None` 收起
        // （v1001027~1001034），当时判断"`if` 分支的节点不进焦点树导致方向键不能在行间移动"；
        // v1001035 真机复测推翻 —— 行间导航失败的真正原因是**焦点系统未激活**
        // （`activate()` 后方向键导航才生效，见 openDrawer），且常驻挂载会让
        // **压栈页面的显式焦点申请整体静默失效**（HUD 实测：focusControl 返回 true 但
        // 焦点不动、focusController 不抛错也不生效），代价过大，故回退条件渲染。
        if (this.drawerOpen) {
          Row() {
            this.NavigationDrawer()
            Blank()
              .layoutWeight(1)
              .height('100%')
              .backgroundColor(this.colors().scrimHeavy)
              .onClick(() => {
                this.closeDrawer();
              })
          }
          .width('100%')
          .height('100%')
          // 整层（含遮罩）淡入淡出；抽屉自身的横向滑入挂在 NavigationDrawer 上
          .transition(TransitionEffect.OPACITY.animation({ duration: 220, curve: Curve.EaseOut }))
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().cardBackground)
    // 电视上没有触摸：外壳首次装载后必须先给一个焦点节点，否则方向键与确认键全无响应
    .onAppear(() => {
      this.requestShellFocus();
    })
  }

  @Builder
  TopBarActions() {
    Row({ space: 4 }) {
      AppIconButton({
        icon: $r('sys.symbol.magnifyingglass'),
        variant: 'ghost',
        iconSize: 20,
        onTap: () => { this.openSearch(); }
      })
      AppIconButton({
        icon: $r('sys.symbol.person_2'),
        variant: 'ghost',
        iconSize: 20,
        onTap: () => {
          // 顶栏的人形图标 = 账号入口，落在「设置」页
          this.shellTabIndex = kSettingsTabIndex;
        }
      })
    }
  }
}
