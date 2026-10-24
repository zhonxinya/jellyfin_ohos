import { deviceInfo } from '@kit.BasicServicesKit';
import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import hilog from '@ohos.hilog';
import { ThemeConstants } from './ThemeConstants';

/**
 * 电视形态（Android TV / 机顶盒）判定与 TV 专属 UI 开关。
 *
 * 为什么单独抽一个类：本应用默认按**触屏手机**设计（点按、长按、按压反馈、细长卡片），
 * 电视上的输入是**遥控器 D-pad**：没有长按，用户必须随时知道"光标停在哪"，
 * 所有交互观感都得换一套。所以"是不是电视"的判断必须集中在一处，
 * 而不是散落成各页面各写一遍的 `deviceType === 'tv'`。
 *
 * 判定走**运行时**信号（不做 `//#if` 条件编译：DevEco/hvigor 构建不认识那套预处理，
 * 两个分支会被同时编译，详见 mybooks 迁移指南「为什么不用 //#if」一节）：
 *  1. `deviceInfo.deviceType` 归一化成小写后 == 'tv'。两端取值大小写并不一致：
 *     ArkUI-X 在 Android TV 上实测返回 **`Tv`**（首字母大写），鸿蒙侧返回 `tv`，
 *     所以必须忽略大小写比较，否则电视上永远判不出 TV。
 *  2. `Configuration.uiMode` 低 4 位 == 3（TELEVISION）。ArkTS 的 `Configuration` 类型上
 *     没有 `uiMode` 字段声明（点属性编译不过），故由 `EntryAbility` 把
 *     `JSON.stringify(context.config)` 交给本类解析。Android 侧 ArkUI-X 序列化出的 config
 *     里**没有** uiMode（实测 -1），这条只在鸿蒙侧兜底。
 * 任一命中即判定为电视。取不到任何信号时按**非电视**处理（触屏是主目标，保守更安全）。
 */
export class TvMode {
  /**
   * OHOS MMI 键码。ArkUI-X 的 Android 适配层在引擎内把 Android 键码翻译成这些值；
   * ArkTS 侧收到的 `KeyEvent.keyCode` 就是它们（不是 Android 的 19/20/21/22）。
   */
  static readonly KEY_DPAD_UP: number = 2012;
  static readonly KEY_DPAD_DOWN: number = 2013;
  static readonly KEY_DPAD_LEFT: number = 2014;
  static readonly KEY_DPAD_RIGHT: number = 2015;
  /** 遥控器「确定」键。OHOS 侧 MMI 会为它填 INTENTION_SELECT，但 ArkUI-X 的 Android 桥
   *  只翻译键码、不填意图，引擎的 FocusEvent::GetFocusIntension 也没有这个分支，
   *  所以它不会自己触发 onClick，只能由组件自己处理（见 handleConfirmKey）。 */
  static readonly KEY_DPAD_CENTER: number = 2016;
  static readonly KEY_SPACE: number = 2050;
  static readonly KEY_ENTER: number = 2054;
  static readonly KEY_NUMPAD_ENTER: number = 2055;
  static readonly KEY_ESCAPE: number = 2070;
  /** 遥控器「返回」键（OHOS MMI `KEYCODE_BACK`）。ArkUI-X 的 Android 层通常直接用它做路由返回，
   *  但自绘遮罩层（如媒体库筛选面板）需要先接管它来"取消弹层"而不是退出页面。 */
  static readonly KEY_BACK: number = 2;
  /** 遥控器「菜单」键（OHOS MMI `KEYCODE_MENU`）。电视上没有长按手势，
   *  条目操作菜单（收藏/标记已看/加入播放列表）只能靠它唤出。 */
  static readonly KEY_MENU: number = 2067;

  private static deviceTypeTv: boolean = false;
  private static uiModeTv: boolean = false;
  private static probed: boolean = false;

  /** 启动时调用一次（EntryAbility.onCreate）：读设备类型。 */
  static probeDeviceInfo(): void {
    let type: string = '';
    try {
      type = deviceInfo.deviceType ?? '';
    } catch (_e) {
      type = '';
    }
    TvMode.deviceTypeTv = type.toLowerCase() === 'tv';
    TvMode.probed = true;
    hilog.info(0x0000, 'TvMode', 'deviceType=%{public}s -> tv=%{public}s',
      type, TvMode.deviceTypeTv ? 'true' : 'false');
  }

  /**
   * 启动时调用一次（EntryAbility.onWindowStageCreate）：从 Configuration 的序列化文本里
   * 取 uiMode 低 4 位判定设备形态（3 = TV，两端同值：Android `UI_MODE_TYPE_TELEVISION`、
   * OpenHarmony `ConfigurationConstant.UiMode.DeviceDeviceType.TV_TYPE`；2 分别是 DESKTOP
   * 与 TABLET，取错会把台式机/平板误判成电视）。解析不到时保持非电视。
   *
   * @param configJson `JSON.stringify(context.config)` 的结果
   */
  static probeUiMode(configJson: string): void {
    const matched = /"uiMode"\s*:\s*(-?\d+)/.exec(configJson);
    const uiMode: number = matched !== null ? Number(matched[1]) : -1;
    TvMode.uiModeTv = (uiMode & 0x0f) === 3;
    hilog.info(0x0000, 'TvMode', 'uiMode=%{public}d -> tv=%{public}s',
      uiMode, TvMode.uiModeTv ? 'true' : 'false');
  }

  /** 当前是否运行在电视形态。未探测过时先做一次设备探测，避免拿默认值误判。 */
  static isTv(): boolean {
    if (!TvMode.probed) {
      TvMode.probeDeviceInfo();
    }
    return TvMode.deviceTypeTv || TvMode.uiModeTv;
  }

  /**
   * 焦点环宽度（vp）：只在电视形态描边。
   * 触屏设备上焦点环会随每次点按闪出，属于视觉噪声，所以这里置 0。
   */
  static focusRingWidth(): number {
    return TvMode.isTv() ? 3 : 0;
  }

  /** 表单最大宽度：电视上放宽，手机保持原宽度。 */
  static formMaxWidth(): number {
    return TvMode.isTv() ? ThemeConstants.TV_FORM_MAX_WIDTH : ThemeConstants.FORM_MAX_WIDTH;
  }

  /**
   * 电视上关闭软键盘避让（KeyboardAvoidMode.NONE）。
   *
   * 默认 OFFSET 会按键盘高度把整页往上顶；电视的 Sogou 键盘是全屏浮层，键盘高度≈整屏，
   * 页面会被顶出屏幕，收起后布局还停在错位状态。电视不需要给键盘让位（键盘盖住整屏，
   * 输入内容由键盘自己回显），所以电视形态下一律 NONE。
   *
   * EntryAbility 装载内容后调用一次即可；页面在 aboutToAppear 再调一次作为兜底，
   * 防止 ArkUI-X 在页面切换时用新建的 UIContext 重置避让模式。触屏设备不处理。
   */
  static applyKeyboardAvoidMode(uiContext: UIContext): void {
    if (!TvMode.isTv()) {
      return;
    }
    try {
      uiContext.setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
    } catch (error) {
      hilog.warn(0x0000, 'TvMode', 'setKeyboardAvoidMode(NONE) 失败：%{public}s',
        JSON.stringify(error));
    }
  }

  /**
   * 输入框内的上下键导航。
   *
   * 为什么需要它：TextInput 获得焦点后会把方向键用于移动光标，遥控器到了输入框里
   * 就再也走不到下方的按钮（电视上实测：DOWN 无任何反应）。这里把上下键改写成
   * "聚焦相邻控件"，调用方在返回 true 时停止事件传播。
   *
   * @param prevId UP 键要去的控件 id，空字符串表示不处理 UP
   * @param nextId DOWN 键要去的控件 id，空字符串表示不处理 DOWN
   */
  static handleInputVerticalNav(uiContext: UIContext, event: KeyEvent,
                                prevId: string, nextId: string): boolean {
    if (!TvMode.isTv() || event.type !== KeyType.Down) {
      return false;
    }
    let target: string = '';
    if (event.keyCode === TvMode.KEY_DPAD_UP) {
      target = prevId;
    } else if (event.keyCode === TvMode.KEY_DPAD_DOWN) {
      target = nextId;
    }
    if (target.length === 0) {
      return false;
    }
    TvMode.requestFocus(uiContext, target);
    return true;
  }

  /**
   * 遥控器「确定」键的激活处理：组件在 onKeyEvent 里调用，命中就执行与 onClick 相同的动作。
   *
   * 为什么组件必须自己处理：ArkUI 的焦点系统只把 ENTER / NUMPAD_ENTER / SPACE 当成"激活"意图
   * （arkui_ace_engine 的 focus_event_handler.cpp：FocusEvent::GetFocusIntension），
   * Android 遥控器上报的 DPAD_CENTER(2016) 不在其中；OHOS 侧 MMI 会给这个键补
   * INTENTION_SELECT 意图，ArkUI-X 的 Android 桥（KeyCodeToAceKeyCode）只翻译键码、不填意图，
   * 于是引擎收到了键却走不到 OnClick —— 电视上表现为"方向键能把光标挪到按钮上，按确定没反应"。
   *
   * 只认 DPAD_CENTER：ENTER / NUMPAD_ENTER / SPACE 引擎自己会激活，这里再拦就变成点两次。
   * 不按 isTv() 过滤：这个键本来就是"遥控器/键盘确定键"，触屏设备上不会出现；
   * 万一设备形态判错，也不该让用户失去确定键。
   *
   * @param action 组件的点击动作（与 onClick 里执行同一段逻辑）
   * @returns true 表示已消费，调用方应在 onKeyEvent 里 stopPropagation
   */
  static handleConfirmKey(event: KeyEvent, action: () => void): boolean {
    if (event.type !== KeyType.Down || event.keyCode !== TvMode.KEY_DPAD_CENTER) {
      return false;
    }
    action();
    return true;
  }

  /**
   * 文本框里的「回车 / 确定」处理 —— **替代 TextInput.onSubmit**。
   *
   * 为什么不能用 onSubmit：ArkUI-X 的 onSubmit 回调对象在页面重建（改状态、重建 TextInput）
   * 后会被释放，而引擎侧仍持有旧指针；下一次触发该回调就是 use-after-free，
   * 实测在 TCL 电视（Android 9 + 搜狗输入法）必现 SIGSEGV
   * （dropbox tombstone：JSTextField::CreateJsTextFieldCommonEvent 的 lambda，
   *  r0 指向已回收内存）。所以文本框一律不注册 onSubmit，改用 onKeyEvent 捕获按键。
   *
   * 认三种键：ENTER / NUMPAD_ENTER（键盘回车）、DPAD_CENTER（遥控器确定键 ——
   * ArkUI 的焦点系统不把 DPAD_CENTER 当激活意图，文本框里按它引擎不会有任何反应）。
   */
  static handleInputEnterKey(event: KeyEvent, action: () => void): boolean {
    if (event.type !== KeyType.Down) {
      return false;
    }
    if (event.keyCode !== TvMode.KEY_ENTER && event.keyCode !== TvMode.KEY_NUMPAD_ENTER
      && event.keyCode !== TvMode.KEY_DPAD_CENTER) {
      return false;
    }
    action();
    return true;
  }

  /**
   * 遥控器「菜单」键：等同触屏上的长按（弹出条目操作菜单）。
   *
   * 电视/遥控器没有长按手势（D-pad 无法产生 LongPress），媒体卡片若只挂了
   * `LongPressGesture`，收藏/标记已看/加入播放列表在电视上就永远够不到。
   * 这里把菜单键当成"长按"入口；没有该键的遥控器不受影响。
   */
  static handleMenuKey(event: KeyEvent, action: () => void): boolean {
    if (event.type !== KeyType.Down || event.keyCode !== TvMode.KEY_MENU) {
      return false;
    }
    action();
    return true;
  }

  /**
   * 把光标放到指定 id 的组件上 —— 只在电视形态生效。
   *
   * 为什么必须显式调用：ArkUI 的 D-pad 导航从"当前焦点节点"出发，一个节点都没聚焦时
   * 遥控器按键完全无响应（电视上实测：方向键与确认键全无反应，用户连隐私弹窗都过不去）；
   * 而 `defaultFocus(true)` 只在页面首次装载时评估一次，对本应用里"异步判断后才渲染"的
   * 弹窗（隐私同意）不生效，所以入口页要在自身 onAppear 里主动要焦点。
   */
  static requestFocus(uiContext: UIContext, id: string): void {
    if (!TvMode.isTv()) {
      return;
    }
    try {
      const controller = uiContext.getFocusController();
      // 电视没有触摸：ArkUI 默认可能在 touch-mode 下把焦点系统置为非激活，
      // 此时节点虽标记 focused，方向键/确认键却不会触发导航与点击。每次要焦点时一并激活。
      controller.activate(true);
      controller.requestFocus(id);
    } catch (_e) {
      hilog.warn(0x0000, 'TvMode', 'requestFocus(%{public}s) 不可用', id);
    }
  }
}
