import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { MediaItem } from '../models/MediaItem';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JellyfinImage } from './JellyfinImage';


/**
 * 剧集卡片 —— 详情页「季与集」区横滑列表的单元。
 *
 * 为什么不复用 `MediaCard`：`MediaCard` 的封面是 **2:3 海报**（电影/剧集/合集），
 * 而分集封面是 **16:9 剧照**，塞进海报卡会把剧照两侧裁掉，画面主体（人物、场景）经常被切走。
 * 分集还需要"上次看到哪"的续播进度条与"已看完"标记，这两者在海报卡里也放不下。
 *
 * 规格沿用 `MediaCard` 的语言：封面圆角 `COVER_RADIUS` + 0.5vp hairline 描边（防止浅色剧照
 * 融进页面底色）；已看完 = 右上角 `checkmark_circle_fill`；未看完 = 封面底部品牌色进度条；
 * 文案阶梯：标题 13 Medium `text_primary`（行高 18、最多 2 行）、元信息 11 `text_tertiary`（行高 15）。
 */
@Component
export struct EpisodeCard {
  @Prop item: MediaItem = new MediaItem();
  /**
   * 是否处于遥控器焦点。见 `MediaCard.focusedRing`：`stateStyles.focused` 在 ArkUI-X
   * 上只会加不会清，多张卡会同时亮框，所以焦点环改由 `onFocus`/`onBlur` 显式驱动。
   */
  @State private focusedRing: boolean = false;
  /** 卡片宽度；剧照高度按 16:9 由宽度推出 */
  @Prop cardWidth: number = 176;
  /** 焦点 id：详情页在分集列表重建后按它回焦 */
  @Prop controlId: string = '';
  onTap: (item: MediaItem) => void = (_item: MediaItem) => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 16:9 剧照高度 */
  private thumbHeight(): number {
    return Math.floor(this.cardWidth * 9 / 16);
  }

  build() {
    // 根用 `Button`：ArkUI-X 的 Android 引擎只把真实控件登记为焦点目标，
    // 显式 `focusable(true)` 的容器不登记（见 MediaCard 同处注释）
    Button({ type: ButtonType.Normal, stateEffect: false }) {
    Column({ space: TvMode.sz(6) }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        JellyfinImage({
          url: this.item.imageUrl(320, 'Primary'),
          imgWidth: this.cardWidth,
          imgHeight: this.thumbHeight(),
          cornerRadius: ThemeConstants.COVER_RADIUS
        })
        // 已看标记（右上）与观看进度（底部）都叠在剧照内
        Column() {
          Row() {
            Blank()
            if (this.item.isPlayed) {
              SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                .fontSize(ThemeConstants.TITLE_MEDIUM)
                .fontColor([this.colors().onOverlay])
            }
          }
          .width('100%')
          .padding({ right: 5, top: 5 })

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
      }
      .width(this.cardWidth)
      .height(this.thumbHeight())
      .clip(true)
      .borderRadius(ThemeConstants.COVER_RADIUS)
      .border({ width: 0.5, color: this.colors().divider })

      Text(this.item.displayTitle())
        .fontSize(ThemeConstants.META_MEDIUM)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().textPrimary)
        .lineHeight(TvMode.sz(18))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.item.metaLine().length > 0) {
        Text(this.item.metaLine())
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.colors().textTertiary)
          .lineHeight(TvMode.sz(15))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .width(this.cardWidth)
    .alignItems(HorizontalAlign.Start)
    }
    .width(this.cardWidth)
    .padding(0)
    .backgroundColor(Color.Transparent)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    .id(this.controlId)
    // 可聚焦：遥控器光标要能停在剧集卡上（电视形态）
    .focusable(true)
    .border({
      width: this.focusedRing ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: ThemeConstants.CARD_RADIUS
    })
    .scale({
      x: this.focusedRing ? TvMode.cardFocusScale() : 1,
      y: this.focusedRing ? TvMode.cardFocusScale() : 1
    })
    // 按下变暗：与 MediaCard 保持同一套按压反馈
    .stateStyles({
      pressed: {
        .opacity(0.82)
      }
    })
    .onFocus(() => {
      this.focusedRing = true;
    })
    .onBlur(() => {
      this.focusedRing = false;
    })
    .onClick(() => {
      this.onTap(this.item);
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap(this.item);
      })) {
        event.stopPropagation();
      }
    })
  }
}
