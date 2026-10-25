import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { MediaItem } from '../models/MediaItem';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JellyfinImage } from './JellyfinImage';

/**
 * 标题/元信息行高。**必须跟着字号走**：字号放大而行高不变时，两行标题会互相压住
 * （电视上 13fp→18fp、行高 18→18 就是典型的糊成一团）。基准值取自手机，电视经 `sz` 放大。
 */
function titleLineHeight(): number {
  return TvMode.sz(18);
}
function metaLineHeight(): number {
  return TvMode.sz(15);
}

/** 封面上的「继续播放」圆钮尺寸（电视上要够大，遥控器才瞄得准） */
function quickPlaySize(): number {
  return TvMode.sz(56);
}

/**
 * 媒体卡片 —— 按 mybooks_ohos 的卡片语言重做。
 *
 * 栅格卡片（对应参考项目 `BookGridCard` 的"轻卡片"）：
 * - 无卡片底色、无内边距、无投影，封面直接坐在页面底色上；
 * - 封面宽高比 **0.7**（参考项目全站统一），圆角 8vp，并加 0.5vp hairline 描边，
 *   避免浅色封面融进页面底色；
 * - 类型徽标 9fp / Medium / 白字 / `#B3000000` 底 / 圆角 5 / 距顶右各 5vp；
 * - 文案阶梯：标题 13 Medium `text_primary`（行高 18、最多 2 行）、元信息 11 `text_tertiary`（行高 15）。
 * 列表卡片（对应参考项目 `BookListItem`）：卡片底 + 12vp 内边距 + 12vp 圆角，封面 64×92，
 * 标题 16 Medium，次级 13 `text_secondary`，元信息 12 `text_tertiary`，尾部 chevron 用系统符号。
 */
@Component
export struct MediaCard {
  @Prop item: MediaItem = new MediaItem();
  @Prop mode: string = 'grid';
  @Prop cardWidth: number = ThemeConstants.CARD_WIDTH;
  /** 供焦点控制器 requestFocus 使用的组件 id（列表页把初始焦点放到第一张卡片） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};
  /** 卡片获得焦点时回调：列表用它记住最后落点，从详情页返回后可原样恢复 */
  onFocused: () => void = () => {};
  /**
   * 卡片失去焦点时回调（电视端悬挂恢复用）。
   *
   * 为什么需要：官方文档明确 requestFocus「当帧生效、但会被下一帧组件树变化影响」——
   * 异步图片等状态更新重建子树时，刚落上的焦点会被引擎抖掉（onFocus→onBlur 紧邻，
   * 真机时间线实锤）。集合在 blur 后短暂观察：若没有其它卡片拿焦，说明焦点悬挂，
   * 补一次申请（见 MediaCollectionView.onCardBlurred）。
   */
  onBlurred: () => void = () => {};
  /**
   * UP 键边界逃逸（返回 true 表示已处理）。
   *
   * 为什么需要：媒体库页的分类页签/工具行在网格上方，但引擎方向键被
   * Refresh{Grid} 边界挡住，首行卡片 UP 上不去 —— 集合只在首行卡片上
   * 传 true（见 MediaCollectionView.onEscapeUp），其余行返回 false 交回引擎。
   */
  onUpPressed: () => boolean = () => false;
  /**
   * 长按（弹出条目操作菜单：播放/收藏/标记已看/加入播放列表）。
   *
   * 为什么要有它：媒体库里管理观看状态原来必须"进详情页 → 操作 → 返回"，
   * 这是与主流 Jellyfin 客户端最大的交互差距。默认空实现，老调用点不受影响。
   */
  onLongPress: () => void = () => {};
  /**
   * 是否显示"继续播放"快捷按钮（叠在封面中央）。
   *
   * 只有"继续观看 / 接下来"这类带进度的列表才需要：用户的目标是**接着看**，
   * 而不是先进详情页再点一次播放。默认关闭，其它列表的观感不受影响。
   *
   * 电视上的完整语义（仅本参数为 true 的卡片生效）：
   * - 圆钮只在卡片持有焦点时浮现（常驻的 78vp 实心圆会盖住小卡片近半封面）；
   * - 圆钮本身不参与焦点，确定键在卡片上直接快捷播放，详情页走菜单键里的「查看详情」。
   */
  @Prop quickPlay: boolean = false;
  onQuickPlay: () => void = () => {};
  /**
   * 是否处于遥控器焦点。
   *
   * 为什么不用 `stateStyles.focused`：ArkUI-X on Android 上它**只会加、不会清** ——
   * 实测一张卡片拿到焦点后，后续被 `requestFocus` 命中的卡片都会各自留一圈品牌色描边，
   * 媒体库 6 列时会同时亮 3~4 张卡的框，用户根本不知道光标在哪。
   * 改成 `onFocus`/`onBlur` 驱动的显式状态后，边框与放大都跟着真实焦点走。
   */
  @State private focusedRing: boolean = false;
  /** 快捷播放圆钮自身是否持有焦点（手机端触屏用不到；电视端圆钮不参与焦点） */
  @State private quickFocused: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * 焦点环留白：内容比可聚焦盒子内缩这么多，让 4vp 的环落在封面外侧。
   * 见 `TvMode.focusGutter` 的说明（美化前环直接压在封面上，像套了个画框）。
   */
  private gutter(): number {
    return TvMode.focusGutter();
  }

  /** 内容宽度（= 卡片宽 - 两侧留白）；封面的宽高都比它算，保证不溢出盒子 */
  private innerWidth(): number {
    return this.cardWidth - this.gutter() * 2;
  }

  /** 参考项目统一 0.7 宽高比（宽/高） */
  private posterHeight(): number {
    return Math.floor(this.innerWidth() / ThemeConstants.POSTER_RATIO);
  }

  @Builder
  GridMode() {
    // 根必须是 `Button` 而不是 `Column`：实测 ArkUI-X 的 Android 引擎里，
    // 显式 `focusable(true)` 的**容器**（Row/Column）不会被登记成可聚焦目标，
    // 遥控器焦点永远进不了网格（`focusControl.requestFocus` 对容器 id 返回 false）。
    // `Button` 这类真实控件可以；内容与尺寸完全沿用原来的 Column。
    Button({ type: ButtonType.Normal, stateEffect: false }) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        JellyfinImage({
          url: this.item.imageUrl(300, 'Primary'),
          imgWidth: this.innerWidth(),
          imgHeight: this.posterHeight(),
          cornerRadius: ThemeConstants.COVER_RADIUS
        })
        // 已看标记（左上）与观看进度（底部）都叠在封面内
        Column() {
          Row() {
            if (this.item.isPlayed) {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(ThemeConstants.TITLE_MEDIUM)
                .fontColor([this.colors().onOverlay])
            }
            Blank()
          }
          .width('100%')
          .padding({ left: 5, top: 5 })

          Blank()

          if (this.item.progress() > 0) {
            Row() {
              Row()
                .width(`${this.item.progress() * 100}%`)
                .height(3)
                .borderRadius(2)
                .backgroundColor(this.colors().brandPrimary)
            }
            .width('100%')
            .height(3)
            .borderRadius(2)
            .backgroundColor(this.colors().overlayControl)
            .margin({ left: 4, right: 4, bottom: 4 })
          }
        }
        .width('100%')
        .height('100%')

        if (this.item.hasTypeLabel()) {
          // 类型徽标"降噪"：美化前是每张卡都挂一块高对比深色实底，
          // 6 列铺满时整屏是小黑块，比封面还抢眼。现在收成细描边的半透明标签 ——
          // 信息还在，但视觉权重退到封面之下。
          Text(this.item.typeLabel())
            .fontSize(ThemeConstants.BADGE_LABEL)
            .fontWeight(FontWeight.Regular)
            .fontColor(this.colors().onOverlayMuted)
            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
            .backgroundColor(this.colors().badgeScrim)
            .borderRadius(4)
            .margin({ top: 6, right: 6 })
        }

        // 快捷继续播放：叠在封面中央的圆形按钮（点它直接起播，点卡片其它区域仍进详情页）。
        // 外层 Stack 用 Center 对齐覆盖整张封面 —— 外层 Stack 的 alignContent 是 TopEnd（给徽标用），
        // 直接放按钮会被摆到右上角。
        //
        // 电视上的差异（见 quickPlay 上的说明）：
        // - **仅焦点态可见**：78vp 的实心圆常驻会盖住小卡片近半封面，改为卡片聚焦时才浮现；
        // - **不单独抢焦点**（`focusable(false)`）：圆钮可聚焦时，网格里的 DOWN 会被
        //   卡片中央的圆钮截走，纵向导航要多按一次才能到下一行；
        // - 确定键在电视上直接快捷播放（见 GridMode 根部 onKeyEvent），圆钮只是视觉提示。
        //
        // 为什么用 opacity 切换而不是 `if` 条件创建（v1001038 实锤）：**焦点态瞬间创建
        // 子树会扰动焦点** —— 焦点落到卡片 → onFocus 置 focusedRing → 新建圆钮子树 →
        // 引擎把焦点从卡片上挤掉 → onBlur 收起子树并销毁 → 悬挂焦点，卡片环消失、
        // 方向键与确定键全部失灵（继续观看页 1001035~1001038 每次必现）。
        // 圆钮子树常驻挂载、只动透明度后，焦点态不再伴随任何节点增删。
        // 电视无触摸，隐藏的圆钮不会拦截按键；触屏端永远 opacity 1（与旧行为一致）。
        if (this.quickPlay) {
          Stack({ alignContent: Alignment.Center }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(TvMode.sz(26))
                .fontColor([this.colors().onBrand])
            }
            .width(quickPlaySize())
            .height(quickPlaySize())
            .backgroundColor(this.colors().brandPrimary)
            .shadow({ radius: 10, color: this.colors().shadowColor, offsetX: 0, offsetY: 3 })
            // 手机上保留独立可聚焦（触屏设备焦点环不出现，无视觉影响）；
            // 电视上不可聚焦，理由见上方注释
            .focusable(!TvMode.isTv())
            .border({
              width: this.quickFocused ? TvMode.focusRingWidth() : 0,
              color: this.colors().textPrimary,
              radius: quickPlaySize() / 2
            })
            .onFocus(() => {
              this.quickFocused = true;
            })
            .onBlur(() => {
              this.quickFocused = false;
            })
            .onClick(() => {
              this.onQuickPlay();
            })
            // 遥控器确定键：手机端不会收到（圆钮在电视上不可聚焦）
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                this.onQuickPlay();
              })) {
                event.stopPropagation();
              }
            })
          }
          .width('100%')
          .height('100%')
          .opacity(TvMode.isTv() && !this.focusedRing && !this.quickFocused ? 0 : 1)
          // 不加 .animation（v1001042 隔离实验）：聚焦触发的 opacity 动画疑似导致
          // 引擎立刻夺走焦点（onFocus→onBlur 紧邻，1001040 时间线实锤）。先去动画验证。
        }
      }
      .width(this.innerWidth())
      .height(this.posterHeight())
      .clip(true)
      .borderRadius(ThemeConstants.COVER_RADIUS)
      .border({ width: 0.5, color: this.colors().divider })

      Text(this.item.displayTitle())
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontWeight(FontWeight.Medium)
        // 焦点态标题转为品牌色：电视上除了描边之外的第二个"光标在我这"的线索，
        // 3 米观距下比单纯一圈描边更容易被扫到（只换颜色，不增删节点，不扰动焦点）
        .fontColor(this.focusedRing ? this.colors().brandPrimary : this.colors().textPrimary)
        .lineHeight(titleLineHeight())
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.item.metaLine().length > 0) {
        Text(this.item.metaLine())
          .fontSize(ThemeConstants.LABEL_SMALL)
          // 元信息用次级文字色而不是三级：三级在电视 3 米观距下基本读不出来
          .fontColor(this.colors().textSecondary)
          .lineHeight(metaLineHeight())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width(this.innerWidth())
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
    }
    .width(this.cardWidth)
    // 填满 GridItem 的高度：GridItem 对**高度不足**的内容默认垂直居中，卡片会飘在格子中间、
    // 同行参差不齐（GridItemAttribute 没有垂直对齐方法，Grid.alignItems 也解决不了）。
    .height('100%')
    // 焦点环留白：环画在盒子的边框位置，这层 padding 让它落在封面之外（见 gutter 说明）
    .padding(this.gutter())
    .backgroundColor(Color.Transparent)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    .id(this.controlId)
    // 按下变暗：点卡片要有即时的手感反馈（此前只有点击回调，视觉上毫无反应）
    // 可聚焦：遥控器 D-pad 需要光标落点，卡片不 focusable 时焦点进不了网格
    .focusable(true)
    // 焦点态 = 遥控器光标：品牌色描边 + 轻微放大（见 focusedRing 的说明）。
    // 描边画在盒内（不撑大格子，整行不会抖）；放大是渲染变换，不改布局。
    .border({
      width: this.focusedRing ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: ThemeConstants.CARD_RADIUS
    })
    // 焦点态放大（v1001048 曾摘除做隔离实验，已证伪并恢复：真正的夺焦源是
    // JellyfinImage 图片到位时的分支重建，见 JellyfinImage.build 注释）
    .scale({
      x: this.focusedRing ? TvMode.cardFocusScale() : 1,
      y: this.focusedRing ? TvMode.cardFocusScale() : 1
    })
    // 投影分两态（影院级深色的关键一层）：
    // - 静止：`posterShadow` 轻投影，把封面从近纯黑底色上托起来，整排卡片才有厚度；
    // - 焦点：品牌色外发光（电视），让光标在 6 列网格里一眼可辨。
    // 注意 .animation 只作用于它之前声明的属性（宽高/边框/缩放/投影），
    // 聚焦态依旧零节点增删 —— 不会触发 v1001052 那类焦点抖动。
    .shadow(this.focusedRing
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
      : TvMode.restingCardShadow(this.colors().posterShadow))
    .animation({ duration: 180, curve: Curve.EaseOut })
    // 按下变暗：点卡片要有即时的手感反馈
    .stateStyles({
      pressed: {
        .opacity(0.82)
      }
    })
    .onClick(() => {
      this.onTap();
    })
    .onFocus(() => {
      this.focusedRing = true;
      this.onFocused();
    })
    .onBlur(() => {
      this.focusedRing = false;
      this.onBlurred();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）。
    // 电视上的例外：「继续观看」类卡片（quickPlay=true）确定键直接快捷播放 ——
    // 续播是这个场景下用户的主操作（对齐主流电视端 Jellyfin/Netflix），
    // 详情页改由菜单键（=长按）里的「查看详情」进入。
    .onKeyEvent((event: KeyEvent) => {
      if (event.type === KeyType.Down && event.keyCode === TvMode.KEY_DPAD_UP
        && this.onUpPressed()) {
        event.stopPropagation();
        return;
      }
      if (TvMode.handleConfirmKey(event, () => {
        if (TvMode.isTv() && this.quickPlay) {
          this.onQuickPlay();
        } else {
          this.onTap();
        }
      })) {
        event.stopPropagation();
      } else if (TvMode.handleMenuKey(event, () => {
        this.onLongPress();
      })) {
        event.stopPropagation();
      }
    })
    .gesture(LongPressGesture({ repeat: false, duration: 500 })
      .onAction(() => {
        this.onLongPress();
      }))
  }

  @Builder
  ListMode() {
    // 同 GridMode：可聚焦目标必须是 `Button` 这类真实控件，容器不登记焦点
    Button({ type: ButtonType.Normal, stateEffect: false }) {
    Row({ space: 12 }) {
      JellyfinImage({
        url: this.item.imageUrl(128, 'Primary'),
        imgWidth: ThemeConstants.LIST_THUMB_WIDTH,
        imgHeight: ThemeConstants.LIST_THUMB_HEIGHT,
        cornerRadius: ThemeConstants.COVER_RADIUS
      })
      Column({ space: 4 }) {
        Text(this.item.displayTitle())
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.item.metaLine().length > 0) {
          Text(this.item.metaLine())
            .fontSize(ThemeConstants.META_MEDIUM)
            .fontColor(this.colors().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        if (this.item.progress() > 0) {
          Progress({ value: this.item.progress() * 100, total: 100, type: ProgressType.Linear })
            .width('100%')
            .height(4)
            .color(this.colors().brandPrimary)
            .backgroundColor(this.colors().surfacePressed)
            .margin({ top: 6 })
            .borderRadius(2)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor([this.colors().textTertiary])
    }
    .width('100%')
    }
    .width('100%')
    // 列表卡片的视觉（底色/内边距/圆角）挂在 Button 上：外层 Button 才是被点击与聚焦的盒子
    .padding(ThemeConstants.CARD_PADDING)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    .id(this.controlId)
    // 可聚焦：列表视图同样要能用遥控器选中（网格视图早已支持）
    .focusable(true)
    // 焦点边框同样由显式状态驱动（见 focusedRing 的说明）
    .border({
      width: this.focusedRing ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: ThemeConstants.CARD_RADIUS
    })
    // 与网格卡片同一套两态投影：静止轻投影 / 焦点品牌外发光
    .shadow(this.focusedRing
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
      : TvMode.restingCardShadow(this.colors().posterShadow))
    .animation({ duration: 180, curve: Curve.EaseOut })
    .onClick(() => {
      this.onTap();
    })
    .onFocus(() => {
      this.focusedRing = true;
      this.onFocused();
    })
    .onBlur(() => {
      this.focusedRing = false;
      this.onBlurred();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap();
      })) {
        event.stopPropagation();
      } else if (TvMode.handleMenuKey(event, () => {
        this.onLongPress();
      })) {
        event.stopPropagation();
      }
    })
    .gesture(LongPressGesture({ repeat: false, duration: 500 })
      .onAction(() => {
        this.onLongPress();
      }))
  }

  build() {
    if (this.mode === 'list') {
      this.ListMode()
    } else {
      this.GridMode()
    }
  }
}
