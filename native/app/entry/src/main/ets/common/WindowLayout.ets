import display from '@ohos.display';
import { ThemeConstants } from './ThemeConstants';

/**
 * Responsive layout helpers aligned with Flutter media_collection breakpoints.
 */
export class WindowLayout {
  static screenWidth(): number {
    try {
      const info: display.Display = display.getDefaultDisplaySync();
      const widthPx: number = info.width;
      const density: number = info.densityPixels > 0 ? info.densityPixels : 1;
      return Math.floor(widthPx / density);
    } catch (_e) {
      return 360;
    }
  }

  static gridColumns(width: number = WindowLayout.screenWidth()): number {
    if (width >= 700) {
      return 6;
    }
    if (width >= 500) {
      return 5;
    }
    if (width >= 400) {
      return 4;
    }
    if (width >= 300) {
      return 3;
    }
    return 2;
  }

  /**
   * 卡片宽度 = 可用宽度 / 列数。
   *
   * 留白与列间距必须与令牌**同源**：之前这里写死 `horizontalPad=32 / gap=12`，
   * 而 `MediaCollectionView` 真正渲染时用的是 `GRID_COLUMN_GAP`(10) 与 `PAGE_PADDING`，
   * 于是每张卡比格子窄 2vp，右侧留出一条对不齐的空档（电视 6 列时肉眼可见）。
   */
  static cardWidth(columns: number, width: number = WindowLayout.screenWidth()): number {
    const horizontalPad: number = ThemeConstants.PAGE_PADDING * 2;
    const gap: number = ThemeConstants.GRID_COLUMN_GAP;
    const usable: number = width - horizontalPad - (columns - 1) * gap;
    return Math.max(90, Math.floor(usable / columns));
  }
}
