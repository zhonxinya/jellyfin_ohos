import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { SessionStore } from '../services/SessionStore';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { PrimaryButton } from '../components/PrimaryButton';

@Entry
@Component
struct ServerPage {
  @State private serverUrl: string = '';
  @State private status: string = UiState.INITIAL;
  @State private errorMsg: string = '';

  aboutToAppear(): void {
    // 页面级兜底：ArkUI-X 切换页面可能重建 UIContext 并重置键盘避让，
    // 一旦退回默认 OFFSET，电视上弹键盘又会把整页顶出屏幕（见 TvMode）
    TvMode.applyKeyboardAvoidMode(this.getUIContext());
    const vm: AppViewModel = AppViewModel.getInstance();
    if (vm.serverUrl.length > 0) {
      this.serverUrl = vm.serverUrl;
    }
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private async onConnect(): Promise<void> {
    const url: string = this.serverUrl.trim();
    if (url.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '请输入服务器地址';
      return;
    }
    this.status = UiState.LOADING;
    this.errorMsg = '';
    const raw: string = await JellyfinNative.configureServer(url);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      this.status = UiState.ERROR;
      this.errorMsg = result.message.length > 0 ? result.message : '连接失败';
      return;
    }
    const vm: AppViewModel = AppViewModel.getInstance();
    vm.setServer(url);
    await SessionStore.saveServerUrl(url);
    this.status = UiState.SUCCESS;
    router.pushUrl({ url: 'pages/LoginPage' });
  }

  build() {
    // 外层铺满整屏只管底色与居中：内层表单有 maxWidth，若把背景色/宽度约束放在同一层，
    // 电视上（1280vp 宽）页面底色只会画到 640vp，右侧留白就是系统窗口色。
    Column() {
      Column({ space: 16 }) {
        Text($r('app.string.server_title'))
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .width('100%')

        Text($r('app.string.server_hint'))
          .fontSize(ThemeConstants.META_MEDIUM)
          .fontColor(this.colors().textSecondary)
          .width('100%')

        TextInput({ text: this.serverUrl, placeholder: 'https://jellyfin.example.com' })
          .id('server-url')
          .width('100%')
          .height(ThemeConstants.INPUT_HEIGHT)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          .backgroundColor(this.colors().cardBackground)
          .fontColor(this.colors().textPrimary)
          .placeholderColor(this.colors().textTertiary)
          // 圆角写进 border（先 borderRadius 再 border 会重置圆角）
          .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.COVER_RADIUS })
          .enterKeyType(EnterKeyType.Done)
          .stateStyles({
            focused: {
              .border({
                width: TvMode.isTv() ? 2 : 1,
                color: this.colors().brandPrimary,
                radius: ThemeConstants.COVER_RADIUS
              })
            }
          })
          // 输入框会吞掉方向键做光标移动，DOWN 要能走到「继续」
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '', 'server-continue')) {
              event.stopPropagation();
            }
          })
          // 电视上软键盘的「完成」是离开输入框的确定动作：收起光标并回到主按钮
          .onSubmit(() => {
            TvMode.requestFocus(this.getUIContext(), 'server-continue');
          })
          .onChange((value: string) => {
            this.serverUrl = value;
          })

        if (this.status === UiState.ERROR && this.errorMsg.length > 0) {
          Text(this.errorMsg)
            .fontSize(ThemeConstants.META_MEDIUM)
            .fontColor(this.colors().error)
            .width('100%')
        }

        PrimaryButton({
          label: this.status === UiState.LOADING ? '连接中…' : '继续',
          buttonEnabled: this.status !== UiState.LOADING,
          controlId: 'server-continue',
          onTap: () => {
            this.onConnect();
          }
        })
      }
      .padding(24)
      .width('100%')
      .constraintSize({ maxWidth: TvMode.formMaxWidth() })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.colors().pageBackground)
    // 电视上没有触摸点按：进页面先把光标放在主按钮上。放在输入框上会自动弹软键盘，
    // 用户还没开始输入就被键盘挡住半个屏幕。
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), 'server-continue');
    })
  }
}
