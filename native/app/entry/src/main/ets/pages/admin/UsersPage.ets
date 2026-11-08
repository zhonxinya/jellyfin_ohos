import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../../plugins/JellyfinNative';
import { JsonUtil } from '../../common/JsonUtil';
import { UiState } from '../../common/UiState';
import { ThemeColors, ThemeConstants } from '../../common/ThemeConstants';
import { AppViewModel } from '../../viewmodel/AppViewModel';
import { PageHeader } from '../../components/PageHeader';
import { LoadingState } from '../../components/LoadingState';
import { EmptyState } from '../../components/EmptyState';
import { PrimaryButton } from '../../components/PrimaryButton';
import { SecondaryButton } from '../../components/SecondaryButton';
import { DangerButton } from '../../components/DangerButton';
import { AppIconButton } from '../../components/AppIconButton';
import { TvMode } from '../../common/TvMode';

interface UserInfo {
  id: string;
  name: string;
  isAdmin: boolean;
  isDisabled: boolean;
  isHidden: boolean;
  policy: ESObject | null;
  configuration: ESObject | null;
}

const EMPTY_USER: UserInfo = {
  id: '',
  name: '',
  isAdmin: false,
  isDisabled: false,
  isHidden: false,
  policy: null,
  configuration: null
};

function parseUser(item: Object): UserInfo {
  const obj: ESObject = item as ESObject;
  const policy: ESObject | null = JsonUtil.getObject(obj, 'Policy');
  const policyLower: ESObject | null = policy === null ? JsonUtil.getObject(obj, 'policy') : policy;
  const configuration: ESObject | null = JsonUtil.getObject(obj, 'Configuration');
  const configurationLower: ESObject | null = configuration === null ? JsonUtil.getObject(obj, 'configuration') : configuration;
  return {
    id: JsonUtil.getString(obj, 'Id', JsonUtil.getString(obj, 'id', '')),
    name: JsonUtil.getString(obj, 'Name', JsonUtil.getString(obj, 'name', '未命名用户')),
    isAdmin: JsonUtil.getBoolean(policyLower, 'IsAdministrator',
      JsonUtil.getBoolean(policyLower, 'isAdministrator', false)),
    isDisabled: JsonUtil.getBoolean(policyLower, 'IsDisabled',
      JsonUtil.getBoolean(policyLower, 'isDisabled', false)),
    isHidden: JsonUtil.getBoolean(policyLower, 'IsHidden',
      JsonUtil.getBoolean(policyLower, 'isHidden', false)),
    policy: policyLower,
    configuration: configurationLower
  };
}

@Entry
@Component
struct UsersPage {
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private users: UserInfo[] = [];
  @State private actionMessage: string = '';
  @State private actionBusy: boolean = false;
  @State private loggedInUserId: string = '';

  @State private showCreateForm: boolean = false;
  @State private createName: string = '';
  @State private createPassword: string = '';

  @State private editingUser: UserInfo | null = null;
  @State private editPolicy: ESObject | null = null;
  @State private editConfiguration: ESObject | null = null;

  @State private showDeleteConfirm: boolean = false;
  @State private pendingDelete: UserInfo = EMPTY_USER;
  @State private showAdminConfirm: boolean = false;
  @State private pendingAdminValue: boolean = false;
  @State private adminChangeConfirmed: boolean = false;

  /**
   * 弹层关闭后要把光标还给谁（打开弹层的那个按钮/行）。
   * 弹层里的节点随 `if` 一起卸载，焦点不会自动回收 —— 电视上弹一次再关掉，整页遥控器失效。
   */
  private focusReturnId: string = 'user-create';
  /** 当前获得焦点的设置行（焦点环显式状态；stateStyles.focused 本平台只加不清） */
  @State private focusedRow: string = '';
  /** 开关行内容实测高度（电视焦点层要对齐行高，见 SwitchRowBody） */
  @State private switchRowHeight: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.loggedInUserId = this.detectCurrentUserId();
    this.reload();
  }

  private detectCurrentUserId(): string {
    const result: NativeResult = JellyfinNative.parseResult(JellyfinNative.getSession());
    if (!result.ok || result.data === null) {
      return '';
    }
    return JsonUtil.getString(result.data, 'userId', JsonUtil.getString(result.data, 'UserId', ''));
  }

  private async reload(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    this.status = UiState.LOADING;
    this.errorMsg = '';
    const result: NativeResult = JellyfinNative.parseResult(await JellyfinNative.adminListUsers());
    if (!result.ok) {
      this.users = [];
      this.status = UiState.ERROR;
      this.errorMsg = result.message.length > 0 ? result.message : '加载用户失败';
      return;
    }
    const items: Object[] = JsonUtil.extractItems(result.data);
    const parsed: UserInfo[] = [];
    for (let i = 0; i < items.length; i++) {
      const user: UserInfo = parseUser(items[i]);
      if (user.id.length > 0) {
        parsed.push(user);
      }
    }
    this.users = parsed;
    this.status = parsed.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
  }

  private cloneObject(source: ESObject | null): ESObject {
    const copy: ESObject | null = JsonUtil.parseObject(JsonUtil.toPretty(source));
    if (copy !== null) {
      return copy;
    }
    const empty: ESObject | null = JsonUtil.parseObject('{}');
    return empty === null ? ({} as ESObject) : empty;
  }

  private encoded(value: string): string {
    return encodeURIComponent(value);
  }

  private actionError(raw: string, fallback: string): string {
    const result: NativeResult = JellyfinNative.parseResult(raw);
    if (result.ok) {
      return '';
    }
    return result.message.length > 0 ? result.message : fallback;
  }

  private isCurrentLoggedInAdmin(user: UserInfo): boolean {
    const vm: AppViewModel = AppViewModel.getInstance();
    if (!vm.isAdmin) {
      return false;
    }
    if (this.loggedInUserId.length > 0 && user.id === this.loggedInUserId) {
      return true;
    }
    return vm.userName.length > 0 && user.name === vm.userName;
  }

  private async createUser(): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    const name: string = this.createName.trim();
    if (name.length === 0) {
      this.actionMessage = '请输入用户名';
      return;
    }
    this.actionBusy = true;
    this.actionMessage = '';
    const password: string = this.createPassword;
    const body: string = password.length > 0
      ? JSON.stringify({ Name: name, Password: password })
      : JSON.stringify({ Name: name });
    const message: string = this.actionError(
      await JellyfinNative.adminGenericPost('/Users/New', body), '创建用户失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.actionMessage = message;
      return;
    }
    this.showCreateForm = false;
    this.createName = '';
    this.createPassword = '';
    this.actionMessage = '用户已创建';
    this.reload();
    this.refocus('user-create');
  }

  private requestDelete(user: UserInfo, index: number): void {
    if (this.actionBusy) {
      return;
    }
    if (this.isCurrentLoggedInAdmin(user)) {
      this.actionMessage = '为避免锁定当前会话，不能删除当前登录管理员';
      return;
    }
    this.pendingDelete = user;
    this.focusReturnId = `user-del-${index}`;
    this.showDeleteConfirm = true;
  }

  private async deleteUser(): Promise<void> {
    if (this.actionBusy || this.pendingDelete.id.length === 0) {
      return;
    }
    if (this.isCurrentLoggedInAdmin(this.pendingDelete)) {
      this.closeDelete();
      this.actionMessage = '为避免锁定当前会话，不能删除当前登录管理员';
      return;
    }
    this.closeDelete();
    this.actionBusy = true;
    this.actionMessage = '';
    const path: string = `/Users/${this.encoded(this.pendingDelete.id)}`;
    const message: string = this.actionError(await JellyfinNative.adminGenericDelete(path), '删除用户失败');
    this.actionBusy = false;
    if (message.length > 0) {
      this.actionMessage = message;
      return;
    }
    this.actionMessage = `用户“${this.pendingDelete.name}”已删除`;
    this.pendingDelete = EMPTY_USER;
    this.reload();
    // 被删的卡片连同它的「删除」按钮一起消失，光标回到「+」
    this.refocus('user-create');
  }

  private async openEdit(user: UserInfo, index: number): Promise<void> {
    if (this.actionBusy) {
      return;
    }
    this.focusReturnId = `user-edit-${index}`;
    this.actionMessage = '';
    const detailResult: NativeResult = JellyfinNative.parseResult(
      await JellyfinNative.adminGenericGet(`/Users/${this.encoded(user.id)}`));
    if (!detailResult.ok || detailResult.data === null) {
      this.actionMessage = detailResult.message.length > 0 ? detailResult.message : '加载用户详情失败';
      return;
    }
    const detail: UserInfo = parseUser(detailResult.data as Object);
    this.editingUser = detail;
    this.editPolicy = this.cloneObject(detail.policy);
    this.editConfiguration = this.cloneObject(detail.configuration);
    this.adminChangeConfirmed = false;
  }

  private closeEdit(): void {
    if (this.actionBusy) {
      return;
    }
    this.editingUser = null;
    this.editPolicy = null;
    this.editConfiguration = null;
    // 弹层节点随 if 卸载，焦点不会自动回收 —— 不还给「编辑」按钮，整页遥控器就哑了
    this.refocus();
  }

  private closeCreate(): void {
    this.showCreateForm = false;
    this.createName = '';
    this.createPassword = '';
    this.actionMessage = '';
    this.refocus('user-create');
  }

  private closeDelete(): void {
    this.showDeleteConfirm = false;
    this.refocus();
  }

  private closeAdminConfirm(): void {
    this.showAdminConfirm = false;
    // 光标回到「管理员」那一行，用户能立刻看到结果、继续改别的
    this.refocus('user-edit-row-IsAdministrator');
  }

  /** 弹层关闭/打开时把光标放到目标控件（空串表示用打开时记下的那个）。 */
  private refocus(id: string = ''): void {
    const target: string = id.length > 0 ? id : this.focusReturnId;
    if (target.length === 0) {
      return;
    }
    // 必须走 UIContext 通道：全局 focusControl 对**弹层内**新建的节点返回 false
    // （实测编辑弹层打开后光标停在遮罩后的「编辑」上，整层按键无响应）；
    // 同一 id 走 getFocusController().requestFocus 能命中。弹层节点登记略晚，
    // 连补两拍防止 onAppear 时还没进焦点树。
    const uiContext: UIContext = this.getUIContext();
    TvMode.requestFocus(uiContext, target);
    setTimeout(() => {
      TvMode.requestFocus(uiContext, target);
    }, 150);
    setTimeout(() => {
      TvMode.requestFocus(uiContext, target);
    }, 400);
  }

  /** 设置行被确定键/点击触发：整行切换（Toggle 自身不可聚焦，见 ToggleRow）。 */
  private togglePolicyRow(key: string): void {
    if (this.actionBusy || this.editingUser === null || this.isCurrentLoggedInAdmin(this.editingUser)) {
      return;
    }
    const next: boolean = !this.policyBoolean(key);
    if (key === 'IsAdministrator') {
      this.requestAdminChange(next);
      return;
    }
    this.editPolicy = this.updateObjectBoolean(this.editPolicy, key, next);
  }

  private toggleConfigurationRow(key: string): void {
    if (this.actionBusy || this.editingUser === null || this.isCurrentLoggedInAdmin(this.editingUser)) {
      return;
    }
    this.editConfiguration = this.updateObjectBoolean(this.editConfiguration, key, !this.configurationBoolean(key));
  }

  private policyBoolean(key: string): boolean {
    return JsonUtil.getBoolean(this.editPolicy, key, false);
  }

  private configurationBoolean(key: string): boolean {
    return JsonUtil.getBoolean(this.editConfiguration, key, false);
  }

  private configurationText(key: string): string {
    return JsonUtil.getString(this.editConfiguration, key, '');
  }

  private updateObjectBoolean(source: ESObject | null, key: string, value: boolean): ESObject {
    const copy: ESObject = this.cloneObject(source);
    const map: Record<string, Object> = copy as Record<string, Object>;
    map[key] = value as Object;
    return copy;
  }

  private updateObjectText(source: ESObject | null, key: string, value: string): ESObject {
    const copy: ESObject = this.cloneObject(source);
    const map: Record<string, Object> = copy as Record<string, Object>;
    map[key] = value as Object;
    return copy;
  }

  private requestAdminChange(value: boolean): void {
    if (this.editingUser === null || this.actionBusy) {
      return;
    }
    if (this.isCurrentLoggedInAdmin(this.editingUser)) {
      this.actionMessage = '为避免锁定当前会话，不能修改当前登录管理员';
      return;
    }
    this.pendingAdminValue = value;
    this.adminChangeConfirmed = false;
    this.showAdminConfirm = true;
  }

  private confirmAdminChange(): void {
    if (this.actionBusy || this.editingUser === null) {
      return;
    }
    if (this.isCurrentLoggedInAdmin(this.editingUser)) {
      this.closeAdminConfirm();
      this.actionMessage = '为避免锁定当前会话，不能修改当前登录管理员';
      return;
    }
    this.editPolicy = this.updateObjectBoolean(this.editPolicy, 'IsAdministrator', this.pendingAdminValue);
    this.adminChangeConfirmed = true;
    this.closeAdminConfirm();
  }

  private async saveUser(): Promise<void> {
    if (this.actionBusy || this.editingUser === null || this.editPolicy === null ||
      this.editConfiguration === null) {
      return;
    }
    if (this.isCurrentLoggedInAdmin(this.editingUser)) {
      this.actionMessage = '为避免锁定当前会话，不能修改当前登录管理员';
      return;
    }
    if (this.policyBoolean('IsAdministrator') !== this.editingUser.isAdmin && !this.adminChangeConfirmed) {
      this.pendingAdminValue = this.policyBoolean('IsAdministrator');
      this.showAdminConfirm = true;
      return;
    }
    this.actionBusy = true;
    this.actionMessage = '';
    const userId: string = this.editingUser.id;
    const policyPath: string = `/Users/${this.encoded(userId)}/Policy`;
    const policyMessage: string = this.actionError(
      await JellyfinNative.adminGenericPost(policyPath, JsonUtil.toPretty(this.editPolicy)), '保存用户策略失败');
    if (policyMessage.length > 0) {
      this.actionBusy = false;
      this.actionMessage = policyMessage;
      return;
    }
    const configurationPath: string = `/Users/Configuration?userId=${this.encoded(userId)}`;
    const configurationMessage: string = this.actionError(
      await JellyfinNative.adminGenericPost(configurationPath, JsonUtil.toPretty(this.editConfiguration)), '保存用户配置失败');
    this.actionBusy = false;
    if (configurationMessage.length > 0) {
      this.actionMessage = configurationMessage;
      return;
    }
    this.actionMessage = '用户设置已保存';
    this.closeEdit();
    this.reload();
  }

  @Builder
  UserCard(user: UserInfo, index: number) {
    Row({ space: 10 }) {
      Column({ space: 5 }) {
        Row({ space: 8 }) {
          Text(user.name)
            .fontSize(ThemeConstants.TITLE_MEDIUM)
            .fontColor(this.colors().textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (user.isAdmin) {
            Text('管理员')
              .fontSize(ThemeConstants.LABEL_SMALL)
              .fontColor(this.colors().onBrand)
              .backgroundColor(this.colors().brandPrimary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(4)
          }
        }
        Text(`ID：${user.id}`)
          .fontSize(ThemeConstants.META_SMALL)
          .fontColor(this.colors().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(user.isDisabled ? '已禁用' : (user.isHidden ? '隐藏用户' : '可登录'))
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(user.isDisabled ? this.colors().error : this.colors().textSecondary)
        if (this.isCurrentLoggedInAdmin(user)) {
          // 「删除」对当前账号是禁用的：与其让用户点了才看到拒绝提示，不如直接说明原因
          Text('当前登录账号（不能删除自己）')
            .fontSize(ThemeConstants.LABEL_SMALL)
            .fontColor(this.colors().warning)
            .width('100%')
        }
      }
      .layoutWeight(1)
      // 行内小按钮用 Modal 组件（自带焦点环 + 确定键处理），裸 Button 在电视上按确定键没反应
      SecondaryButton({
        label: '编辑',
        fullWidth: false,
        compact: true,
        busy: this.actionBusy,
        controlId: `user-edit-${index}`,
        onTap: () => {
          this.openEdit(user, index);
        }
      })
      DangerButton({
        label: '删除',
        fullWidth: false,
        compact: true,
        busy: this.actionBusy,
        buttonEnabled: !this.isCurrentLoggedInAdmin(user),
        controlId: `user-del-${index}`,
        onTap: () => {
          this.requestDelete(user, index);
        }
      })
    }
    .width('100%')
    .padding(14)
    .backgroundColor(this.colors().cardBackground)
    .borderRadius(10)
  }

  /** 开关行内容（不参与焦点，电视上由透明标签按钮覆盖）。 */
  @Builder
  SwitchRowBody(label: string, on: boolean) {
    Row() {
      Text(label)
        .fontSize(ThemeConstants.TITLE_MEDIUM)
        .fontColor(this.colors().textPrimary)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: on })
        .selectedColor(this.colors().brandPrimary)
        .enabled(!this.actionBusy && this.editingUser !== null && !this.isCurrentLoggedInAdmin(this.editingUser))
        .focusable(false)
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .padding({ top: 8, bottom: 8 })
    // 只用于电视焦点层的高度：Button(' ') 的 100% 会撑满外层 Scroll 视口，
    // 必须取内容实测高度（同 SettingCell.bodyHeight 的处理）。
    .onAreaChange((_old: Area, now: Area) => {
      const h: number = Number(now.height);
      if (h > 0 && Math.abs(h - this.switchRowHeight) > 1) {
        this.switchRowHeight = h;
      }
    })
  }

  /**
   * 策略开关行。
   *
   * 值**不**当参数传（`@Builder` 参数按值传递，状态变了不会重算 —— 见 ShortVideoPage.RailButton
   * 的踩坑记录），一律在函数体里按 key 读当前状态。
   *
   * 电视可达性：本平台只把「文字标签 Button」登记为焦点目标，
   * `Button({type}) { 自定义子节点 }` 拿不到焦点（见 SettingCell 顶部注释）。
   * 所以电视上内容层不聚焦，上面盖一个透明 `Button(' ')` 焦点层；
   * `Toggle` 本身也不可聚焦、不参与命中测试，确定键由焦点层切换整行。
   */
  @Builder
  ToggleRow(label: string, key: string) {
    if (TvMode.isTv()) {
      Stack({ alignContent: Alignment.TopStart }) {
        this.SwitchRowBody(label, this.policyBoolean(key))
        Button(' ')
          .id(`user-edit-row-${key}`)
          .width('100%')
          .height(this.switchRowHeight > 0 ? this.switchRowHeight : TvMode.sz(44))
          .backgroundColor(Color.Transparent)
          .border({
            width: this.focusedRow === `user-edit-row-${key}` ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: 8
          })
          .focusable(true)
          .onFocus(() => {
            this.focusedRow = `user-edit-row-${key}`;
          })
          .onBlur(() => {
            if (this.focusedRow === `user-edit-row-${key}`) {
              this.focusedRow = '';
            }
          })
          .onClick(() => {
            this.togglePolicyRow(key);
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => { this.togglePolicyRow(key); })) {
              event.stopPropagation();
            }
          })
      }
      .width('100%')
    } else {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        this.SwitchRowBody(label, this.policyBoolean(key))
      }
      .width('100%')
      .padding(0)
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        this.togglePolicyRow(key);
      })
    }
  }

  /** 用户偏好开关行 —— 同上，值在函数体内读取。 */
  @Builder
  ConfigurationToggleRow(label: string, key: string) {
    if (TvMode.isTv()) {
      Stack({ alignContent: Alignment.TopStart }) {
        this.SwitchRowBody(label, this.configurationBoolean(key))
        Button(' ')
          .id(`user-edit-cfg-${key}`)
          .width('100%')
          .height(this.switchRowHeight > 0 ? this.switchRowHeight : TvMode.sz(44))
          .backgroundColor(Color.Transparent)
          .border({
            width: this.focusedRow === `user-edit-cfg-${key}` ? TvMode.focusRingWidth() : 0,
            color: this.colors().brandPrimary,
            radius: 8
          })
          .focusable(true)
          .onFocus(() => {
            this.focusedRow = `user-edit-cfg-${key}`;
          })
          .onBlur(() => {
            if (this.focusedRow === `user-edit-cfg-${key}`) {
              this.focusedRow = '';
            }
          })
          .onClick(() => {
            this.toggleConfigurationRow(key);
          })
          .onKeyEvent((event: KeyEvent) => {
            if (TvMode.handleConfirmKey(event, () => { this.toggleConfigurationRow(key); })) {
              event.stopPropagation();
            }
          })
      }
      .width('100%')
    } else {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        this.SwitchRowBody(label, this.configurationBoolean(key))
      }
      .width('100%')
      .padding(0)
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        this.toggleConfigurationRow(key);
      })
    }
  }

  @Builder
  EditForm() {
    if (this.editingUser !== null) {
      Column() {
        // 用户策略 + 用户偏好 + 按钮在 1080p 电视上超过一屏，不套 Scroll 时
        // 「保存/取消」落在屏幕外、焦点申请后也看不见（实测 bounds=[0,0][0,0]）。
        Scroll() {
          Column({ space: 10 }) {
            Text(`编辑用户：${this.editingUser.name}`)
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
              .width('100%')
            if (this.isCurrentLoggedInAdmin(this.editingUser)) {
              Text('当前登录管理员受保护，不能删除或修改。')
                .fontSize(ThemeConstants.LABEL_SMALL)
                .fontColor(this.colors().error)
                .width('100%')
            }
            Text('用户策略')
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
              .width('100%')
            this.ToggleRow('管理员', 'IsAdministrator')
            this.ToggleRow('禁用登录', 'IsDisabled')
            this.ToggleRow('隐藏用户', 'IsHidden')
            this.ToggleRow('允许媒体播放', 'EnableMediaPlayback')
            this.ToggleRow('允许远程访问', 'EnableRemoteAccess')
            this.ToggleRow('允许视频转码', 'EnableVideoPlaybackTranscoding')
            this.ToggleRow('允许音频转码', 'EnableAudioPlaybackTranscoding')
            this.ToggleRow('允许下载', 'EnableContentDownloading')
            Text('用户偏好')
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.colors().textSecondary)
              .width('100%')
            TextInput({ text: this.configurationText('AudioLanguagePreference'), placeholder: '音频语言偏好（可选）' })
              .id('user-edit-audio-lang')
              .width('100%')
              .enabled(!this.actionBusy && !this.isCurrentLoggedInAdmin(this.editingUser))
              .onChange((value: string) => {
                this.editConfiguration = this.updateObjectText(this.editConfiguration, 'AudioLanguagePreference', value);
              })
              // 输入框会吞掉方向键做光标移动：UP 回最后一个开关行、DOWN 到下一个输入框
              .onKeyEvent((event: KeyEvent) => {
                if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                  'user-edit-row-EnableContentDownloading', 'user-edit-subtitle-lang')) {
                  event.stopPropagation();
                }
              })
            TextInput({ text: this.configurationText('SubtitleLanguagePreference'), placeholder: '字幕语言偏好（可选）' })
              .id('user-edit-subtitle-lang')
              .width('100%')
              .enabled(!this.actionBusy && !this.isCurrentLoggedInAdmin(this.editingUser))
              .onChange((value: string) => {
                this.editConfiguration = this.updateObjectText(this.editConfiguration, 'SubtitleLanguagePreference', value);
              })
              // DOWN 去向是开关行（按钮）→ nextIsButton=true，走 handOffFromInput（见 TvMode）
              .onKeyEvent((event: KeyEvent) => {
                if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                  'user-edit-audio-lang', 'user-edit-cfg-EnableNextEpisodeAutoPlay', true)) {
                  event.stopPropagation();
                }
              })
            this.ConfigurationToggleRow('自动播放下一集', 'EnableNextEpisodeAutoPlay')
            this.ConfigurationToggleRow('播放默认音轨', 'PlayDefaultAudioTrack')
            this.ConfigurationToggleRow('记住音轨选择', 'RememberAudioSelections')
            this.ConfigurationToggleRow('记住字幕选择', 'RememberSubtitleSelections')
            if (this.actionMessage.length > 0) {
              Text(this.actionMessage)
                .fontSize(ThemeConstants.LABEL_SMALL)
                .fontColor(this.colors().error)
                .width('100%')
            }
            Row({ space: 8 }) {
              SecondaryButton({
                label: '取消',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-edit-cancel',
                onTap: () => {
                  this.closeEdit();
                }
              })
                .layoutWeight(1)
              PrimaryButton({
                label: this.actionBusy ? '保存中...' : '保存',
                fullWidth: false,
                busy: this.actionBusy,
                buttonEnabled: !this.isCurrentLoggedInAdmin(this.editingUser),
                controlId: 'user-edit-save',
                onTap: () => {
                  this.saveUser();
                }
              })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .padding(20)
          .backgroundColor(this.colors().cardBackground)
          .borderRadius(12)
          .width('100%')
          .onClick(() => {
            // Keep dialog content clicks from dismissing the scrim.
          })
        }
        .width('90%')
        .constraintSize({ maxHeight: '92%' })
        .scrollBar(BarState.Auto)
        .borderRadius(12)
        .onClick(() => {
          // Keep dialog content clicks from dismissing the scrim.
        })
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.colors().scrim)
      // 弹层内的节点是新建的，焦点不会自己落进来（电视上需显式申请）
      .onAppear(() => {
        // 用户策略行是 ToggleRow → `user-edit-row-*`；
        // 用户偏好行才是 ConfigurationToggleRow → `user-edit-cfg-*`。
        this.refocus('user-edit-row-IsAdministrator');
      })
      // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
      .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
      .onClick(() => {
        this.closeEdit();
      })
    }
  }

  /**
   * 电视返回键：先关最上层弹层，再让路由出栈。
   * 之前弹层开着按返回会直接把整页弹掉，用户体感像"对话框把我踢出去了"。
   */
  onBackPress(): boolean {
    if (this.showAdminConfirm) {
      this.closeAdminConfirm();
      return true;
    }
    if (this.showDeleteConfirm) {
      this.closeDelete();
      return true;
    }
    if (this.editingUser !== null) {
      this.closeEdit();
      return true;
    }
    if (this.showCreateForm) {
      this.closeCreate();
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      Column() {
        PageHeader({ title: '用户', onBack: () => { router.back(); } })
        if (this.actionMessage.length > 0 && !this.showCreateForm && this.editingUser === null && !this.showDeleteConfirm && !this.showAdminConfirm) {
          Text(this.actionMessage)
            .fontSize(ThemeConstants.LABEL_SMALL)
            .fontColor(this.actionMessage.indexOf('失败') >= 0 || this.actionMessage.indexOf('不能') >= 0 ? this.colors().error : this.colors().success)
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 6 })
        }
        if (this.status !== UiState.SUCCESS) {
          if (this.status === UiState.LOADING || this.status === UiState.REFRESHING) {
            LoadingState()
          } else if (this.status === UiState.ERROR) {
            EmptyState({
              message: this.errorMsg.length > 0 ? this.errorMsg : '加载失败',
              actionLabel: '重试',
              onAction: () => { this.reload(); }
            })
          } else if (this.status === UiState.EMPTY) {
            EmptyState({ message: '当前没有用户' })
          }
        } else {
          List({ space: 8 }) {
            ForEach(this.users, (user: UserInfo, index: number) => {
              ListItem() { this.UserCard(user, index) }
            }, (user: UserInfo) => user.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 80 })
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.colors().pageBackground)

      if (!this.showCreateForm && this.editingUser === null && !this.showDeleteConfirm && !this.showAdminConfirm) {
        // 用 AppIconButton 而不是裸 Button：自带焦点环 + 确定键处理（裸 Button 在电视上按确定键没反应）
        AppIconButton({
          icon: $r('sys.symbol.plus_circle'),
          variant: 'primary',
          buttonSize: 56,
          iconSize: ThemeConstants.ICON_XXL,
          controlId: 'user-create',
          onTap: () => {
            if (this.actionBusy) {
              return;
            }
            this.actionMessage = '';
            this.showCreateForm = true;
          }
        })
          .position({ x: '90%', y: '85%' })
      }

      if (this.showCreateForm) {
        Column() {
          Column({ space: 12 }) {
            Text('新增用户')
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
              .width('100%')
            TextInput({ text: this.createName, placeholder: '用户名' })
              .id('user-create-name')
              .width('100%')
              .enabled(!this.actionBusy)
              .onChange((value: string) => { this.createName = value; })
              .onKeyEvent((event: KeyEvent) => {
                if (TvMode.handleInputVerticalNav(this.getUIContext(), event, '', 'user-create-pass')) {
                  event.stopPropagation();
                }
              })
            TextInput({ text: this.createPassword, placeholder: '密码（可选）' })
              .id('user-create-pass')
              .width('100%')
              .type(InputType.Password)
              .enabled(!this.actionBusy)
              .onChange((value: string) => { this.createPassword = value; })
              // DOWN 去向是按钮 → nextIsButton=true（见 TvMode.handleInputVerticalNav）
              .onKeyEvent((event: KeyEvent) => {
                if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                  'user-create-name', 'user-create-cancel', true)) {
                  event.stopPropagation();
                }
              })
            if (this.actionMessage.length > 0) {
              Text(this.actionMessage)
                .fontSize(ThemeConstants.LABEL_SMALL)
                .fontColor(this.colors().error)
                .width('100%')
            }
            Row({ space: 8 }) {
              SecondaryButton({
                label: '取消',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-create-cancel',
                onTap: () => {
                  this.closeCreate();
                }
              })
                .layoutWeight(1)
              PrimaryButton({
                label: this.actionBusy ? '创建中...' : '创建',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-create-submit',
                onTap: () => { this.createUser(); }
              })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .padding(20)
          .backgroundColor(this.colors().cardBackground)
          .borderRadius(12)
          .width('85%')
          .onClick(() => {
            // Keep dialog content clicks from dismissing the scrim.
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.colors().scrim)
        // 光标直接落在用户名框上：本弹层就是来输入名字的
        .onAppear(() => {
          this.refocus('user-create-name');
        })
        // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
        .onClick(() => {
          if (!this.actionBusy) {
            this.closeCreate();
          }
        })
      }

      if (this.showDeleteConfirm) {
        Column() {
          Column({ space: 12 }) {
            Text('删除用户？')
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
              .width('100%')
            Text(`确认删除用户“${this.pendingDelete.name}”？此操作不可撤销。`)
              .fontSize(ThemeConstants.BODY_MEDIUM)
              .fontColor(this.colors().textSecondary)
              .width('100%')
            Row({ space: 8 }) {
              SecondaryButton({
                label: '取消',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-delete-cancel',
                onTap: () => { this.closeDelete(); }
              })
                .layoutWeight(1)
              DangerButton({
                label: this.actionBusy ? '处理中...' : '删除',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-delete-submit',
                onTap: () => { this.deleteUser(); }
              })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .padding(20)
          .backgroundColor(this.colors().cardBackground)
          .borderRadius(12)
          .width('85%')
          .onClick(() => {
            // Keep dialog content clicks from dismissing the scrim.
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.colors().scrim)
        // 光标落在「取消」上：删除是危险操作，默认不把光标停到确认键
        .onAppear(() => {
          this.refocus('user-delete-cancel');
        })
        // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
        .onClick(() => { this.closeDelete(); })
      }

      if (this.showAdminConfirm) {
        Column() {
          Column({ space: 12 }) {
            Text('确认修改管理员权限？')
              .fontSize(ThemeConstants.TITLE_MEDIUM)
              .fontColor(this.colors().textPrimary)
              .width('100%')
            Text(this.pendingAdminValue ? '该用户将获得管理员权限。请确认你了解此权限范围。' : '该用户将失去管理员权限。')
              .fontSize(ThemeConstants.BODY_MEDIUM)
              .fontColor(this.colors().textSecondary)
              .width('100%')
            Row({ space: 8 }) {
              SecondaryButton({
                label: '取消',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-admin-cancel',
                onTap: () => { this.closeAdminConfirm(); }
              })
                .layoutWeight(1)
              PrimaryButton({
                label: this.actionBusy ? '处理中...' : '确认',
                fullWidth: false,
                busy: this.actionBusy,
                controlId: 'user-admin-submit',
                onTap: () => { this.confirmAdminChange(); }
              })
                .layoutWeight(1)
            }
            .width('100%')
          }
          .padding(20)
          .backgroundColor(this.colors().cardBackground)
          .borderRadius(12)
          .width('85%')
          .onClick(() => {
            // Keep dialog content clicks from dismissing the scrim.
          })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.colors().scrim)
        // 光标落在「取消」上：改管理员权限需要明确的二次确认
        .onAppear(() => {
          this.refocus('user-admin-cancel');
        })
        // 弹层淡入淡出（弹层由 if 条件渲染，创建/销毁时自动播放）
        .transition(TransitionEffect.OPACITY.animation({ duration: 180, curve: Curve.EaseOut }))
        .onClick(() => { this.closeAdminConfirm(); })
      }

      if (this.editingUser !== null && !this.showAdminConfirm) {
        this.EditForm()
      }
    }
    .width('100%')
    .height('100%')
  }
}
