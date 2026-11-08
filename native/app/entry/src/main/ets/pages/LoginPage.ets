import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../plugins/JellyfinNative';
import { SessionStore } from '../services/SessionStore';
import { SessionUtil } from '../services/SessionUtil';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { PrimaryButton } from '../components/PrimaryButton';
import { SecondaryButton } from '../components/SecondaryButton';
import { JsonUtil } from '../common/JsonUtil';
import { UiState } from '../common/UiState';
import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { PageHeader } from '../components/PageHeader';

/** 草稿 key（存 AppViewModel 单例，见其注释） */
const DRAFT_USER: string = 'login.username';

/** 草稿 key（存 AppViewModel 单例，见其注释） */
const DRAFT_PASS: string = 'login.password';

@Entry
@Component
struct LoginPage {
  // 用户名/密码刻意**不用 @State**：TextInput 的 text 绑 @State + onChange 回写，
  // 每敲一个字符都会重建 TextInput；重建发生在 IME 会话进行中时，ArkUI-X 引擎侧
  // 仍持有已释放的 onSubmit 回调指针，按「完成/回车」必现 SIGSEGV
  // （dropbox tombstone：JSTextField::CreateJsTextFieldCommonEvent 的 lambda，
  //  r0 指向已回收内存）。用普通成员保存输入值，输入过程不触发重建。
  /** 草稿 key：用户名/密码（存 AppViewModel 单例，见其注释） */
  /** 上次登录的用户名（仅作占位提示，TextInput 非受控） */
  private usernameHint: string = '';
  @State private obscurePassword: boolean = true;
  @State private status: string = UiState.INITIAL;
  @State private errorMsg: string = '';
  @State private serverLabel: string = '';
  /**
   * 当前处于编辑态的输入框 id（空串表示都不在编辑）。
   *
   * 用途：电视的软键盘占屏幕下半部分（1920×1080 上从 y≈382px 起），而键盘避让是
   * 刻意关掉的（见 TvMode.applyKeyboardAvoidMode），键盘一出就把密码框和「登录」
   * 按钮整个盖住 —— 用户看不见自己输的内容，也看不见按钮，只能盲按。编辑期间把
   * 表单整体上移即可（见 build 里的 translate + formShift）。
   */
  @State private activeField: string = '';
  /**
   * 两个输入框的编辑控制器。
   *
   * 唯一用途：进页面时 `stopEditing()` 强制结束编辑会话 —— 从地址页跳过来时软键盘
   * 常常还挂在屏幕上，而本页此时没有任何输入框在编辑，键盘会把所有按键吃掉。
   * 见 `TvMode.enterPageFocus` 的说明。
   */
  private usernameCtl: TextInputController = new TextInputController();
  private passwordCtl: TextInputController = new TextInputController();
  /** 本页是否还在前台（失焦兜底定时器据此放弃申请，理由见 ServerPage 同名字段） */
  private pageAlive: boolean = true;
  // TEMP-DIAG：焦点排障轨迹（TCL 上没有日志通道，只能画到界面上看）。修好后删掉。
  @State private traceText: string = '';
  private traceTimer: number = -1;

  aboutToAppear(): void {
    this.pageAlive = true;
    // TEMP-DIAG
    this.traceTimer = setInterval(() => {
      this.traceText = TvMode.focusTrace;
    }, 400);
    // 页面级兜底：ArkUI-X 切换页面可能重建 UIContext 并重置键盘避让，
    // 一旦退回默认 OFFSET，电视上弹键盘又会把整页顶出屏幕（见 TvMode）
    TvMode.applyKeyboardAvoidMode(this.getUIContext());
    this.serverLabel = AppViewModel.getInstance().serverUrl;
    // 预填上次登录用户名
    const lastUser: string = SessionUtil.getLastUsername();
    if (lastUser.length > 0) {
      this.usernameHint = '上次：' + lastUser;
    }
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 是否有输入框处于编辑态（决定表单是否需要上移让开软键盘）。 */
  private isEditing(): boolean {
    return this.activeField === 'login-username' || this.activeField === 'login-password';
  }

  /** 编辑态下把整张表单上移，让开软键盘（键盘盖住屏幕下半部分，见 activeField 说明）。 */
  private formShift(): number {
    return this.isEditing() && TvMode.isTv() ? -TvMode.sz(72) : 0;
  }

  /**
   * 输入框编辑态变化。
   *
   * 只按 id 记账而不是简单置 true/false：用户名→密码这种"前一个 blur 与后一个 focus
   * 同一帧到达"的切换里，后到的 blur 会把刚置上的编辑态又清掉，表单会在输入过程中
   * 抖回原位。记住"是谁在编辑"就能忽略掉前一个框的 blur。
   */
  private onFieldFocusChange(id: string, focused: boolean): void {
    TvMode.trace(`${id}:${focused ? 'on' : 'off'}`); // TEMP-DIAG
    if (focused) {
      this.activeField = id;
    } else if (this.activeField === id) {
      this.activeField = '';
      this.scheduleFocusRescue();
    }
  }

  /**
   * 输入框失焦后的焦点兜底。
   *
   * 软键盘收起（遥控器按返回键结束编辑）后，ArkUI-X 会把焦点**清空且不交给任何节点**：
   * 此时键盘已不可见、页面也没有焦点，方向键与确定键全都没反应，用户只能退出页面。
   * 这里延迟一拍确认"确实没有输入框在编辑"，再把光标放回「登录」。
   * 正常切换（用户名→密码、密码→登录按钮）都会在 180ms 内有新的焦点落脚点，
   * 因此不会抢走焦点。
   */
  private scheduleFocusRescue(): void {
    if (!TvMode.isTv()) {
      return;
    }
    setTimeout(() => {
      // 焦点已落在本页其它控件（例如密码框右侧的「显示密码」按钮）时不要抢回来：
      // 从密码框移到眼睛按钮会先触发密码框 blur，若只看"没在编辑"就会把光标拽回「登录」，
      // 遥控器上的表现是"刚按右移到眼睛，一秒后焦点自己跑掉"。
      // 登录成功正在换页时不要再回焦：dismissInput 的 clearFocus 会触发本页输入框 blur，
      // 180ms 后回焦会落到已离开的页面节点上。
      if (!this.pageAlive || this.activeField.length > 0 || this.status === UiState.SUCCESS) {
        return;
      }
      TvMode.trace('rescue'); // TEMP-DIAG
      TvMode.requestFocus(this.getUIContext(), 'login-submit');
    }, 180);
  }

  private async onLogin(): Promise<void> {
    // 重入保护：软键盘的「完成」/遥控器确定键走的是输入框的 onConfirm，绕过了按钮的
    // busy 门禁；连按会重复提交（服务端会开出多个播放会话）。
    if (this.status === UiState.LOADING) {
      return;
    }
    const vm: AppViewModel = AppViewModel.getInstance();
    const uname: string = vm.getDraft(DRAFT_USER).trim();
    const pwd: string = vm.getDraft(DRAFT_PASS);
    if (uname.length === 0 || pwd.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '请输入用户名和密码';
      // 电视上直接把光标送进缺的那个输入框：键盘随即弹出，用户能立刻补输入，
      // 不必再按方向键猜要上移几次（触屏形态下 requestFocus 是空操作）。
      TvMode.requestFocus(this.getUIContext(),
        uname.length === 0 ? 'login-username' : 'login-password');
      return;
    }
    this.status = UiState.LOADING;
    this.errorMsg = '';
    const raw: string = await JellyfinNative.login(uname, pwd);
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (!result.ok) {
      const msg: string = result.message;
      if (msg.includes('401')) {
        this.status = UiState.ERROR;
        this.errorMsg = '用户名或密码错误';
      } else if (msg.includes('403')) {
        this.status = UiState.ERROR;
        this.errorMsg = '没有权限访问该服务器';
      } else {
        this.status = UiState.ERROR;
        this.errorMsg = msg.length > 0 ? msg : '登录失败';
      }
      return;
    }
    const sessionRaw: string = JellyfinNative.getSession();
    const session: NativeResult = JellyfinNative.parseResult(sessionRaw);
    // 登录会由 C++ 随机生成 deviceId；这里统一替换为持久化的稳定值并重新 restore，
    // 使服务端 /Devices 与 /Sessions 始终对应同一台设备
    const stableDeviceId: string = await SessionStore.ensureDeviceId();
    const rawSession: string = SessionUtil.exportSessionJson();
    const payload: string = SessionUtil.stabilizeDeviceId(rawSession, stableDeviceId);
    if (payload.length > 0 && payload !== rawSession) {
      // deviceId 被替换过 → 让 C++ 会话也切到稳定标识
      JellyfinNative.restoreSession(payload);
    }
    if (payload.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '登录成功但会话无效，请重试';
      return;
    }
    const saved: boolean = await SessionStore.saveSession(payload);
    if (!saved) {
      const detail: string = SessionStore.lastWriteError;
      this.status = UiState.ERROR;
      this.errorMsg = detail.length > 0 ? `无法保存登录状态（${detail}）` : '无法保存登录状态，请重试';
      return;
    }
    const userName: string = JsonUtil.getString(session.data, 'userName',
      JsonUtil.getString(result.data, 'UserName', uname));
    const isAdmin: boolean = JsonUtil.getBoolean(session.data, 'isAdmin', false);
    AppViewModel.getInstance().setLoggedIn(userName, isAdmin);
    await SessionStore.saveLastUsername(uname);
    this.status = UiState.SUCCESS;
    // 结束编辑会话再换页：键盘不能跟着进主页（那边没有正在编辑的输入框，会挂在屏幕上
    // 吃掉所有按键）。这里只 clearFocus、不回焦 —— 本页马上要被替换，延迟回焦会落到
    // 正在拆卸的节点上（见 TvMode.dismissInput）。
    TvMode.dismissInput(this.getUIContext());
    router.replaceUrl({ url: 'pages/MainShell' });
  }

  build() {
    Column() {
      // TEMP-DIAG：焦点轨迹（只看尾部）
      Text(this.traceText.length > 190 ? '…' + this.traceText.slice(-190) : this.traceText)
        .fontSize(13)
        .fontColor('#FFFFFF')
        .backgroundColor('#000000')
        .width('100%')
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .position({ x: 0, y: 0 })
        .zIndex(99)
      PageHeader({
        title: $r('app.string.login_title'),
        showBack: false
      })
      Scroll() {
        Column() {
          Column() {
            Row() {
              SymbolGlyph($r('sys.symbol.film'))
                .fontSize(ThemeConstants.ICON_LOGO)
                .fontColor([this.colors().brandPrimary])
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .margin({ bottom: 16 })

            Text(this.serverLabel.length > 0 ? this.serverLabel : 'Jellyfin')
              .fontSize(ThemeConstants.TITLE_LARGE)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.colors().textPrimary)
              .width('100%')
              .textAlign(TextAlign.Center)
              .margin({ bottom: 28 })

            LoginTextInput({
              placeholder: this.usernameHint.length > 0 ? this.usernameHint : '用户名',
              icon: $r('sys.symbol.person'),
              controlId: 'login-username',
              nextId: 'login-password',
              controller: this.usernameCtl,
              onFocusChange: (id: string, focused: boolean) => {
                this.onFieldFocusChange(id, focused);
              },
              onChange: (value: string) => {
                AppViewModel.getInstance().setDraft(DRAFT_USER, value);
              }
            })
              .width('100%')

            SecurePasswordInput({
              obscure: this.obscurePassword,
              controller: this.passwordCtl,
              onFocusChange: (id: string, focused: boolean) => {
                this.onFieldFocusChange(id, focused);
              },
              onChange: (v: string) => {
                AppViewModel.getInstance().setDraft(DRAFT_PASS, v);
              },
              onConfirm: () => { this.onLogin(); },
              onToggleObscure: () => { this.obscurePassword = !this.obscurePassword; }
            })
              .margin({ top: 16 })

            if (this.status === UiState.ERROR && this.errorMsg.length > 0) {
              Text(this.errorMsg)
                .fontSize(ThemeConstants.META_MEDIUM)
                .fontColor(this.colors().error)
                .width('100%')
                .textAlign(TextAlign.Center)
                .margin({ top: 12 })
            }

            // 主按钮：参考项目规格（48vp / 12vp 圆角 / 品牌实底 / 品牌微光投影），加载中切换文案并禁用
            PrimaryButton({
              label: this.status === UiState.LOADING ? '登录中…' : '登录',
              // 不用 buttonEnabled:false 表示 loading：禁用会让按钮退出焦点树，
              // 电视上请求期间整页遥控器失灵（见 PrimaryButton.busy）
              buttonEnabled: true,
              busy: this.status === UiState.LOADING,
              controlId: 'login-submit',
              onTap: () => {
                this.onLogin();
              }
            })
              .margin({ top: 24 })

            // 次级按钮：浅底 + 1vp 描边（参考项目 SecondaryButton）
            SecondaryButton({
              label: '更换服务器',
              compact: true,
              controlId: 'login-change-server',
              onTap: () => {
                router.replaceUrl({ url: 'pages/ServerPage' });
              }
            })
              .margin({ top: 10 })
          }
          .padding({ left: 24, right: 24, top: 24, bottom: 24 })
          .width('100%')
          .constraintSize({ maxWidth: TvMode.formMaxWidth() })
          // 编辑态上移（见 formShift）：键盘一出，两个输入框和「登录」都得留在键盘上方
          .translate({ y: this.formShift() })
          .animation({ duration: 160, curve: Curve.EaseOut })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .align(Alignment.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
    // 电视上把初始光标放在「登录」：放在输入框会一进页面就弹软键盘。
    // 必须走 enterPageFocus（先 stopEditing 收掉上一页带过来的软键盘）：
    // 键盘留在屏幕上而本页没有输入框在编辑时，按键全被输入法吃掉，整页会变成死页。
    .onAppear(() => {
      TvMode.enterPageFocus(this.getUIContext(), 'login-submit', [this.usernameCtl, this.passwordCtl]);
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

@Component
struct LoginTextInput {

  @State private focusedRing: boolean = false;
  @Prop placeholder: string = '';
  @Prop icon: Resource = $r('sys.symbol.person');
  /** 供焦点控制器 requestFocus 使用 */
  @Prop controlId: string = '';
  /** 电视上按软键盘「下一项」/DOWN 时聚焦的控件 id */
  @Prop nextId: string = '';
  /** TextInput 的控制器（页面用来强制结束编辑会话，见 TvMode.enterPageFocus） */
  controller: TextInputController = new TextInputController();
  /** 编辑态变化回调（页面据此把表单上移，让开软键盘） */
  onFocusChange: (id: string, focused: boolean) => void = (_id: string, _focused: boolean) => {};
  onChange: (value: string) => void = (_value: string) => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Row({ space: 0 }) {
      Row() {
        SymbolGlyph(this.icon)
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontColor([this.colors().textTertiary])
      }
        .width(ThemeConstants.INPUT_HEIGHT)
        .height(ThemeConstants.INPUT_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      // 非受控：不传 text（理由见 ServerPage 的说明）
      TextInput({ placeholder: this.placeholder, controller: this.controller })
        .id(this.controlId)
        .layoutWeight(1)
        .height(ThemeConstants.INPUT_HEIGHT)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .placeholderColor(this.colors().textTertiary)
        .backgroundColor(Color.Transparent)
        .enterKeyType(EnterKeyType.Next)
        .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusedRing ? TvMode.isTv() ? TvMode.focusRingWidth() : 1 : 0,
        color: this.focusedRing ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.COVER_RADIUS
      })
      .onFocus(() => {
        this.focusedRing = true;
        this.onFocusChange(this.controlId, true);
      })
      .onBlur(() => {
        this.focusedRing = false;
        this.onFocusChange(this.controlId, false);
      })
        .onKeyEvent((event: KeyEvent) => {
          // 用户名 → 密码：两个都是文本框，引擎自己会把编辑会话搬过去（实测可行），
          // 所以这里走普通 requestFocus，不能走 handOffFromInput。
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '', this.nextId)) {
            event.stopPropagation();
            return;
          }
          // 回车 = 跳到下一项（密码框）。不用 onSubmit：它在页面重建后会悬空，
          // 引擎再触发时必崩（见 TvMode.handleInputEnterKey 的说明）。
          if (TvMode.handleInputEnterKey(event, () => {
            TvMode.requestFocus(this.getUIContext(), this.nextId);
          })) {
            event.stopPropagation();
          }
        })
        .onChange((value: string) => {
          this.onChange(value);
        })
    }
    .width('100%')
    .height(ThemeConstants.INPUT_HEIGHT)
    .backgroundColor(this.colors().cardBackground)
    // 圆角必须写进 border：先 borderRadius 再 border 会把圆角重置为直角
    .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.COVER_RADIUS })
  }
}

/** 带显示/隐藏密码切换的输入框 */
@Component
struct SecurePasswordInput {

  /**
   * 当前聚焦的子控件（`login-password` / `login-eye`），空串表示无。
   *
   * 原本用单个 `focusedRing` 布尔表示，但密码框和右侧「显示密码」按钮是同一行里的
   * 两个独立焦点目标：共用一个标志会出现"聚焦按钮时输入框也亮环"的现象
   * （电视上一眼就能看出来是两个焦点）。
   */
  @State private focusKey: string = '';
  @Prop obscure: boolean = true;
  /** TextInput 的控制器（页面用来强制结束编辑会话，见 TvMode.enterPageFocus） */
  controller: TextInputController = new TextInputController();
  /** 编辑态变化回调（页面据此把表单上移，让开软键盘） */
  onFocusChange: (id: string, focused: boolean) => void = (_id: string, _focused: boolean) => {};
  onChange: (value: string) => void = (_value: string) => {};
  /** 回车/确定键的确认动作（由父组件注入，一般是"登录"） */
  onConfirm: () => void = () => {};
  onToggleObscure: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Row({ space: 0 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.lock'))
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontColor([this.colors().textTertiary])
      }
        .width(ThemeConstants.INPUT_HEIGHT)
        .height(ThemeConstants.INPUT_HEIGHT)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
      // 非受控：不传 text（理由见 ServerPage 的说明）
      TextInput({ placeholder: '密码', controller: this.controller })
        .id('login-password')
        .layoutWeight(1)
        .height(ThemeConstants.INPUT_HEIGHT)
        .type(this.obscure ? InputType.Password : InputType.Normal)
        // 关掉 TextInput 自带的"小眼睛"：本页用自己的按钮做显示/隐藏切换，
        // 内置图标在电视上渲染成一团灰点（位于输入区右侧），看着像脏点。
        .showPasswordIcon(false)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .backgroundColor(Color.Transparent)
        .fontColor(this.colors().textPrimary)
        .placeholderColor(this.colors().textTertiary)
        .enterKeyType(EnterKeyType.Done)
        .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusKey === 'login-password' ? TvMode.isTv() ? TvMode.focusRingWidth() : 1 : 0,
        color: this.focusKey === 'login-password' ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.COVER_RADIUS
      })
      .onFocus(() => {
        this.focusKey = 'login-password';
        this.onFocusChange('login-password', true);
      })
      .onBlur(() => {
        if (this.focusKey === 'login-password') {
          this.focusKey = '';
        }
        this.onFocusChange('login-password', false);
      })
        .onKeyEvent((event: KeyEvent) => {
          // DOWN 去向是「登录」按钮 → 必须走 handOffFromInput（文本→按钮直接
          // requestFocus 会留下"焦点真空"，整页遥控器失灵）；UP 回用户名框是文本框，
          // 用普通 requestFocus 即可。
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            'login-username', 'login-submit', true)) {
            event.stopPropagation();
            return;
          }
          // 回车 = 登录。不用 TextInput.onSubmit：它在页面重建后会悬空，
          // 引擎再触发时必崩（见 TvMode.handleInputEnterKey 的说明）。
          if (TvMode.handleInputEnterKey(event, () => {
            this.onConfirm();
          })) {
            event.stopPropagation();
          }
        })
        .onChange((value: string) => {
          this.onChange(value);
        })
      Button() {
        SymbolGlyph(this.obscure ? $r('sys.symbol.eye') : $r('sys.symbol.eye_slash'))
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontColor([this.colors().textTertiary])
      }
        .id('login-eye')
        .width(ThemeConstants.INPUT_HEIGHT)
        .height(ThemeConstants.INPUT_HEIGHT)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .focusable(true)
        .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusKey === 'login-eye' ? TvMode.focusRingWidth() : 0,
        color: this.focusKey === 'login-eye' ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.INPUT_HEIGHT / 2
      })
      .onFocus(() => {
        this.focusKey = 'login-eye';
        // 焦点已不在密码框：告诉页面"编辑态结束"，让表单回到居中位置
        this.onFocusChange('login-eye', true);
      })
      .onBlur(() => {
        if (this.focusKey === 'login-eye') {
          this.focusKey = '';
        }
        this.onFocusChange('login-eye', false);
      })
        .onClick(() => {
          this.onToggleObscure();
        })
        // 遥控器确定键：ArkUI-X 不会把 DPAD_CENTER 交给 onClick，这里自己触发（见 TvMode）
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleConfirmKey(event, () => {
            this.onToggleObscure();
          })) {
            event.stopPropagation();
          }
        })
    }
    .width('100%')
    .height(ThemeConstants.INPUT_HEIGHT)
    .backgroundColor(this.colors().cardBackground)
    .border({ width: 1, color: this.colors().divider, radius: ThemeConstants.COVER_RADIUS })
  }
}
