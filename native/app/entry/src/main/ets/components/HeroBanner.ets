import router from '@ohos.router';
import hilog from '@ohos.hilog';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { MediaItem } from '../models/MediaItem';
import { JellyfinImage } from './JellyfinImage';
import { HeroSkeleton } from './Skeleton';
import { AppViewModel } from '../viewmodel/AppViewModel';
import display from '@ohos.display';
import { ItemsQueryOptions } from '../common/ItemsQueryOptions';
import { TvMode } from '../common/TvMode';

const HERO_DOMAIN: number = 0x0000;
const HERO_TAG: string = 'JellyfinHero';

/**
 * HeroBanner —— 首页顶部推荐横幅。
 *
 * 视觉规则对齐 mybooks_ohos：
 * - 遮罩只用令牌，不写死 `#000000CC`，也修掉过原实现"两个 1.0 停靠点 + `background` 放错位置"的渐变 bug；
 * - 叠加在图片上的文字硬编码白色系（`onOverlay` / `onOverlayMuted`）——`on_brand` 在深色主题
 *   会翻成近黑，不能用在图片上；
 * - 加载态用 48vp 品牌色 `LoadingProgress`，占位底色用卡片色。
 *
 * 本轮改动（需求：**移除明显的播放按钮**、**可以滑动切换推荐作品**）：
 * 1. **不再放 48vp 品牌色按钮**。原来那个按钮写的是「播放」、点击却是跳详情页
 *    （文案与行为不符），而且它是整块横幅里最抢眼的元素 —— 推荐位的任务是"吸引点进去看"，
 *    不是让人在首页直接起播。现在**整块横幅可点**（进该条详情），动作与视觉一致；
 * 2. **横向滑动切换**：数据从 1 条改成一批（`limit=6`），用 `Swiper` 一屏一条，
 *    右下角给分页圆点（正好落在原按钮的位置，不与左侧标题抢空间）。
 *    首页外层是纵向 `Scroll`，横滑与之不冲突。
 *
 * 数据来源：/Users/{userId}/Items?IncludeItemTypes=Movie,Series&Limit=6&SortBy=Random
 */
@Component
export struct HeroBanner {
  /** 推荐条目（多条时可横向滑动切换） */
  @Prop items: MediaItem[] = [];
  @Prop status: string = UiState.LOADING;
  @Prop errorMsg: string = '';
  /** 程序化切换轮播页：电视上聚焦后用遥控器左右键换推荐位（见 BannerSlide 的 onKeyEvent）。
   *  注意控制器要传给 Swiper 构造参数（本 SDK 的 SwiperAttribute 没有 .controller() 方法） */
  private swiperController: SwiperController = new SwiperController();

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * banner 高度：约 34% 屏幕高、最大 320vp（原实现因密率换算错误恒为 360vp）。
   *
   * 电视上取 42% / 上限 340vp：1280×720vp 画布下 34% 只有 244vp 高，
   * 在 3 米观距里压不住首屏，看起来像一条细横条；42% 约 302vp，
   * 正好与下方一排货架形成"一大两小"的首屏节奏。
   */
  private bannerHeight(): number {
    try {
      const info: display.Display = display.getDefaultDisplaySync();
      const density: number = info.densityPixels > 0 ? info.densityPixels : 1;
      const screenHeightVp: number = info.height / density;
      // 电视上横幅占比要收一些：42% 会吃掉近半屏，把下面第一排货架压出视野，
      // 而 3 米观距下用户主要靠标题+首排卡片做选择，横幅只是氛围。
      const ratio: number = 0.34;
      const cap: number = TvMode.isTv() ? 280 : 320;
      return Math.min(cap, Math.floor(screenHeightVp * ratio));
    } catch (_) {
      return 260;
    }
  }

  private hasContent(): boolean {
    return this.items.length > 0 && this.items[0].id.length > 0;
  }

  private openDetail(item: MediaItem): void {
    if (item.id.length === 0) {
      return;
    }
    router.pushUrl({
      url: 'pages/DetailPage',
      params: { itemId: item.id }
    });
  }

  build() {
    if (this.status === UiState.LOADING) {
      // 骨架屏而不是「纯色块 + 居中转圈」：横幅是整屏最显眼的一块，
      // 转圈态看着像页面破了个洞（见 Skeleton.ets 的 HeroSkeleton 说明）
      HeroSkeleton({ bannerHeight: this.bannerHeight() })
    } else if (!this.hasContent()) {
      Column()
        .width('100%')
        .height(this.bannerHeight())
        .backgroundColor(this.colors().cardBackground)
    } else {
      this.BannerContent()
    }
  }

  @Builder
  BannerContent() {
    Swiper(this.swiperController) {
      ForEach(this.items, (item: MediaItem, index: number) => {
        BannerSlide({
          ordinal: index,
          item: item,
          bannerHeight: this.bannerHeight(),
          controller: this.swiperController,
          onOpenDetail: (target: MediaItem) => {
            this.openDetail(target);
          }
        })
      }, (item: MediaItem) => item.id)
    }
    .autoPlay(false)
    .loop(false)
    // 分页圆点：有圆点用户才知道这里可以滑；放右下角（原按钮的位置）
    .indicator(Indicator.dot()
      .itemWidth(TvMode.sz(6))
      .itemHeight(TvMode.sz(6))
      .selectedItemWidth(TvMode.sz(16))
      .selectedItemHeight(TvMode.sz(6))
      .color(this.colors().onOverlayMuted)
      .selectedColor(this.colors().onOverlay)
      .right(ThemeConstants.PAGE_PADDING)
      .bottom(12))
    .width('100%')
    .height(this.bannerHeight())
  }
}

/**
 * 单条推荐（**独立 @Component**）：背景图 + 渐变遮罩 + 标题/元信息。
 *
 * 为什么必须是独立组件而不能是父级的 `@Builder`：`@Builder` 里的节点**不登记焦点树**
 * （与抽屉行 ShellDrawerItem 同一坑）—— 横幅此前在电视上 UP 不可达、永远拿不到
 * 焦点环，正因 Button 住在 @Builder 里；抽成组件后引擎的方向键走焦才能找到它。
 *
 * **没有播放按钮**（见文件头说明）：整块区域可点，进入该条详情页。
 *
 * 电视上的行为：根用 `Button`（可聚焦容器不登记焦点，与 `ShellTab`/`MediaCard`
 * 同一修法），聚焦后画焦点环；左右键切换推荐位（与滑动同义，不让焦点跳出横幅）、
 * 确定键进详情。
 */
@Component
struct BannerSlide {
  @Prop item: MediaItem = new MediaItem();
  @Prop bannerHeight: number = 260;
  /** 推荐位序号（任务#1560）：焦点 id 锚点 `hero-banner-{ordinal}`，
   *  真机若证实 Swiper 内几何走焦失效，页签/内容行的 UP/DOWN 显式接力指到这里 */
  ordinal: number = 0;
  onOpenDetail: (item: MediaItem) => void = (_item: MediaItem) => {};
  /** 父级的 Swiper 控制器（普通属性传引用即可）。边界处 loop=false 自动 no-op，
   *  不需要知道当前索引 */
  controller: SwiperController = new SwiperController();
  /** 显式焦点态：`stateStyles.focused` 在本平台只加不清（见 MediaCard 同名注释） */
  @State private focused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        // 经 JellyfinImage 取图（本工程 HTTP + 磁盘缓存），不要用 Image(远程URL)：
        // 前者会触发 ArkUI 自带的图片并发下载（大图库下 fd 逼近上限而 abort），
        // 且会把请求 URL（含鉴权信息）交给不受本工程控制的网络栈。
        JellyfinImage({
          url: this.item.imageUrl(1200, 'Backdrop'),
          fillMode: true
        })
          .width('100%')
          .height(this.bannerHeight)

        // 顶部透明 → 底部压暗 → 收进页面底色，避免与下方内容出现硬边
        Column()
          .width('100%')
          .height(this.bannerHeight)
          .linearGradient({
            angle: 180,
            colors: [
              ['#00000000', 0.0],
              ['#00000000', 0.45],
              [this.colors().posterScrim, 0.82],
              [this.colors().pageBackground, 1.0]
            ]
          })

        Column({ space: 4 }) {
          Text(this.item.name)
            .fontSize(ThemeConstants.TITLE_XLARGE)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().onOverlay)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.item.metaLine().length > 0) {
            Text(this.item.metaLine())
              .fontSize(ThemeConstants.LABEL_SMALL)
              .fontColor(this.colors().onOverlayMuted)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        // 右侧让出分页圆点的位置（圆点在右下角，标题不该压上去）
        .padding({ left: ThemeConstants.PAGE_PADDING, right: TvMode.sz(64), bottom: TvMode.sz(20) })
        .width('100%')

        /*
         * 焦点态的**可见性补强**（电视必需）。
         *
         * 问题（v1001074 TCL 实测）：横幅原来只有"品牌外发光 + 1.008 放大"两种反馈，
         * 而它是整屏宽元素 —— 发光被屏幕边缘裁掉、1.008 在 3 米观距下完全看不出来。
         * 用户从页签按下键后，屏幕上**没有任何东西看起来获得了焦点**，
         * 接着按左右会莫名其妙地换推荐位、按确定会突然跳进详情页。
         *
         * 现在补两层明确信号（都用 opacity 常驻挂载，绝不用 if 增删子树 ——
         * 本平台焦点系统对子树增删极敏感，见 JellyfinImage 的教训）：
         *  1. 内缩的品牌描边：画在横幅内侧 8vp 处，不会像贴边描边那样给整屏套框；
         *  2. 右下角「查看详情」提示胶囊：告诉用户确定键会做什么。
         *
         * 这两层都**不挂 `.animation()`**：带动画的 opacity 在本平台会停在中间值
         * （TCL 实测：从压栈页返回后，胶囊长期停在半透明、文字发灰，
         * 而同一时刻描边已在正确的不透明度上）。焦点显隐要的是"立刻看得见"，
         * 本来也不需要 160ms 过渡。
         */
        Column()
          .width('100%')
          .height('100%')
          .padding(TvMode.sz(8))
          .opacity(this.focused ? 1 : 0)
          .hitTestBehavior(HitTestMode.None)
          .border({
            width: TvMode.focusRingWidth(),
            color: this.colors().brandPrimary,
            radius: TvMode.sz(14)
          })

        Row() {
          Row({ space: TvMode.sz(6) }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(ThemeConstants.ICON_SMALL)
              .fontColor([this.colors().onBrand])
            Text($r('app.string.action_view_detail'))
              .fontSize(ThemeConstants.META_SMALL)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().onBrand)
          }
          .padding({
            left: TvMode.sz(12),
            right: TvMode.sz(14),
            top: TvMode.sz(6),
            bottom: TvMode.sz(6)
          })
          .backgroundColor(this.colors().brandPrimary)
          .borderRadius(TvMode.sz(20))
        }
        .width('100%')
        // 停在分页圆点上方（圆点 bottom=12、高 6），两者不打架
        .padding({ right: ThemeConstants.PAGE_PADDING, bottom: TvMode.sz(30) })
        .justifyContent(FlexAlign.End)
        .opacity(this.focused ? 1 : 0)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height(this.bannerHeight)
    .padding(0)
    .backgroundColor(Color.Transparent)
    // 自定义子节点的 Button 需要显式 focusable,否则遥控器进不了横幅(同 MediaCard)
    .focusable(true)
    // 显式焦点锚点（任务#1560 审计交付）：id 含推荐位序号，Swiper 预加载相邻页也不会重号
    .id('hero-banner-' + this.ordinal)
    // 横幅是**全宽**元素：在它四周画 4vp 焦点描边会贴着屏幕边沿绕一整圈，
    // 观感像给整屏套了个蓝框（TCL 实机截图实锤）。改用"品牌外发光 + 极轻放大"：
    // 光标在横幅上时画面整体亮一档，既有反馈又不切割画面。
    .shadow(this.focused
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor, 40)
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    .scale({ x: this.focused ? 1.008 : 1, y: this.focused ? 1.008 : 1 })
    .animation({ duration: 180, curve: Curve.EaseOut })
    .onFocus(() => {
      this.focused = true;
    })
    .onBlur(() => {
      this.focused = false;
    })
    .onClick(() => {
      this.onOpenDetail(this.item);
    })
    .onKeyEvent((event: KeyEvent) => {
      if (!TvMode.isKeyPress(event)) {
        return;
      }
      if (TvMode.handleConfirmKey(event, () => {
        this.onOpenDetail(this.item);
      })) {
        event.stopPropagation();
      } else if (event.keyCode === TvMode.KEY_DPAD_LEFT) {
        // 聚焦在横幅上时左右键=换推荐位（与滑动同义），不再让焦点跳到页面外
        this.controller.showPrevious();
        event.stopPropagation();
      } else if (event.keyCode === TvMode.KEY_DPAD_RIGHT) {
        this.controller.showNext();
        event.stopPropagation();
      }
    })
  }
}

/** 异步加载 HeroBanner 数据的状态容器 */
@Component
export struct HeroBannerLoader {
  onBannerTap: () => void = () => {};

  /**
   * 展示几条推荐。
   *
   * 为什么是 6 条而不是 1 条：需求要"滑动切换推荐作品"，至少得够滑几下；
   * 也不宜太多 —— 每条背景图都要下载，而这是首页首屏最贵的一批图。
   */
  private static readonly SLIDE_COUNT: number = 6;

  @State private items: MediaItem[] = [];
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';

  aboutToAppear(): void {
    this.loadBanner();
  }

  private async loadBanner(): Promise<void> {
    this.status = UiState.LOADING;
    const query: ItemsQueryOptions = new ItemsQueryOptions();
    query.includeItemTypes = 'Movie,Series';
    query.limit = HeroBannerLoader.SLIDE_COUNT;
    query.sortBy = 'Random';
    query.fields = 'Overview,CommunityRating,RunTimeTicks,ProductionYear,Genres,BackdropImageTags';
    // 本地随机抽样：不让服务端执行 SortBy=Random。
    // 原因见 `ItemsQueryOptions.randomSamplePoolSize` —— 服务端那个比较器不自洽，
    // 会随机抛 400，表现就是"首页推荐偶尔整个消失"。
    query.randomSamplePoolSize = 60;
    const raw: string = await JellyfinNative.queryItems(query.toJson());
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      // 走到这里已经是异常路径（没了服务端 Random 排序，理论上不该再有 400）。
      // 仍然保留一次同参数重试：网络抖动、服务端重启之类的瞬时失败也能自愈，
      // 不必等用户下拉刷新 —— 推荐位消失一整轮是很显眼的回归。
      const retryRaw: string = await JellyfinNative.queryItems(query.toJson());
      const retry: NativeResult = JellyfinNative.parseResult(retryRaw);
      if (!retry.ok) {
        hilog.warn(HERO_DOMAIN, HERO_TAG,
          'loadBanner failed twice: code=%{public}d msg=%{public}s', retry.code, retry.message);
        this.status = UiState.ERROR;
        this.errorMsg = retry.message.length > 0 ? retry.message : '加载失败';
        return;
      }
      this.applyItems(retry);
      return;
    }
    this.applyItems(result);
  }

  /**
   * 把查询结果落成横幅数据。
   *
   * 只保留**有横图（Backdrop）**的条目 —— 否则滑到那一条是纯色块，观感很差。
   * 注意：本地抽样池（60 条）里可能含少量无横图条目，抽样后剩几条就展示几条，
   * 不再回补 —— 回补需要再发请求，而"少一条"远好过"多一次网络往返"。
   */
  private applyItems(result: NativeResult): void {
    const rawItems: Object[] = JsonUtil.extractItems(result.data);
    const keep: MediaItem[] = [];
    for (let i = 0; i < rawItems.length; i++) {
      const item: MediaItem = MediaItem.fromJson(rawItems[i]);
      if (item.id.length > 0 && item.backdropTag.length > 0) {
        keep.push(item);
      }
    }
    if (keep.length === 0) {
      hilog.warn(HERO_DOMAIN, HERO_TAG, 'no items with backdrop in %{public}d candidates',
        rawItems.length);
      this.items = [];
      this.status = UiState.ERROR;
      this.errorMsg = '暂无推荐内容';
      return;
    }
    this.items = keep;
    this.status = UiState.SUCCESS;
  }

  build() {
    HeroBanner({
      items: this.items,
      status: this.status,
      errorMsg: this.errorMsg
    })
  }
}
