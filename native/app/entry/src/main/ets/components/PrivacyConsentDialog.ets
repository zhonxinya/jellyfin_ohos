import router from '@ohos.router';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 首次启动隐私政策同意弹窗（应用市场合规必需）。
 *
 * 华为应用市场的高频驳回项之一是"在同意隐私政策前，应用获取了用户的个人信息"。
 * 因此本弹窗必须在**任何个人信息处理与网络请求之前**展示，且：
 * - 不同意时提供明确的退出入口（不得强制同意后仍继续收集）；
 * - 弹窗内可直接查看《隐私政策》与《用户协议》全文，不以外部链接代替；
 * - 同意结果按政策版本号持久化，政策更新后重新征求同意。
 */
@Component
export struct PrivacyConsentDialog {

  /** 哪个按钮持有焦点（单 bool 会让两个按钮同时亮焦点环） */
  @State private focusKey: string = '';
  /** 不同意时的处理（通常为退出应用） */
  onDecline: () => void = () => {};
  /** 同意时的处理（保存同意状态后继续启动流程） */
  onAgree: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Column() {
      Column({ space: 12 }) {
        Text('隐私政策与用户协议')
          .fontSize(ThemeConstants.TITLE_MEDIUM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .width('100%')

        Text('感谢使用本应用。在开始之前，请阅读并同意以下内容：')
          .fontSize(ThemeConstants.META_MEDIUM)
          .fontColor(this.colors().textSecondary)
          .width('100%')

        Column({ space: 6 }) {
          Text('· 本应用是 Jellyfin 的非官方第三方客户端，不提供任何服务器与媒体内容，需连接你自行部署的服务器。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
          Text('· 为完成连接与登录，本应用会在本机保存服务器地址、用户名与访问令牌，并生成一个随机设备标识；这些信息仅保存在本机与你自己指定的服务器上，且全部加密后存储（不保存明文）。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
          Text('· 本应用仅申请网络访问与持久化关键资产数据权限，不含广告、不含第三方统计 SDK，不会向任何第三方共享你的信息。')
            .fontSize(ThemeConstants.META_SMALL)
            .fontColor(this.colors().textSecondary)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)

        Row({ space: 16 }) {
          // 文字链接用标签 Button：裸 Text 在电视上不可聚焦，遥控器打不开协议全文
          Button('查看《隐私政策》', { type: ButtonType.Normal, stateEffect: false })
            .fontSize(ThemeConstants.META_MEDIUM)
            .fontColor(this.colors().brandPrimary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .focusable(true)
            .border({
              width: this.focusKey === 'consent-privacy' ? TvMode.focusRingWidth() : 0,
              color: this.focusKey === 'consent-privacy'
                ? this.colors().textPrimary : Color.Transparent,
              radius: 6
            })
            .onFocus(() => {
              this.focusKey = 'consent-privacy';
            })
            .onBlur(() => {
              if (this.focusKey === 'consent-privacy') {
                this.focusKey = '';
              }
            })
            .onClick(() => {
              router.pushUrl({ url: 'pages/LegalPage', params: { title: 'privacy' } });
            })
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                router.pushUrl({ url: 'pages/LegalPage', params: { title: 'privacy' } });
              })) {
                event.stopPropagation();
              }
            })
          Button('查看《用户协议》', { type: ButtonType.Normal, stateEffect: false })
            .fontSize(ThemeConstants.META_MEDIUM)
            .fontColor(this.colors().brandPrimary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 8, right: 8, top: 6, bottom: 6 })
            .focusable(true)
            .border({
              width: this.focusKey === 'consent-terms' ? TvMode.focusRingWidth() : 0,
              color: this.focusKey === 'consent-terms'
                ? this.colors().textPrimary : Color.Transparent,
              radius: 6
            })
            .onFocus(() => {
              this.focusKey = 'consent-terms';
            })
            .onBlur(() => {
              if (this.focusKey === 'consent-terms') {
                this.focusKey = '';
              }
            })
            .onClick(() => {
              router.pushUrl({ url: 'pages/LegalPage', params: { title: 'terms' } });
            })
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                router.pushUrl({ url: 'pages/LegalPage', params: { title: 'terms' } });
              })) {
                event.stopPropagation();
              }
            })
        }
        .width('100%')

        Row({ space: 10 }) {
          Button('不同意并退出', { type: ButtonType.Normal, stateEffect: false })
            .layoutWeight(1)
            .height(ThemeConstants.BUTTON_HEIGHT)
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontColor(this.colors().textSecondary)
            .backgroundColor(this.colors().cardBackground)
            .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.BUTTON_RADIUS })
            .focusable(true)
            .id('consent-decline')
            .stateStyles({
              pressed: {
                .backgroundColor(this.colors().surfacePressed)
              }
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusKey === 'consent-decline' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'consent-decline'
          ? this.colors().textPrimary : Color.Transparent,
        radius: ThemeConstants.BUTTON_RADIUS
      })
      .onFocus(() => {
        this.focusKey = 'consent-decline';
      })
      .onBlur(() => {
        if (this.focusKey === 'consent-decline') {
          this.focusKey = '';
        }
      })
            .onClick(() => {
              this.onDecline();
            })
            // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                this.onDecline();
              })) {
                event.stopPropagation();
              }
            })
          Button('同意并继续', { type: ButtonType.Normal, stateEffect: false })
            .id('consent-agree')
            .layoutWeight(1)
            .height(ThemeConstants.BUTTON_HEIGHT)
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().onBrand)
            .backgroundColor(this.colors().brandPrimary)
            .borderRadius(ThemeConstants.BUTTON_RADIUS)
            .focusable(true)
            .stateStyles({
              pressed: {
                .backgroundColor(this.colors().brandPrimaryPressed)
              }
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusKey === 'consent-agree' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'consent-agree'
          ? this.colors().textPrimary : Color.Transparent,
        radius: ThemeConstants.BUTTON_RADIUS
      })
      .onFocus(() => {
        this.focusKey = 'consent-agree';
      })
      .onBlur(() => {
        if (this.focusKey === 'consent-agree') {
          this.focusKey = '';
        }
      })
            // 弹窗是异步判断后才挂上来的，defaultFocus 那一套在这里不生效，只能主动要焦点
            .onAppear(() => {
              TvMode.requestFocus(this.getUIContext(), 'consent-agree');
            })
            .onClick(() => {
              this.onAgree();
            })
            // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
            .onKeyEvent((event: KeyEvent) => {
              if (TvMode.handleConfirmKey(event, () => {
                this.onAgree();
              })) {
                event.stopPropagation();
              }
            })
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('88%')
      .padding(20)
      .backgroundColor(this.colors().cardBackground)
      .borderRadius(ThemeConstants.CARD_RADIUS)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.colors().scrimHeavy)
  }
}
