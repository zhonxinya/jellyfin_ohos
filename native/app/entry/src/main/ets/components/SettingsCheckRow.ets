import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 勾选型设置行：标题 + 说明 + 尾部复选框，整行可被遥控器选中。
 *
 * 和 `SettingsToggleRow` 同因：页面内 `@Builder` 按值收状态，父级重渲染不会把
 * 新的 `checked` 传进来；`ForEach` 若把 `checked` 编进 key，行会被重建（焦点丢失），
 * 若用稳定 key，行不重建、`@Prop checked` 同样停在首次值。所以这里行内留一份
 * `@State` 镜像：确定键先翻镜像（画面立即正确），再把新值交给页面落状态。
 *
 * 复选框本身 `focusable(false)`：焦点由整行的透明标签按钮承担，
 * 否则同一行会出现两个停靠点、多按一次方向键。
 */
@Component
export struct SettingsCheckRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop checked: boolean = false;
  @Prop controlId: string = '';
  onToggle: (value: boolean) => void = () => {};
  @State private checkedLocal: boolean = false;
  @State private focused: boolean = false;
  @State private bodyHeight: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.checkedLocal = this.checked;
  }

  /** 焦点层确定键/点击：先翻行内镜像（立即重绘），再把新值交给页面 */
  private flip(): void {
    const next: boolean = !this.checkedLocal;
    this.checkedLocal = next;
    this.onToggle(next);
  }

  @Builder
  RowBody() {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(this.title)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          .fontColor(this.colors().textPrimary)
        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textTertiary)
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Checkbox()
        .select(this.checkedLocal)
        .selectedColor(this.colors().brandPrimary)
        // 焦点由整行承担：Checkbox 处理不了遥控器确定键
        .focusable(false)
        .onChange((value: boolean) => {
          this.checkedLocal = value;
          this.onToggle(value);
        })
    }
    .width('100%')
    .padding({
      left: ThemeConstants.PAGE_PADDING,
      right: ThemeConstants.PAGE_PADDING,
      top: 10,
      bottom: 10
    })
    .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
    .borderRadius(8)
    .border({
      width: this.focused ? TvMode.focusRingWidth() : 0,
      color: this.colors().brandPrimary,
      radius: 8
    })
    .onAreaChange((_old: Area, now: Area) => {
      const h: number = Number(now.height);
      if (h > 0 && Math.abs(h - this.bodyHeight) > 1) {
        this.bodyHeight = h;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      this.RowBody()

      if (TvMode.isTv()) {
        // 焦点层：本平台只把「文字标签 Button」登记为焦点目标
        Button(' ')
          .id(this.controlId)
          .width('100%')
          .height(this.bodyHeight)
          .backgroundColor(Color.Transparent)
          .borderRadius(8)
          .focusable(true)
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
          })
          .onClick(() => {
            this.flip();
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => {
              this.flip();
            })) {
              event.stopPropagation();
            }
          })
      }
    }
    .width('100%')
    .borderRadius(8)
  }
}
