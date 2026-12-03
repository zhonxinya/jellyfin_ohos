/**
 * 设计令牌（Design Tokens）——对齐 mybooks_ohos 的视觉语言。
 *
 * 参考项目 `/vol1/home/zhonxinya/workspace/mybooks_ohos` 的令牌分三层：
 *   1. `resources/base|dark/element/color.json` —— 27 个同名颜色，靠资源限定词目录自动切换明暗；
 *   2. `resources/base/element/float.json` —— 13 个尺寸令牌（明暗通用，无 dark 版本）；
 *   3. 组件内字面量 —— 字号、阴影、图标尺寸。
 *
 * 本工程保留了「运行时可切换主题 + 强调色」的既有架构（`AppViewModel.themeMode/accent`），
 * 因此这里把参考项目的角色名做成运行时可解析的令牌：`ThemeColors` 同时提供
 *   - 参考项目词汇（pageBackground / cardBackground / textPrimary / brandPrimary / …）；
 *   - 旧词汇（background / surface / onSurface / primary / onSurfaceVariant / …）作为**弃用别名**，
 *     取值与参考项目词汇一致，保证既有页面无需改动即可切换到新视觉。
 * 资源层（color.json / float.json）同步维护同一套名字，供后续迁移到 `$r('app.color.*')` 的组件使用。
 */

import { DeviceForm } from './DeviceForm';

export type ThemeMode = 'system' | 'light' | 'dark';
export type ThemeAccent = 'ocean' | 'jade' | 'amber' | 'coral';

/**
 * 调色板。字段名 = 参考项目 `app.color.*` 令牌名（驼峰化）。
 */
export class ThemeColors {
  // ── 参考项目词汇（推荐使用）────────────────────────────────────────────
  /**
   * 页面底色：浅 #F1F3F5 / 深 #0B0D11。
   *
   * 深色值在「影院级深色」这一轮压深了一档（原 #121417）：电视端整屏面积大、
   * 观距 3 米，底色越接近纯黑，海报与剧照的发光感越强（Netflix / Jellyfin TV 同款做法）。
   * 压深后必须靠 `elevatedSurface` / `cardBackground` 拉开层次，否则面板会糊成一片。
   */
  pageBackground: string = '#0B0D11';
  /** 卡片与顶栏底色：浅 #FFFFFF / 深 #15181E */
  cardBackground: string = '#15181E';
  /**
   * 抬升面（深色 #1B1F27 / 浅色 #FFFFFF）—— 压在 `cardBackground` 之上的第二层次：
   * 抽屉、顶栏内的选中 pill、信息面板、卡片内嵌块。缺了它，深色主题只有「页面底」和
   * 「卡片」两级，层级一深就显得平。
   */
  elevatedSurface: string = '#1B1F27';
  /** 品牌色（强调色）：浅 #007DFF / 深 #4DA3FF */
  brandPrimary: string = '#4DA3FF';
  /** 品牌色浅底（次级按钮/标签底）：浅 #E6F2FF / 深 #14324D */
  brandPrimaryLight: string = '#14324D';
  /** 品牌色按下态 */
  brandPrimaryPressed: string = '#7AB8FF';
  /** 品牌色浅底按下态 */
  brandPrimaryLightPressed: string = '#0F2438';
  /** 主文字 */
  textPrimary: string = '#F2F4F7';
  /**
   * 次级文字（标题副行、作者）。
   *
   * 深色值从 `#99E8EAED`（≈60% 白）改为**实色** `#AAB4C2`：半透明白叠在深底上，
   * 电视 3 米观距 + 面板高频压缩后基本糊成灰色，元信息几乎读不出来（美化前的
   * 媒体库截图实锤：`2013 · 6.8 分` 一行要凑近才看得清）。
   */
  textSecondary: string = '#AAB4C2';
  /** 三级文字（元信息、提示） */
  textTertiary: string = '#79828F';
  /** 0.5vp 分隔线颜色 */
  divider: string = '#1FFFFFFF';
  /** 品牌色之上的文字：浅 #FFFFFF / 深 #0A0A0A */
  onBrand: string = '#0A0A0A';
  /** 卡片/行按下态底色 */
  surfacePressed: string = '#2A2E34';
  /** 未选中 chip 按下态 */
  chipBackgroundPressed: string = '#22262B';
  /** 错误（危险操作） */
  error: string = '#FF6B54';
  /** 错误浅底（危险按钮底） */
  errorLight: string = '#3A1B14';
  /** 错误浅底按下态 */
  errorLightPressed: string = '#4A231A';
  /** 成功 */
  success: string = '#7BD474';
  /** 成功浅底 */
  successLight: string = '#16301A';
  /** 警告 */
  warning: string = '#F0B860';
  /** 警告浅底 */
  warningLight: string = '#3A2E15';
  /** 主按钮投影 */
  buttonShadow: string = '#40000000';
  /** 卡片/抽屉/浮层投影（明暗两套强度不同，浅色下需要更淡才不脏） */
  shadowColor: string = '#66000000';
  /**
   * 海报/瓦片**常驻**抬升投影。
   *
   * 与 `shadowColor` 的区别：那是焦点态才挂的重投影；这一层是静止状态就有的轻投影，
   * 作用是把卡片从近乎纯黑的页面底色上「托」起来。没有它，深色主题下海报是贴纸感，
   * 一排卡片看起来像被裁进底色里。
   */
  posterShadow: string = '#B3000000';
  /** 海报占位色（首字块） */
  coverPlaceholder: string = '#4DA3FF';
  /** 海报占位底 */
  coverPlaceholderBg: string = '#FF2A2D31';
  /** 未读徽标底 */
  unreadBackground: string = '#14324D';
  /** 封面色渐变终点（详情页 hero 渐变用） */
  brandGradientEnd: string = '#121417';

  // ── 旧词汇（弃用别名，取值同上；新代码请使用上面的名字）──────────────
  /** @deprecated 用 pageBackground */
  background: string = '#121417';
  /** @deprecated 用 cardBackground */
  surface: string = '#1C1F24';
  /** @deprecated 用 surfacePressed */
  surfaceElevated: string = '#2A2E34';
  /** @deprecated 用 surfacePressed */
  surfaceContainerHighest: string = '#2A2E34';
  /** @deprecated 用 brandPrimary */
  primary: string = '#4DA3FF';
  /** @deprecated 用 textPrimary */
  onSurface: string = '#E8EAED';
  /** @deprecated 用 textSecondary */
  onSurfaceVariant: string = '#99E8EAED';
  /** @deprecated 用 onBrand */
  onPrimary: string = '#0A0A0A';
  /** @deprecated 用 divider */
  outline: string = '#33E8EAED';
  /** @deprecated 用 errorLight */
  destructive: string = '#3A1B14';
  /** @deprecated 用 divider */
  progressTrack: string = '#3A3A3A';

  // ── 海报/浮层专用（不随明暗翻转的叠加色）──────────────────────────────
  //
  // ⚠️ 8 位 hex 必须写成 **`#AARRGGBB`（透明度在前）**，这是 ArkUI 的格式约定
  // （见 `@ohos.arkui` ResourceColor 文档：`'#aarrggbb'`）。
  // 这一族 token 曾经按 `#RRGGBBAA` 写（透明度在后），后果是：
  //  - `#FFFFFF33` 被解析成 alpha=FF/色=#FFFF33 → **不透明的亮黄色**（播放器底部按钮实测 (255,255,51)）；
  //  - `#000000CC` 被解析成 alpha=00 → **完全透明**（播放器的顶部/底部渐变遮罩整条失效）。
  // 设备实测（截图像素采样）确认后统一按 ARGB 修正，语义与注释保持一致。
  onOverlay: string = '#FFFFFF';
  /** 70% 白（次级文字/弱图标） */
  onOverlayMuted: string = '#B3FFFFFF';
  /** 53% 黑（轻遮罩） */
  scrim: string = '#88000000';
  /** 80% 黑（画面渐变压暗） */
  scrimHeavy: string = '#CC000000';
  /** 20% 白（画面上的控件底：圆形按钮/工具按钮） */
  overlayControl: string = '#33FFFFFF';
  /** 40% 黑（覆盖层面板底） */
  overlayControlStrong: string = '#66000000';
  posterScrim: string = '#61000000';
  posterGradientStart: string = '#9E000000';
  /** 图片上的格式徽标底（参考项目用 #B3000000） */
  badgeScrim: string = '#B3000000';
  /** 视频底色（播放器黑底，与明暗主题无关） */
  videoBackground: string = '#000000';
}

/**
 * 尺寸/排版令牌（对应参考项目 `app.float.*`，明暗通用）。
 *
 * ⚠️ 这些令牌是**按形态取值**的（`static get`），不是常量：
 * 手机基准值 → 电视上返回放大后的值。原因是电视的逻辑画布是 1280×720vp、
 * 观距约 3 米，手机那套 14vp 正文在这个观距下根本读不清
 * （《通用应用UX体验标准》：智慧屏字号最小 14vp、推荐 ≥16vp、正文 22–26vp）。
 *
 * 用 getter 而不是给页面加参数，是为了让**全站调用点一行都不用改**：
 * `ThemeConstants.BODY_MEDIUM` 在手机上仍是 14，在电视上自动变 20。
 * 形态判定走 `DeviceForm`（零依赖模块），因此本文件不会与 `TvMode` 形成循环引用。
 *
 * 新增令牌的约定：写成 `px(手机值, 电视值)` 两个参数并列，
 * 电视值按"字号 ≈ 手机 × 1.4、间距/高度 ≈ × 1.6–1.8"取值。
 */
export class ThemeConstants {
  /** 形态取值：手机返回 `phone`，电视返回 `tv` */
  private static px(phone: number, tv: number): number {
    return DeviceForm.isTv() ? tv : phone;
  }

  // ── 间距与圆角 ──────────────────────────────────────────────────────
  /** 页面左右留白。电视 32vp：既让开过扫描（overscan）裁切区，也给出 3 米观距的呼吸感 */
  static get PAGE_PADDING(): number { return ThemeConstants.px(16, 32); }
  /** 卡片内边距 */
  static get CARD_PADDING(): number { return ThemeConstants.px(12, 18); }
  /** 卡片圆角 */
  static get CARD_RADIUS(): number { return ThemeConstants.px(12, 16); }
  /** 封面圆角 */
  static get COVER_RADIUS(): number { return ThemeConstants.px(8, 12); }
  /** chip 圆角 */
  static get CHIP_RADIUS(): number { return ThemeConstants.px(10, 12); }
  /** 按钮/输入框圆角（与卡片对齐，避免胶囊观感） */
  static get BUTTON_RADIUS(): number { return ThemeConstants.px(12, 16); }
  /** 徽标圆角 */
  static get BADGE_RADIUS(): number { return ThemeConstants.px(10, 12); }

  // ── 高度与尺寸 ──────────────────────────────────────────────────────
  /** 顶栏高度 */
  static get TOP_BAR_HEIGHT(): number { return ThemeConstants.px(56, 76); }
  /** 底部标签栏高度（电视 80：图标 28 + 文字 15 + 上下留白，且远离屏幕下沿） */
  static get TAB_BAR_HEIGHT(): number { return ThemeConstants.px(56, 80); }
  /** 列表行高度 */
  static get LIST_ITEM_HEIGHT(): number { return ThemeConstants.px(108, 140); }
  /** 按钮高度 */
  static get BUTTON_HEIGHT(): number { return ThemeConstants.px(48, 60); }
  /** 紧凑按钮/搜索框高度 */
  static get BUTTON_HEIGHT_COMPACT(): number { return ThemeConstants.px(40, 52); }
  /** 圆形图标按钮尺寸（电视 52：满足智慧屏"光标交互 ≥2.5cm"的落点要求） */
  static get ICON_BUTTON_SIZE(): number { return ThemeConstants.px(40, 52); }
  /** chip 高度 */
  static get CHIP_HEIGHT(): number { return ThemeConstants.px(34, 44); }
  /** 表单输入框高度 */
  static get INPUT_HEIGHT(): number { return ThemeConstants.px(44, 56); }
  /** 表单多行输入高度 */
  static get TEXTAREA_HEIGHT(): number { return ThemeConstants.px(90, 120); }

  // ── 海报与栅格 ──────────────────────────────────────────────────────
  /** 海报宽高比（宽/高），参考项目全站统一 0.7 —— 不随形态变化 */
  static readonly POSTER_RATIO: number = 0.7;
  /** 列表缩略图 */
  static get LIST_THUMB_WIDTH(): number { return ThemeConstants.px(64, 84); }
  static get LIST_THUMB_HEIGHT(): number { return ThemeConstants.px(92, 118); }
  /** 独立封面瓦片 */
  static get COVER_TILE_WIDTH(): number { return ThemeConstants.px(100, 140); }
  static get COVER_TILE_HEIGHT(): number { return ThemeConstants.px(140, 196); }
  /** 详情页 hero 封面 */
  static get DETAIL_POSTER_WIDTH(): number { return ThemeConstants.px(120, 160); }
  static get DETAIL_POSTER_HEIGHT(): number { return ThemeConstants.px(170, 226); }
  /** 横向轨道封面 */
  static get RAIL_POSTER_WIDTH(): number { return ThemeConstants.px(110, 150); }
  static get RAIL_POSTER_HEIGHT(): number { return ThemeConstants.px(154, 210); }
  /** 栅格列数（电视 6 列：1280vp 宽下每张 189vp，与主流电视端媒体库密度一致） */
  static get GRID_COLUMNS(): number { return ThemeConstants.px(3, 6); }
  static get GRID_COLUMN_GAP(): number { return ThemeConstants.px(10, 16); }
  /**
   * 网格行间距（电视 28）。
   *
   * 电视上每格是「海报（≈258vp）+ 两行标题 + 元信息」的整块，行间只留 20vp 时
   * 上一行的元信息几乎贴住下一行海报顶边（TCL 1080p 实机截图实锤）——
   * 电视画布只有 720vp 高、观距 3 米，行间留白不足会让整屏显得拥挤。
   */
  static get GRID_ROW_GAP(): number { return ThemeConstants.px(14, 28); }
  /** 列表项间距 */
  static get LIST_SPACE(): number { return ThemeConstants.px(8, 12); }
  /** 卡片纵向堆叠间距 */
  static get CARD_STACK_SPACE(): number { return ThemeConstants.px(12, 18); }

  // ── 字号阶梯（参考项目字面量，此处收敛为令牌）────────────────────────
  /** 启动页应用名等展示型标题 */
  static get TITLE_DISPLAY(): number { return ThemeConstants.px(28, 36); }
  /** 页面/顶栏标题 */
  static get TITLE_XLARGE(): number { return ThemeConstants.px(21, 28); }
  /** 封面角标/徽标（参考项目 9fp） */
  static get BADGE_LABEL(): number { return ThemeConstants.px(9, 13); }
  static get TITLE_LARGE(): number { return ThemeConstants.px(20, 26); }
  /** 区块标题（参考项目 SectionTitle 为 17fp Medium） */
  static get TITLE_SECTION(): number { return ThemeConstants.px(17, 24); }
  /** 区块标题、列表项标题、设置行标题 */
  static get TITLE_MEDIUM(): number { return ThemeConstants.px(16, 22); }
  /** 正文（电视 20vp：标准要求智慧屏正文 22–26vp，卡片标题同档；正文行文用 20 已是可读下限之上） */
  static get BODY_MEDIUM(): number { return ThemeConstants.px(14, 20); }
  /** 次级正文 */
  static get META_MEDIUM(): number { return ThemeConstants.px(13, 18); }
  /** 元信息 */
  static get META_SMALL(): number { return ThemeConstants.px(12, 17); }
  /** 三级元信息 */
  static get LABEL_SMALL(): number { return ThemeConstants.px(11, 16); }
  /** 底部标签栏文字 */
  static get TAB_LABEL(): number { return ThemeConstants.px(10, 15); }
  /** 空态图标 */
  static get EMPTY_ICON_SIZE(): number { return ThemeConstants.px(48, 60); }
  // 图标字号梯度（SymbolGlyph 用；与文字字号分开，避免"图标当文字用"）
  static get ICON_SMALL(): number { return ThemeConstants.px(16, 20); }
  static get ICON_MEDIUM(): number { return ThemeConstants.px(18, 22); }
  static get ICON_LARGE(): number { return ThemeConstants.px(20, 26); }
  static get ICON_XLARGE(): number { return ThemeConstants.px(22, 28); }
  static get ICON_XXL(): number { return ThemeConstants.px(28, 34); }
  static get ICON_HERO(): number { return ThemeConstants.px(40, 50); }
  /** 启动页品牌标识（唯一一处超大图标） */
  static get ICON_LOGO(): number { return ThemeConstants.px(56, 66); }
  /** 空态/加载态主文案 */
  static get STATE_TITLE(): number { return ThemeConstants.px(16, 22); }
  /** 空态说明文案 */
  static get STATE_DETAIL(): number { return ThemeConstants.px(13, 18); }
  /** 底部标签栏图标（电视 28：图标最小 22vp、推荐 ≥26vp） */
  static get TAB_ICON(): number { return ThemeConstants.px(22, 28); }

  // ── 强调色种子 ──────────────────────────────────────────────────────
  /** 默认品牌色（对齐 mybooks_ohos 的 brand_primary） */
  static readonly ACCENT_OCEAN: string = '#007DFF';
  static readonly ACCENT_JADE: string = '#00897B';
  static readonly ACCENT_AMBER: string = '#F59E0B';
  static readonly ACCENT_CORAL: string = '#E76F51';

  /** 兼容旧代码：卡片宽度（电视 165：1280vp 宽下一屏 6 张 + 留白刚好铺满） */
  static get CARD_WIDTH(): number { return ThemeConstants.px(120, 165); }
  /** 媒体库目录瓦片：横版 16:9（对齐 Jellyfin TV 首页"我的媒体"大瓦片；电视 240×135vp） */
  static get LIBRARY_TILE_WIDTH(): number { return ThemeConstants.px(120, 240); }
  static get LIBRARY_TILE_IMAGE_HEIGHT(): number { return ThemeConstants.px(110, 135); }
  static get CARD_GAP(): number { return ThemeConstants.px(12, 18); }
  static get GRID_MAIN_SPACING(): number { return ThemeConstants.px(16, 24); }
  /**
   * 横向货架高度 = 海报高 + 文案块（标题 2 行 + 元信息行 + 间隙）。
   * 电视：海报 235 + 标题 2×25 + 元信息 21 + 间隙 8 ≈ 314，取 330 留一点余量。
   */
  static get SHELF_MEDIA_HEIGHT(): number { return ThemeConstants.px(240, 330); }
  /** 媒体库瓦片货架高度（瓦片 135 + 余量；名称已叠在瓦片内部，不再占下方一行） */
  static get SHELF_LIBRARY_HEIGHT(): number { return ThemeConstants.px(150, 160); }
  static get POSTER_RADIUS(): number { return ThemeConstants.px(12, 16); }
  static get LIST_THUMB_RADIUS(): number { return ThemeConstants.px(8, 12); }
  static readonly PAGE_SIZE: number = 40;
  static readonly FORM_MAX_WIDTH: number = 420;
  /** 电视上表单放宽：手机宽度居中到 1280vp 屏幕里会显得很窄 */
  static readonly TV_FORM_MAX_WIDTH: number = 640;
  /**
   * 设置页最大宽度（电视 1180：1280vp 画布减两侧 32vp 留白后基本铺满）。
   *
   * 原值 900 是照手机比例给的 —— 电视上左右各剩 190vp 空白，整页像"手机版居中摆放"，
   * 与媒体库铺满全宽的观感割裂（TCL 实机截图实锤）。
   */
  static get SETTINGS_MAX_WIDTH(): number { return ThemeConstants.px(720, 1180); }
  static get DETAIL_POSTER_WIDTH_LEGACY(): number { return ThemeConstants.px(130, 170); }
  static get TITLE_SMALL(): number { return ThemeConstants.px(14, 19); }

  /**
   * 给颜色叠加固定透明度，返回 `#AARRGGBB`（ArkUI 约定，透明度在前）。
   *
   * 用途：强调色边框/阴影这类"品牌色 + 固定 alpha"的组合，不能写死字面量，
   * 否则切换强调色后它们还停在海洋蓝。`color` 接受 `#RRGGBB` 或 `#AARRGGBB`
   * （后者会先剥掉旧的 alpha 再叠加）。
   */
  static withAlpha(color: string, alpha: number): string {
    const a: number = Math.max(0, Math.min(1, alpha));
    const hex: string = color.startsWith('#') ? color.substring(1) : color;
    const rgb: string = hex.length === 8 ? hex.substring(2) : hex.substring(0, 6);
    const raw: string = Math.round(a * 255).toString(16);
    const aa: string = raw.length < 2 ? `0${raw}` : raw;
    return `#${aa}${rgb.toUpperCase()}`;
  }

  static accentSeed(accent: string): string {
    if (accent === 'jade') {
      return ThemeConstants.ACCENT_JADE;
    }
    if (accent === 'amber') {
      return ThemeConstants.ACCENT_AMBER;
    }
    if (accent === 'coral') {
      return ThemeConstants.ACCENT_CORAL;
    }
    return ThemeConstants.ACCENT_OCEAN;
  }

  /** 强调色在浅色主题下的浅底（品牌色 12% 混合白） */
  static accentLight(accent: string): string {
    if (accent === 'jade') {
      return '#E0F2F1';
    }
    if (accent === 'amber') {
      return '#FFF4E0';
    }
    if (accent === 'coral') {
      return '#FDEDE9';
    }
    return '#E6F2FF';
  }

  /** 强调色在深色主题下的浅底 */
  static accentLightDark(accent: string): string {
    if (accent === 'jade') {
      return '#14332F';
    }
    if (accent === 'amber') {
      return '#3A2E12';
    }
    if (accent === 'coral') {
      return '#3A211B';
    }
    return '#14324D';
  }

  /** 强调色在深色主题下的主色（提亮一档，保证对比度） */
  static accentDark(accent: string): string {
    if (accent === 'jade') {
      return '#4DB6AC';
    }
    if (accent === 'amber') {
      return '#F5B942';
    }
    if (accent === 'coral') {
      return '#F08A6E';
    }
    return '#4DA3FF';
  }

  static resolveDark(accent: string): ThemeColors {
    const c: ThemeColors = new ThemeColors();
    c.pageBackground = '#0B0D11';
    c.cardBackground = '#15181E';
    c.elevatedSurface = '#1B1F27';
    c.brandPrimary = ThemeConstants.accentDark(accent);
    c.brandPrimaryLight = ThemeConstants.accentLightDark(accent);
    c.brandPrimaryPressed = ThemeConstants.accentDark(accent);
    c.brandPrimaryLightPressed = '#0F2438';
    c.textPrimary = '#F2F4F7';
    c.textSecondary = '#AAB4C2';
    c.textTertiary = '#79828F';
    c.divider = '#1FFFFFFF';
    c.onBrand = '#0A0A0A';
    c.surfacePressed = '#242932';
    c.chipBackgroundPressed = '#1F242B';
    c.error = '#FF6B54';
    c.errorLight = '#3A1B14';
    c.errorLightPressed = '#4A231A';
    c.success = '#7BD474';
    c.successLight = '#16301A';
    c.warning = '#F0B860';
    c.warningLight = '#3A2E15';
    c.buttonShadow = '#40000000';
    c.shadowColor = '#73000000';
    c.posterShadow = '#B3000000';
    c.coverPlaceholder = ThemeConstants.accentDark(accent);
    c.coverPlaceholderBg = '#FF1E232B';
    c.unreadBackground = '#14324D';
    c.brandGradientEnd = '#0B0D11';

    c.background = c.pageBackground;
    c.surface = c.cardBackground;
    c.surfaceElevated = c.surfacePressed;
    c.surfaceContainerHighest = c.surfacePressed;
    c.primary = c.brandPrimary;
    c.onSurface = c.textPrimary;
    c.onSurfaceVariant = c.textSecondary;
    c.onPrimary = c.onBrand;
    c.outline = c.divider;
    c.destructive = c.errorLight;
    c.progressTrack = '#3A3A3A';

    c.onOverlay = '#FFFFFF';
    // 叠加色统一 #AARRGGBB（ArkUI 约定），详见 ThemeColors 里这一族的说明
    c.onOverlayMuted = '#B3FFFFFF';
    c.scrim = '#88000000';
    c.scrimHeavy = '#CC000000';
    c.overlayControl = '#33FFFFFF';
    c.overlayControlStrong = '#66000000';
    c.posterScrim = '#61000000';
    c.posterGradientStart = '#9E000000';
    c.badgeScrim = '#B3000000';
    return c;
  }

  static resolveLight(accent: string): ThemeColors {
    const c: ThemeColors = new ThemeColors();
    c.pageBackground = '#F1F3F5';
    c.cardBackground = '#FFFFFF';
    c.elevatedSurface = '#FFFFFF';
    c.brandPrimary = ThemeConstants.accentSeed(accent);
    c.brandPrimaryLight = ThemeConstants.accentLight(accent);
    c.brandPrimaryPressed = '#0062CC';
    c.brandPrimaryLightPressed = '#CCE5FF';
    c.textPrimary = '#182431';
    c.textSecondary = '#99182431';
    c.textTertiary = '#66182431';
    c.divider = '#33182431';
    c.onBrand = '#FFFFFF';
    c.surfacePressed = '#E8EBEE';
    c.chipBackgroundPressed = '#F1F3F5';
    c.error = '#E84026';
    c.errorLight = '#FFF0ED';
    c.errorLightPressed = '#FFDAD4';
    c.success = '#64BB5C';
    c.successLight = '#EEF8EC';
    c.warning = '#B26A00';
    c.warningLight = '#FFF6E5';
    c.buttonShadow = '#40007DFF';
    c.shadowColor = '#33000000';
    // 浅色下投影要更淡，否则卡片边缘会脏
    c.posterShadow = '#1F000000';
    c.coverPlaceholder = ThemeConstants.accentSeed(accent);
    c.coverPlaceholderBg = '#FFE8E8E8';
    c.unreadBackground = '#E6F2FF';
    c.brandGradientEnd = '#F5F8FC';

    c.background = c.pageBackground;
    c.surface = c.cardBackground;
    c.surfaceElevated = c.surfacePressed;
    c.surfaceContainerHighest = c.surfacePressed;
    c.primary = c.brandPrimary;
    c.onSurface = c.textPrimary;
    c.onSurfaceVariant = c.textSecondary;
    c.onPrimary = c.onBrand;
    c.outline = c.divider;
    c.destructive = c.errorLight;
    c.progressTrack = '#DDDDDD';

    c.onOverlay = '#FFFFFF';
    // 叠加色统一 #AARRGGBB（ArkUI 约定），详见 ThemeColors 里这一族的说明
    c.onOverlayMuted = '#B3FFFFFF';
    c.scrim = '#66000000';
    c.scrimHeavy = '#99000000';
    c.overlayControl = '#4DFFFFFF';
    c.overlayControlStrong = '#40000000';
    c.posterScrim = '#40000000';
    c.posterGradientStart = '#80000000';
    c.badgeScrim = '#B3000000';
    return c;
  }

  static resolve(mode: string, accent: string, systemDark: boolean): ThemeColors {
    let dark: boolean = true;
    if (mode === 'light') {
      dark = false;
    } else if (mode === 'system') {
      dark = systemDark;
    }
    return dark ? ThemeConstants.resolveDark(accent) : ThemeConstants.resolveLight(accent);
  }
}
