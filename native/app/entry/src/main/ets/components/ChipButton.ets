import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 可选标签 —— 对齐 mybooks_ohos 的 ChipButton。
 *
 * 规格：高 34vp；圆角 10vp（写在 border 里）；左右各 14vp 内边距；
 * 选中 = 品牌色实底 + `on_brand` 文字 + 微弱品牌投影；未选中 = 卡片底 + `divider` 描边；
 * 按下态：选中 `brand_primary_pressed`，未选中 `chip_background_pressed`。
 * 用于筛选、类型切换、详情页的阅读状态，以及媒体库卡片上的一排操作按钮。
 *
 * 两个可选扩展（默认值保持原样，老调用点行为不变）：
 * - `icon`：前置系统符号；
 * - `tone='danger'`：危险操作配色（错误浅底 + on_brand 文字 + 按下态）。
 */
@Component
export struct ChipButton {
  @Prop label: string = '';
  @Prop selected: boolean = false;
  /**
   * 可选的触达高度覆盖（vp）。0 表示沿用 `ThemeConstants.CHIP_HEIGHT`。
   *
   * 为什么是"可选覆盖"而不是直接改全局 token：34vp 低于 48vp 的触达建议，
   * 但该 token 被多个页面共用，全局改动会牵动所有筛选/标签页布局（无法逐一目视验证）。
   * 播放页这类"单手操作、误触代价高"的场合按需传更大值，风险可控。
   */
  @Prop heightOverride: number = 0;
  /** 可选的前置图标（系统符号资源）；不传就只显示文字 */
  icon: Resource | null = null;
  /**
   * 语义色：`neutral` 普通操作，`danger` 不可逆操作（删除等）。
   *
   * 为什么做成枚举而不是让调用方自己传颜色：媒体库卡片一行里有 5 个操作胶囊
   * （路径 / 媒体库选项 / 扫描 / 重命名 / 删除），只有"删除"该是危险色；
   * 颜色散在调用方就会各自漂移 —— 改之前那几个胶囊就是各写底色的裸 Text。
   */
  @Prop tone: string = 'neutral';
  /** 供焦点控制器 requestFocus 使用的组件 id（弹层打开时把光标放到第一个 chip） */
  @Prop controlId: string = '';
  onTap: () => void = () => {};
  /**
   * UP 键边界逃逸（返回 true 表示已处理）：chip 行上方还有工具行、且引擎方向键
   * 被 Scroll/Refresh 边界挡住的场景（媒体库分类页签 ↑ 去筛选/排序那排）。
   */
  onUpPressed: () => boolean = () => false;
  /**
   * 焦点环显式状态。
   *
   * 为什么不用 `stateStyles.focused`：ArkUI-X 的 Android 适配层上它**只加不清** ——
   * 实测媒体库分类页签/筛选面板里，焦点移走后旧 chip 的品牌色描边永久残留，
   * 一排 chip 同时挂环（v1001062 修复）。改由 `onFocus`/`onBlur` 驱动。
   */
  @State private focusedRing: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private isDanger(): boolean {
    return this.tone === 'danger';
  }

  /** 注意不能叫 `background()`：那是组件自带的属性方法，同名会与方法签名冲突（编译不过） */
  private chipBackground(): string {
    if (this.isDanger()) {
      return this.colors().errorLight;
    }
    return this.selected ? this.colors().brandPrimary : this.colors().cardBackground;
  }

  private foreground(): string {
    if (this.isDanger()) {
      return this.colors().onBrand;
    }
    return this.selected ? this.colors().onBrand : this.colors().textPrimary;
  }

  build() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      Row({ space: 4 }) {
        if (this.icon !== null) {
          SymbolGlyph(this.icon)
            .fontSize(ThemeConstants.ICON_SMALL)
            .fontColor([this.foreground()])
        }
        Text(this.label)
          .fontSize(ThemeConstants.META_MEDIUM)
          .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Regular)
          .fontColor(this.foreground())
          .maxLines(1)
      }
      .alignItems(VerticalAlign.Center)
    }
    .id(this.controlId)
    .height(this.heightOverride > 0 ? this.heightOverride : ThemeConstants.CHIP_HEIGHT)
    .padding({ left: 14, right: 14 })
    .backgroundColor(this.chipBackground())
    .border({
      // 焦点态：描边加粗并换成品牌色（仅电视；非电视保持 1vp 常态描边，
      // 否则点一下 chip 边框会直接消失）
      width: this.focusedRing && TvMode.isTv() ? TvMode.focusRingWidth() : 1,
      color: this.focusedRing && TvMode.isTv()
        ? this.colors().brandPrimary
        : (this.isDanger()
          ? this.colors().errorLight
          : (this.selected ? this.colors().brandPrimary : this.colors().divider)),
      radius: ThemeConstants.CHIP_RADIUS
    })
    .shadow(this.selected && !this.isDanger()
      ? { radius: 6, color: ThemeConstants.withAlpha(this.colors().brandPrimary, 0.15), offsetX: 0, offsetY: 2 }
      : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
    // 可聚焦：遥控器光标要能停在筛选页签上，否则 D-pad 走不到筛选/排序那排
    .focusable(true)
    .stateStyles({
      pressed: {
        .backgroundColor(this.isDanger()
          ? this.colors().errorLightPressed
          : (this.selected
            ? this.colors().brandPrimaryPressed
            : this.colors().chipBackgroundPressed))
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
      if (event.type === KeyType.Down && event.keyCode === TvMode.KEY_DPAD_UP
        && this.onUpPressed()) {
        event.stopPropagation();
        return;
      }
      if (TvMode.handleConfirmKey(event, () => {
        this.onTap();
      })) {
        event.stopPropagation();
      }
    });
  }
}
