import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { MediaItem } from '../models/MediaItem';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JellyfinImage } from './JellyfinImage';

/**
 * 媒体库瓦片 —— 文案与描边对齐 mybooks_ohos 的封面瓦片规格。
 *
 * - 库封面用**横版 16:9**（电视 240×135vp，对齐 Jellyfin TV 首页"我的媒体"大瓦片；
 *   原 120×110 近方形在 3 米观距下存在感不足），圆角用 `cover_radius`(8vp)、
 *   并加 0.5vp hairline 描边（参考项目"轻卡片"约定：浅色封面靠细描边站住）；
 * - 标题 13fp / Medium / `text_primary` / 行高 18 / 最多 2 行（原 12fp、1 行）。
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

  build() {
    // 根用 `Button`：ArkUI-X 的 Android 引擎只把真实控件登记为焦点目标，
    // 显式 `focusable(true)` 的容器（Row/Column）不登记，遥控器焦点进不来（见 MediaCard 同处注释）
    Button({ type: ButtonType.Normal, stateEffect: false }) {
    Column({ space: TvMode.sz(6) }) {
      Stack() {
        JellyfinImage({
          url: this.item.imageUrl(400, 'Primary'),
          imgWidth: ThemeConstants.LIBRARY_TILE_WIDTH,
          imgHeight: ThemeConstants.LIBRARY_TILE_IMAGE_HEIGHT,
          cornerRadius: ThemeConstants.COVER_RADIUS,
          placeholderIcon: 'library'
        })
      }
      .width(ThemeConstants.LIBRARY_TILE_WIDTH)
      .height(ThemeConstants.LIBRARY_TILE_IMAGE_HEIGHT)
      .borderRadius(ThemeConstants.COVER_RADIUS)
      .border({ width: 0.5, color: this.colors().divider })
      Text(this.item.name)
        .fontSize(ThemeConstants.META_MEDIUM)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().textPrimary)
        .lineHeight(TvMode.sz(18))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width(ThemeConstants.LIBRARY_TILE_WIDTH)
        .textAlign(TextAlign.Start)
    }
    .width(ThemeConstants.LIBRARY_TILE_WIDTH)
    }
    .width(ThemeConstants.LIBRARY_TILE_WIDTH)
    .padding(0)
    .backgroundColor(Color.Transparent)
    .borderRadius(ThemeConstants.CARD_RADIUS)
    // 可聚焦：遥控器光标要能停在媒体库瓦片上（TV 形态）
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
