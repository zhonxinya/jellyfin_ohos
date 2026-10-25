import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { MediaItem } from '../models/MediaItem';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JellyfinImage } from './JellyfinImage';

/**
 * 媒体库瓦片 —— 对齐 Jellyfin TV 首页「我的媒体」大瓦片规格。
 *
 * - 横版 16:9（电视 240×135vp），**库名称叠在瓦片内部**（底部品牌 scrim 渐变 + 白字，
 *   Jellyfin 官方电视端同款），不再在瓦片下方单占一行标题 —— 首屏更紧凑、瓦片更完整；
 * - 无封面库的占位：JellyfinImage 的浅底 + 文件夹图标，叠上同款 scrim 与名称后
 *   观感是"设计过的空态"而不是秃灰盒（国产剧这类无艺术图的库不再是页面短板）；
 * - 圆角 `cover_radius`(8vp) + 0.5vp hairline 描边（参考项目"轻卡片"约定）。
 */
@Component
export struct LibraryTile {
  @Prop item: MediaItem = new MediaItem();
  onTap: () => void = () => {};
  /**
   * 是否处于遥控器焦点。见 `MediaCard.focusedRing`：`stateStyles.focused` 在 ArkUI-X
   * 上只会加不会清，多张卡会同时亮框，所以焦点环改由 `onFocus`/`onBlur` 显式驱动。
   */
  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 焦点环留白（环落在封面外侧，不压图）—— 与 MediaCard 同一套焦点语言 */
  private gutter(): number {
    return TvMode.focusGutter();
  }

  private innerWidth(): number {
    return ThemeConstants.LIBRARY_TILE_WIDTH - this.gutter() * 2;
  }

  private innerHeight(): number {
    return ThemeConstants.LIBRARY_TILE_IMAGE_HEIGHT - this.gutter() * 2;
  }

  build() {
    // 根用 `Button`：ArkUI-X 的 Android 引擎只把真实控件登记为焦点目标，
    // 显式 `focusable(true)` 的容器（Row/Column）不登记，遥控器焦点进不来（见 MediaCard 同处注释）
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Stack({ alignContent: Alignment.BottomStart }) {
        JellyfinImage({
          url: this.item.imageUrl(400, 'Primary'),
          imgWidth: this.innerWidth(),
          imgHeight: this.innerHeight(),
          cornerRadius: ThemeConstants.COVER_RADIUS,
          placeholderIcon: 'library'
        })
        // 底部压暗渐变：白字名称在亮图/浅占位上都读得清
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 180,
            colors: [
              ['#00000000', 0.5],
              [this.colors().posterScrim, 1.0]
            ]
          })
          .borderRadius(ThemeConstants.COVER_RADIUS)
        // 名称叠在瓦片内部左下角（Jellyfin TV 风格）
        Text(this.item.name)
          .fontSize(TvMode.sz(15))
          .fontWeight(FontWeight.Bold)
          .fontColor(this.colors().onOverlay)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ left: TvMode.sz(10), right: TvMode.sz(10), bottom: TvMode.sz(8) })
      }
      .width(this.innerWidth())
      .height(this.innerHeight())
      .borderRadius(ThemeConstants.COVER_RADIUS)
      .border({ width: 0.5, color: this.colors().divider })
    }
    .width(ThemeConstants.LIBRARY_TILE_WIDTH)
    .height(ThemeConstants.LIBRARY_TILE_IMAGE_HEIGHT)
    // 留白让焦点环画在瓦片外侧（见 gutter 说明）
    .padding(this.gutter())
    .backgroundColor(Color.Transparent)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    .border({
      width: this.focusedRing ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: ThemeConstants.CARD_RADIUS
    })
    .scale({
      x: this.focusedRing ? TvMode.cardFocusScale() : 1,
      y: this.focusedRing ? TvMode.cardFocusScale() : 1
    })
    // 与 MediaCard 同一套两态投影：静止轻投影 / 焦点品牌外发光
    .shadow(this.focusedRing
      ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor)
      : TvMode.restingCardShadow(this.colors().posterShadow))
    .animation({ duration: 180, curve: Curve.EaseOut })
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
      this.onTap();
    })
    // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
    .onKeyEvent((event: KeyEvent) => {
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap();
      })) {
        event.stopPropagation();
      }
    })
  }
}
