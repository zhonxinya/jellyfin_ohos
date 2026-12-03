import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/** 电视设置页瓦片的数据载体（icon 已解析成 Resource，供分组组件透传） */
export interface TvTileData {
  icon: Resource;
  title: string;
  subtitle: string;
  route?: string;
  action?: string;
  titleParam?: string;
}

/**
 * 电视设置页的分类瓦片 —— 图标 + 名称 + 说明，整块可聚焦。
 *
 * ## 为什么是「视觉层 + 透明焦点层」的叠层结构（本平台实锤）
 *
 * 在 TV55 模拟器上做了对照实验：同一页面、同一位置、同样带 `focusable(true)`，
 *   A.  `Button('文字')`                                        → **能拿到焦点**（onFocus 有回调）
 *   B.  `Button({type:Normal, stateEffect:false}) { Column{...} }` → 拿不到
 *   B2. `Button({type:Normal}) { Column{...} }`                     → 拿不到
 *   B3. `Button() { Column{...} }`                                  → 拿不到
 *   C.  `Column{...}.focusable(true)`                               → 拿不到
 *
 * 结论：**只有"带文字标签的 Button"会被引擎登记为焦点目标**，自定义子节点的
 * Button 与可聚焦容器都不登记（`requestFocus` 不报错但不生效、`onFocus` 永不触发）。
 * 而瓦片需要图标 + 两行文字，`Button('文字')` 的单一样式做不到。
 *
 * 解法：富内容画在底层（不参与焦点），上面盖一个**文字标签 Button**（标签是一个空格，
 * 视觉上不可见）承担焦点、点击与确定键；焦点环画在这一层，因此环仍贴着整块瓦片外沿。
 */
@Component
export struct SettingsTile {
  icon: Resource = $r('sys.symbol.gearshape');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  /** 电视进页时由该瓦片自己申请焦点（每个页面只设一个） */
  @Prop autoFocus: boolean = false;
  controlId: string = '';
  onTap: () => void = () => {};
  @State private focused: boolean = false;
  /** 在途的初始焦点申请（onFocus 确认后清掉，未确认才补申请） */
  private pendingFocus: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /**
   * 初始焦点申请（确认式，有界重试）：申请 → 等 onFocus 回执 → 没回执才补申请
   * （150ms 一轮，至多 4 轮）。确认后绝不重申请，否则会与引擎默认走焦互殴。
   */
  private requestTileFocus(attempt: number): void {
    this.pendingFocus = true;
    TvMode.requestFocus(this.getUIContext(), this.controlId);
    if (attempt >= 4) {
      TvMode.logFocus(`设置瓦片 4 轮未确认 ${this.controlId}`);
      return;
    }
    setTimeout(() => {
      if (this.pendingFocus) {
        this.requestTileFocus(attempt + 1);
      }
    }, 150);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // ① 视觉层：图标 + 标题 + 说明（不参与焦点）
      Column({ space: TvMode.sz(8) }) {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.ICON_XXL)
          .fontColor([this.focused ? this.colors().brandPrimary : this.colors().textSecondary])
        Text(this.title)
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .height('100%')
      .padding(TvMode.sz(14))
      .alignItems(HorizontalAlign.Start)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.colors().cardBackground)
      .borderRadius(ThemeConstants.CARD_RADIUS)

      // ② 焦点层：透明的"文字标签 Button"（本平台唯一会被登记为焦点目标的形态）
      Button(' ')
        .id(this.controlId)
        .position({ x: 0, y: 0 })
        .width('100%')
        .height('100%')
        .backgroundColor(this.focused
          ? ThemeConstants.withAlpha(this.colors().brandPrimary, 0.12)
          : Color.Transparent)
        .borderRadius(ThemeConstants.CARD_RADIUS)
        .border({
          width: this.focused ? TvMode.focusRingWidth() : 0,
          color: this.colors().brandPrimary,
          radius: ThemeConstants.CARD_RADIUS
        })
        .shadow(this.focused
          ? TvMode.focusGlowShadow(this.colors().brandPrimary, this.colors().shadowColor, 20)
          : { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 })
        .animation({ duration: 160, curve: Curve.EaseOut })
        .focusable(true)
        .onAppear(() => {
          if (this.autoFocus && TvMode.isTv()) {
            // 延迟到路由转场结束后再申请，随后走确认式重试
            setTimeout(() => {
              this.requestTileFocus(0);
            }, 260);
          }
        })
        .onFocus(() => {
          this.focused = true;
          this.pendingFocus = false;
        })
        .onBlur(() => {
          this.focused = false;
        })
        .onClick(() => {
          this.onTap();
        })
        // 遥控器确定键：ArkUI-X 不把 DPAD_CENTER 交给 onClick
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleConfirmKey(event, () => {
            this.onTap();
          })) {
            event.stopPropagation();
          }
        })
    }
    .width('100%')
    .height(TvMode.sz(112))
  }
}
