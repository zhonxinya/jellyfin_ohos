import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 单选行 —— 对齐 mybooks_ohos 的 `RadioListTile`。
 *
 * 为什么单独成一个组件：主题设置页（外观模式 / 强调色）与短视频设置页（清晰度）
 * 需要**同一套单选外观**，而"选中态怎么画"（外圈 2vp 描边 + 内圈品牌色圆点、
 * 40vp 触达圈、16vp 横向内边距）是需要保持一致的设计规格 ——
 * 各处各写一份，改一次就会漂移一处（主题页此前就是独有的一份 @Builder）。
 *
 * 规格：整行可点（点击即选中并即时保存，不设"确定"按钮）；圆点直径 20vp、内点 10vp；
 * 行高由内容决定（上下各 8vp），标题 14fp，副标题 11fp。
 */
@Component
export struct SettingRadioRow {
  @Prop selected: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  onTap: () => void = () => {};
  /** 供焦点控制器 requestFocus 使用的组件 id */
  @Prop controlId: string = '';
  /** 是否持有遥控器焦点（`stateStyles.focused` 在本平台只加不清，改用显式状态） */
  @State private focused: boolean = false;
  /** 行内容实测高度：焦点层写 '100%' 会反向撑高父容器（同 SettingCell.bodyHeight） */
  @State private bodyHeight: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 未选中用 `divider`（细描边）、选中用品牌色 —— 与 chip/开关的选中语义一致 */
  private strokeColor(): ResourceColor {
    return this.selected ? this.colors().brandPrimary : this.colors().divider;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 视觉层：不参与焦点
      Row({ space: 16 }) {
        Stack({ alignContent: Alignment.Center }) {
          Circle()
            .width(20)
            .height(20)
            .fill(Color.Transparent)
            .stroke(this.strokeColor())
            .strokeWidth(2)
          if (this.selected) {
            Circle()
              .width(10)
              .height(10)
              .fill(this.colors().brandPrimary)
          }
        }
        .width(40)
        .height(40)

        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontColor(this.colors().textPrimary)
          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(ThemeConstants.LABEL_SMALL)
              .fontColor(this.colors().textSecondary)
              .maxLines(2)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .backgroundColor(this.focused ? this.colors().surfacePressed : Color.Transparent)
      .borderRadius(8)
      .onAreaChange((_old: Area, now: Area) => {
        const h: number = Number(now.height);
        if (h > 0 && Math.abs(h - this.bodyHeight) > 1) {
          this.bodyHeight = h;
        }
      })

      if (TvMode.isTv()) {
        // 焦点层：本平台只登记「文字标签 Button」，`Button({type}){子节点}` 拿不到焦点
        // （实测：主题页方向键停在返回按钮上，单选项全部不可达）
        Button(' ')
          .id(this.controlId)
          .width('100%')
          .height(this.bodyHeight)
          .backgroundColor(Color.Transparent)
          .borderRadius(8)
          .focusable(true)
          .border({
            width: this.focused ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: 8
          })
          .onFocus(() => {
            this.focused = true;
          })
          .onBlur(() => {
            this.focused = false;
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
    .width('100%')
    .borderRadius(8)
    // 手机端整行可点（电视由透明焦点层接管）
    .onClick(() => {
      if (!TvMode.isTv()) {
        this.onTap();
      }
    })
  }
}
