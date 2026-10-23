import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { MediaItem } from '../models/MediaItem';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JellyfinImage } from './JellyfinImage';

const TITLE_LINE_HEIGHT: number = 18;
const META_LINE_HEIGHT: number = 15;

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
   */
  @Prop quickPlay: boolean = false;
  onQuickPlay: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 参考项目统一 0.7 宽高比（宽/高） */
  private posterHeight(): number {
    return Math.floor(this.cardWidth / ThemeConstants.POSTER_RATIO);
  }

  @Builder
  GridMode() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        JellyfinImage({
          url: this.item.imageUrl(300, 'Primary'),
          imgWidth: this.cardWidth,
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

        if (this.item.type.length > 0) {
          Text(this.item.typeLabel())
            .fontSize(ThemeConstants.BADGE_LABEL)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .backgroundColor(this.colors().badgeScrim)
            .borderRadius(5)
            .margin({ top: 5, right: 5 })
        }

        // 快捷继续播放：叠在封面中央的圆形按钮（点它直接起播，点卡片其它区域仍进详情页）。
        // 外层 Stack 用 Center 对齐覆盖整张封面 —— 外层 Stack 的 alignContent 是 TopEnd（给徽标用），
        // 直接放按钮会被摆到右上角。
        if (this.quickPlay) {
          Stack({ alignContent: Alignment.Center }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(26)
                .fontColor([this.colors().onBrand])
            }
            .width(56)
            .height(56)
            .backgroundColor(this.colors().brandPrimary)
            .shadow({ radius: 10, color: this.colors().shadowColor, offsetX: 0, offsetY: 3 })
            // 可聚焦：电视上「继续播放」是比进详情更常用的动作，要能单独选中
            .focusable(true)
            .stateStyles({
              focused: {
                .border({
                  width: TvMode.focusRingWidth(),
                  color: this.colors().textPrimary,
                  radius: 28
                })
              }
            })
            .onClick(() => {
              this.onQuickPlay();
            })
            // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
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
        }
      }
      .width(this.cardWidth)
      .height(this.posterHeight())
      .clip(true)
      .borderRadius(ThemeConstants.COVER_RADIUS)
      .border({ width: 0.5, color: this.colors().divider })

      Text(this.item.displayTitle())
        .fontSize(ThemeConstants.META_MEDIUM)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().textPrimary)
        .lineHeight(TITLE_LINE_HEIGHT)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.item.metaLine().length > 0) {
        Text(this.item.metaLine())
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().textTertiary)
          .lineHeight(META_LINE_HEIGHT)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width(this.cardWidth)
    .id(this.controlId)
    // 填满 GridItem 的高度，并使各部件从**顶部**开始排。
    //
    // 为什么必须这样（设备实测的 bug）：GridItem 的高度由
    // `MediaCollectionView.gridItemHeight()` 预留（= 海报高 + 60vp 文案区，实测 709px），
    // 而卡片本身是按内容收缩的 —— 标题只有一行时只有 659px。GridItem 对**高度不足的
    // 内容默认垂直居中**，于是那张卡上下各留 25px、飘在格子中间，同一行看起来参差不齐。
    // （`GridItemAttribute` 并没有提供任何垂直对齐方法，只有 rowStart/columnStart 这类
    //   跨格属性；`Grid.alignItems(GridItemAlignment.STRETCH)` 也解决不了 —— 同行格子
    //   本来就等高，没有可拉伸的对象。所以唯一可靠的办法是让卡片自己占满格子高度。）
    // 设成 `100%` 后：卡片高度 = 格子高度，海报贴顶，多出的空间留在底部。
    .height('100%')
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Start)
    // 按下变暗：点卡片要有即时的手感反馈（此前只有点击回调，视觉上毫无反应）
    // 可聚焦：遥控器 D-pad 需要光标落点，卡片不 focusable 时焦点进不了网格
    .focusable(true)
    .stateStyles({
      pressed: {
        .opacity(0.82)
      },
      // 焦点态 = 遥控器光标：品牌色描边，画在盒内（不撑大格子，整行不会抖）。
      // 宽度由 TvMode 决定：触屏设备为 0（描边消失），电视上 3vp。
      focused: {
        .border({
          width: TvMode.focusRingWidth(),
          color: this.colors().brandPrimary,
          radius: ThemeConstants.CARD_RADIUS
        })
      }
    })
    .onClick(() => {
      this.onTap();
    })
    .onFocus(() => {
      this.onFocused();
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

  @Builder
  ListMode() {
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
    .id(this.controlId)
    .padding(ThemeConstants.CARD_PADDING)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    // 可聚焦：列表视图同样要能用遥控器选中（网格视图早已支持）
    .focusable(true)
    .stateStyles({
      focused: {
        .border({
          width: TvMode.focusRingWidth(),
          color: this.colors().brandPrimary,
          radius: ThemeConstants.CARD_RADIUS
        })
      }
    })
    .onClick(() => {
      this.onTap();
    })
    .onFocus(() => {
      this.onFocused();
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
