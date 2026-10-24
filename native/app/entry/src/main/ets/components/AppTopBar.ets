import router from '@ohos.router';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { AppIconButton } from './AppIconButton';

/** 顶栏可能在组件树里同时存在（外壳与压栈页各自持有），返回按钮 id 用模块级序号保证唯一 */
let topBarBackSeq: number = 0;
function nextTopBarBackId(): string {
  topBarBackSeq++;
  return `top-bar-back-${topBarBackSeq}`;
}

/**
 * 顶栏 —— 对齐 mybooks_ohos 的 HarmonyTopBar。
 *
 * 规格（参考项目逐项对齐）：
 * - 高度 56vp；底色 `card_background`，与页面底色 `page_background` 形成"卡片条 + 页面"的层次；
 * - 标题 20fp / Medium / `text_primary`，左侧留白 16（有返回按钮时为 4，由 40vp 圆形按钮补足）；
 * - 右侧由调用方通过 `action` 插槽提供（`@BuilderParam`）；
 * - 底部一条 0.5vp `divider` 分隔线；
 * - 返回按钮是 40vp ghost 圆形按钮（`sys.symbol.chevron_left`），默认行为 `router.back()`。
 */
@Component
export struct AppTopBar {
  @Prop title: ResourceStr = '';
  @Prop showBack: boolean = false;
  /** 左侧圆形按钮的图标，默认返回箭头；外壳页用它承载"抽屉菜单"入口 */
  @Prop backIcon: Resource = $r('sys.symbol.chevron_left');
  /**
   * 出现即把遥控器焦点放到左侧按钮。
   *
   * 默认关闭：外壳（MainShell）自己会在 `onPageShow` 里把焦点放到当前底部页签，
   * 顶栏抢焦点会让每次返回都落到抽屉入口上。压栈页（PageScaffold）才需要这个落点。
   */
  @Prop autoFocusBack: boolean = false;
  /** 页面自定义的返回行为；不传则走 router.back() */
  onBackTap: () => void = () => { router.back(); };
  @BuilderParam action: () => void = this.defaultAction;
  /**
   * 挖孔（刘海/胶囊）要避让的高度（vp，由外壳写入 `AppStorage`）。
   *
   * 为什么需要：外壳是**整屏沉浸式**（见 `MainShell.applyChromeForTab`），系统不再替应用
   * 避让顶部，56vp 的顶栏会顶到屏幕最上边 —— 有挖孔的机型上标题会被压住。
   * 为什么走 `AppStorage`：顶栏被外壳与几十个页面共用，让它们各自异步取窗口既啰嗦、
   * 也可能拿到不同窗口实例。外壳不在栈上（例如登录页）或无挖孔时该值为 0，行为与以前一致。
   *
   * 为什么分两个键：压栈页（PageScaffold）盖住整屏、没有顶部页签栏，需要真实挖孔避让
   * （`shellTopInsetVp`）；外壳内嵌顶栏在电视上位于顶部页签栏之下，页签栏已吃掉避让区，
   * 不再重复避让（`shellEmbeddedTopInsetVp`，手机上与前者同值）。由 `embedded` 选择。
   */
  /** 是否为外壳内嵌顶栏（true：读内嵌避让键；false：压栈页，读真实避让键） */
  @Prop embedded: boolean = false;
  @StorageProp('shellTopInsetVp') pageTopInsetVp: number = 0;
  @StorageProp('shellEmbeddedTopInsetVp') shellEmbeddedInsetVp: number = 0;

  private topInset(): number {
    return this.embedded ? this.shellEmbeddedInsetVp : this.pageTopInsetVp;
  }

  private backId: string = nextTopBarBackId();

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  @Builder
  defaultAction(): void {
  }

  build() {
    Column() {
      Row() {
        if (this.showBack) {
          AppIconButton({
            icon: this.backIcon,
            variant: 'ghost',
            controlId: this.backId,
            onTap: () => { this.onBackTap(); }
          })
        }
        Text(this.title)
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: this.showBack ? TvMode.sz(4) : ThemeConstants.PAGE_PADDING })
        this.action()
      }
      .width('100%')
      .height(ThemeConstants.TOP_BAR_HEIGHT)
      .padding({ right: ThemeConstants.PAGE_PADDING })
      .alignItems(VerticalAlign.Center)

      Divider()
        .color(this.colors().divider)
        .strokeWidth(0.5)
    }
    .width('100%')
    // 挖孔避让：沉浸式下顶栏顶到屏幕最上边，有挖孔的机型要让开那一条
    .padding({ top: this.topInset() })
    .backgroundColor(this.colors().cardBackground)
    // 压栈页（如协议页）除了顶栏没有别的可聚焦项：不主动落焦，遥控器就完全没反应
    .onAppear(() => {
      if (this.autoFocusBack && this.showBack) {
        // 带重试：见 PageHeader 同处说明（节点登记晚于 onAppear 会让一次性申请落空）
        TvMode.requestFocusRetry(this.backId);
      }
    })
  }
}
