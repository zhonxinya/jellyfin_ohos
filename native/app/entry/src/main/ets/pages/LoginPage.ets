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

  aboutToAppear(): void {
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

  private async onLogin(): Promise<void> {
    const vm: AppViewModel = AppViewModel.getInstance();
    const uname: string = vm.getDraft(DRAFT_USER).trim();
    const pwd: string = vm.getDraft(DRAFT_PASS);
    if (uname.length === 0 || pwd.length === 0) {
      this.status = UiState.ERROR;
      this.errorMsg = '请输入用户名和密码';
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
    router.replaceUrl({ url: 'pages/MainShell' });
  }

  build() {
    Column() {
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
              onChange: (value: string) => {
                AppViewModel.getInstance().setDraft(DRAFT_USER, value);
              }
            })
              .width('100%')

            SecurePasswordInput({
              obscure: this.obscurePassword,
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
              buttonEnabled: this.status !== UiState.LOADING,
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
    // 电视上把初始光标放在「登录」：放在输入框会一进页面就弹软键盘
    .onAppear(() => {
      TvMode.requestFocus(this.getUIContext(), 'login-submit');
    })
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
      TextInput({ placeholder: this.placeholder })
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
        width: this.focusedRing ? TvMode.isTv() ? 2 : 1 : 0,
        color: this.focusedRing ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.COVER_RADIUS
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
        .onKeyEvent((event: KeyEvent) => {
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

  @State private focusedRing: boolean = false;
  @Prop obscure: boolean = true;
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
      TextInput({ placeholder: '密码' })
        .id('login-password')
        .layoutWeight(1)
        .height(ThemeConstants.INPUT_HEIGHT)
        .type(this.obscure ? InputType.Password : InputType.Normal)
        .fontSize(ThemeConstants.BODY_MEDIUM)
        .backgroundColor(Color.Transparent)
        .fontColor(this.colors().textPrimary)
        .placeholderColor(this.colors().textTertiary)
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
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
            'login-username', 'login-submit')) {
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
        width: this.focusedRing ? TvMode.focusRingWidth() : 0,
        color: this.focusedRing ? this.colors().brandPrimary : Color.Transparent,
        radius: ThemeConstants.INPUT_HEIGHT / 2
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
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
