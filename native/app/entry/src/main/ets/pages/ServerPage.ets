import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { SessionStore } from '../services/SessionStore';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { PrimaryButton } from '../components/PrimaryButton';

/** 草稿 key（存 AppViewModel 单例，见其注释） */
const DRAFT_URL: string = 'server.url';

@Entry
@Component
struct ServerPage {

  @State private focusedRing: boolean = false;
  // 注意：这里刻意**不用 @State**。TextInput 的 text 绑 @State + onChange 回写会让
  // 每敲一个字符都触发整页重建：重建会重新注册 onSubmit 回调并释放旧回调对象，
  // 而 ArkUI-X 引擎内部仍持有旧回调指针，按「完成/回车」时回调已悬空 —— 实测在
  // TCL 电视（Android 9 + 搜狗输入法）必现 SIGSEGV（dropbox tombstone 定位到
  // JSTextField::CreateJsTextFieldCommonEvent 的 lambda，r0 指向已回收内存）。
  // 用普通成员保存输入值即可：输入过程不需要重绘，重建时 text 也能带出最新值。
  /** 草稿 key：服务器地址（存 AppViewModel 单例，避免组件重建丢失，见其注释） */
  /** 上次成功连接的地址（仅作占位提示，TextInput 非受控） */
  private savedUrlHint: string = '';
  @State private status: string = UiState.INITIAL;
  @State private errorMsg: string = '';
  /**
   * 地址框是否处于编辑态（遥控器光标停在输入框上）。
   *
   * 电视的搜狗输入法键盘占屏幕下半部分（1920×1080 上从 y≈382px 起），而
   * `TvMode.applyKeyboardAvoidMode` 刻意把键盘避让关掉了（那套按键盘高度整页上顶的策略
   * 遇上全屏键盘会把页面顶出屏幕）。关掉避让的代价是：键盘一出，输入框下面的
   * 「继续」按钮就被完全盖住，用户在输入时既看不见输入结果也看不见按钮。
   * 这里改成编辑态时主动把表单上移一段（见 build 里的 translate），
   * 保证输入框与主按钮都落在键盘上方的可见区域。
   */
  @State private inputActive: boolean = false;
  /** 地址输入框的编辑控制器（进页面时强制结束编辑会话，见 TvMode.enterPageFocus） */
  private urlCtl: TextInputController = new TextInputController();
  /**
   * 本页是否还在前台。
   *
   * 失焦兜底是延迟 180ms 才申请焦点的：用户在这个窗口里按下「继续」跳到登录页后，
   * 定时器才醒来，把焦点抢到本页已销毁的按钮上 —— 登录页因此丢了焦点，遥控器全失效
   * （TCL 实测）。页面销毁后定时器不再申请焦点。
   */
  private pageAlive: boolean = true;
  // TEMP-DIAG：焦点排障轨迹（TCL 上没有日志通道，只能画到界面上看）。修好后删掉。
  @State private traceText: string = '';
  private traceTimer: number = -1;

  aboutToAppear(): void {
    this.pageAlive = true;
    // 页面级兜底：ArkUI-X 切换页面可能重建 UIContext 并重置键盘避让，
    // 一旦退回默认 OFFSET，电视上弹键盘又会把整页顶出屏幕（见 TvMode）
    TvMode.applyKeyboardAvoidMode(this.getUIContext());
    // TEMP-DIAG
    this.traceTimer = setInterval(() => {
      this.traceText = TvMode.focusTrace;
    }, 400);
    const vm: AppViewModel = AppViewModel.getInstance();
    if (vm.serverUrl.length > 0) {
      // ArkUI-X 的 TextInputController 不支持设置文本（无 insertText/setText），
      // 而 TextInput 一旦绑了 text 就会变成受控组件、失焦时被回灌清空（见下方说明），
      // 所以"上次用的地址"只能作为占位提示，用户照着输入一次即可。
      this.savedUrlHint = '上次：' + vm.serverUrl;
    }
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 编辑态下把整张表单上移，让开软键盘（键盘盖住屏幕下半部分，见 inputActive 说明）。 */
  private formShift(): number {
    return this.inputActive && TvMode.isTv() ? -TvMode.sz(72) : 0;
  }

  /**
   * 输入框失焦后的焦点兜底。
   *
   * TCL 实测：软键盘收起（遥控器按返回键 / 键盘自己结束编辑）后，ArkUI-X 会把输入框的
   * 焦点**清空且不交给任何节点** —— 整页进入"焦点真空"，方向键与确定键全部失效，
   * 用户只能再按返回键退出页面。这里在失焦后延迟一拍检查：只要没有输入框重新进入
   * 编辑态，就把焦点还给主按钮。
   *
   * 延迟 180ms 是因为失焦与"另一个输入框拿到焦点"可能不在同一帧；用 inputActive
   * 判断可以把"文本框之间互切"这种正常切换排除掉（那时不该抢焦点）。
   */
  private scheduleFocusRescue(): void {
    if (!TvMode.isTv()) {
      return;
    }
    setTimeout(() => {
      // 连接成功正在换页时不要再回焦（dismissInput 的 clearFocus 会触发输入框 blur）。
      if (!this.pageAlive || this.inputActive || this.status === UiState.SUCCESS) {
        return;
      }
      TvMode.trace('rescue');
      TvMode.requestFocus(this.getUIContext(), 'server-continue');
    }, 180);
  }

  private async onConnect(): Promise<void> {
    // 规范化：去掉所有空白（IME 误输入可能夹带空格），缺 scheme 时补 http://。
    // 只 trim 不够——中间空格会导致登录阶段 "Invalid URL: empty host"。
    let url: string = AppViewModel.getInstance().getDraft(DRAFT_URL).replace(/\s+/g, '');
    if (url.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '请输入服务器地址';
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://' + url;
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
    // 离开页面前先结束编辑会话：软键盘若跟着页面一起带到登录页，
    // 那边没有正在编辑的输入框，键盘会一直挂在屏幕上并吃掉所有按键（见 TvMode）。
    // 只 clearFocus 不回焦：延迟回焦会落到即将被压栈遮住的"继续"按钮上。
    TvMode.dismissInput(this.getUIContext());
    router.pushUrl({ url: 'pages/LoginPage' });
  }

  build() {
    // 外层铺满整屏只管底色与居中：内层表单有 maxWidth，若把背景色/宽度约束放在同一层，
    // 电视上（1280vp 宽）页面底色只会画到 640vp，右侧留白就是系统窗口色。
    Column() {
      // TEMP-DIAG：焦点轨迹（只显示最近一段，且左对齐会把尾巴裁掉，所以取尾部）
      Text(this.traceText.length > 190 ? '…' + this.traceText.slice(-190) : this.traceText)
        .fontSize(13)
        .fontColor('#FFFFFF')
        .backgroundColor('#000000')
        .width('100%')
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .position({ x: 0, y: 0 })
        .zIndex(99)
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

        // 刻意**不传 text**（非受控）。ArkUI-X 的 TextInput 一旦绑了 text：
        //   - text 落后于内部值时，失焦/重建会把它回灌进组件，把用户输入清空；
        //   - text 实时跟随（绑 @State 或其它会被 onChange 改写的来源）时，回灌
        //     会在输入过程中把内容截断（实测 native 收到的是没有 scheme 的残串）。
        // 两种都坏。非受控下组件自己保存文本，onChange 把值送进单例草稿即可。
        TextInput({
          placeholder: this.savedUrlHint.length > 0 ? this.savedUrlHint : 'https://jellyfin.example.com',
          controller: this.urlCtl
        })
          .id('server-url')
          .width('100%')
          .height(ThemeConstants.INPUT_HEIGHT)
          .fontSize(ThemeConstants.BODY_MEDIUM)
          // 关掉输入法预览文本：只是输入过程中的内联预显，关掉不影响功能，
          // 顺带绕开 ArkUI-X 适配层的预览文本回调路径（见类顶部注释）。
          .enablePreviewText(false)
          .backgroundColor(this.colors().cardBackground)
          .fontColor(this.colors().textPrimary)
          .placeholderColor(this.colors().textTertiary)
          // 圆角写进 border（先 borderRadius 再 border 会重置圆角）
          .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.COVER_RADIUS })
          .enterKeyType(EnterKeyType.Done)
          .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusedRing ? TvMode.isTv() ? 2 : 1 : 0,
        color: this.focusedRing ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.COVER_RADIUS
      })
      .onFocus(() => {
        this.focusedRing = true;
        this.inputActive = true;
        TvMode.trace('in focus');
      })
      .onBlur(() => {
        this.focusedRing = false;
        this.inputActive = false;
        TvMode.trace('in blur');
        this.scheduleFocusRescue();
      })
          // 输入框会吞掉方向键做光标移动，DOWN 要能走到「继续」。
          // **必须走 handOffFromInput**（nextIsButton=true）：文本→按钮的焦点转移
          // 不能直接 requestFocus，否则整页会掉进"焦点真空"（见 TvMode 的说明）。
          .onKeyEvent((event: KeyEvent) => {
            TvMode.trace(`in key ${event.keyCode}/${event.type}`);
            if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '', 'server-continue', true)) {
              event.stopPropagation();
              return;
            }
            // 回车/遥控器确定键 = 收起输入状态并把光标交回「继续」。
            // 这里刻意**不用 onSubmit**：onSubmit 的回调在页面重建后会悬空，
            // 引擎再次触发时必崩（见类顶部注释与 TvMode.handleInputEnterKey）。
            if (TvMode.handleInputEnterKey(event, () => {
              TvMode.handOffFromInput(this.getUIContext(), 'server-continue');
            })) {
              event.stopPropagation();
            }
          })
          .onChange((value: string) => {
            // 存单例：写在页面成员里会在渲染/重建中丢失（实测拿到空串）
            AppViewModel.getInstance().setDraft(DRAFT_URL, value);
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
      // 编辑态上移（见 formShift）：键盘一出，输入框与「继续」都得留在键盘上方，
      // 否则用户看不到自己在输入什么，也看不到按钮。
      .translate({ y: this.formShift() })
      .animation({ duration: 160, curve: Curve.EaseOut })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.colors().pageBackground)
    // 电视上没有触摸点按：进页面先把光标放在主按钮上。放在输入框上会自动弹软键盘，
    // 用户还没开始输入就被键盘挡住半个屏幕。
    .onAppear(() => {
      TvMode.enterPageFocus(this.getUIContext(), 'server-continue', [this.urlCtl]);
    })
    // TEMP-DIAG：看键事件到底能到哪一层
    .onKeyEvent((event: KeyEvent) => {
      TvMode.trace(`root key ${event.keyCode}/${event.type}`);
    })
  }

  aboutToDisappear(): void {
    this.pageAlive = false;
    // TEMP-DIAG
    if (this.traceTimer >= 0) {
      clearInterval(this.traceTimer);
      this.traceTimer = -1;
    }
  }
}
