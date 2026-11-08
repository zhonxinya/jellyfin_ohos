import { KeyboardAvoidMode, UIContext } from '@kit.ArkUI';
import hilog from '@ohos.hilog';
import { ThemeConstants } from './ThemeConstants';
import { DeviceForm } from './DeviceForm';

/**
 * 电视形态（Android TV / 机顶盒）判定与 TV 专属 UI 开关。
 *
 * 为什么单独抽一个类：本应用默认按**触屏手机**设计（点按、长按、按压反馈、细长卡片），
 * 电视上的输入是**遥控器 D-pad**：没有长按，用户必须随时知道"光标停在哪"，
 * 所有交互观感都得换一套。所以"是不是电视"的判断必须集中在一处，
 * 而不是散落成各页面各写一遍的 `deviceType === 'tv'`。
 *
 * 形态探测本身在 `DeviceForm`（零依赖模块，设计令牌也要用它）；本类负责
 * **电视专属的交互策略**：焦点环、焦点落点、键码语义、字号放大系数。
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

  /**
   * 电视形态相对手机基准的放大系数。
   *
   * 为什么需要放大：电视的逻辑画布是 **1280×720vp**（1920×1080 @ density 1.5），
   * 观距约 3 米。手机那套 14vp 正文字号在这个观距下只有约 0.4° 视角，远低于
   * 《通用应用UX体验标准》对智慧屏的要求（最小 14vp、推荐 ≥16vp、正文 22–26vp）。
   * 所以电视上把字号/间距/控件高度整体放大一档，触屏保持原样。
   *
   * 系数取 1.4：14vp → 20vp、17vp → 24vp，既落到标准区间，又不会把
   * 720vp 高的画布挤爆（一屏仍能放下两排货架）。
   */
  static scale(): number {
    return DeviceForm.isTv() ? 1.4 : 1;
  }

  /**
   * 把**手机基准尺寸**换算成当前形态下的尺寸。
   *
   * 用途：组件里那些没走设计令牌的硬编码数字（行高、文案块高度、抽屉宽度、
   * 播放器控件尺寸等），在电视上要跟着放大。触屏原样返回，行为不变。
   */
  static sz(phoneValue: number): number {
    if (!DeviceForm.isTv()) {
      return phoneValue;
    }
    return Math.round(phoneValue * 1.4);
  }

  /** 启动时调用一次（EntryAbility.onCreate）：读设备类型。 */
  static probeDeviceInfo(): void {
    DeviceForm.probeDeviceInfo();
  }

  /**
   * 启动时调用一次（EntryAbility.onWindowStageCreate）：从 Configuration 解析 uiMode。
   * 细节见 `DeviceForm.probeUiMode`。
   *
   * @param configJson `JSON.stringify(context.config)` 的结果
   */
  static probeUiMode(configJson: string): void {
    DeviceForm.probeUiMode(configJson);
  }

  /** 当前是否运行在电视形态。未探测过时先做一次设备探测，避免拿默认值误判。 */
  static isTv(): boolean {
    return DeviceForm.isTv();
  }

  /**
   * 焦点环宽度（vp）：只在电视形态描边。
   * 触屏设备上焦点环会随每次点按闪出，属于视觉噪声，所以这里置 0。
   *
   * 电视取 4vp：3 米观距下 3vp（=4.5px 物理）太细，扫视时容易看丢光标。
   */
  static focusRingWidth(): number {
    return DeviceForm.isTv() ? 4 : 0;
  }

  /**
   * 焦点环与内容之间的留白（vp）。
   *
   * 为什么需要它：焦点环画在可聚焦盒子的**边框位置**，盒子与内容同尺寸时，
   * 4vp 的环会直接压在封面上 —— 美化前媒体库截图里，聚焦的海报看起来像被套了
   * 一个蓝色画框，画面边缘被吃掉一圈。给内容留出与环等宽的 gutter 后，
   * 环落在「画框外的白边」上，既不裁图也不改变卡片外框尺寸（各卡片 gutter 恒定，
   * 布局不会因为聚焦而抖动）。
   */
  static focusGutter(): number {
    return DeviceForm.isTv() ? 4 : 0;
  }

  /** 焦点光晕的模糊半径（vp）：0 表示不发光（触屏不需要） */
  static focusGlowRadius(): number {
    return DeviceForm.isTv() ? 26 : 0;
  }

  /**
   * 卡片**静止态**的轻投影 —— 把封面从近纯黑的页面底色上托起来。
   *
   * 深色主题下没有这一层时，整排海报是"贴纸感"，看起来像被裁进底色里；
   * 有了它才有影院海报墙的厚度。触屏端半径更小，避免浅色主题下边缘发脏。
   */
  static restingCardShadow(color: string): ShadowOptions {
    return {
      radius: TvMode.isTv() ? 10 : 5,
      color: color,
      offsetX: 0,
      offsetY: TvMode.isTv() ? 4 : 2
    };
  }

  /**
   * 焦点态投影：品牌色外发光（电视）/ 常规投影（触屏）。
   *
   * 与描边叠加使用：3 米观距下"一圈 4vp 描边"在密集网格里仍然偏细，
   * 外发光把焦点卡片周围照亮一小片，眼睛可以直接扫到光标位置。
   */
  static focusGlowShadow(brand: string, shadow: string,
                         radius: number = TvMode.focusGlowRadius()): ShadowOptions {
    if (!TvMode.isTv()) {
      return { radius: 0, color: Color.Transparent, offsetX: 0, offsetY: 0 };
    }
    return {
      radius: radius,
      color: ThemeConstants.withAlpha(brand, 0.42),
      offsetX: 0,
      offsetY: 0
    };
  }

  /**
   * 卡片获得焦点时的放大倍数（电视 1.06，触屏 1）。
   *
   * 电视端"焦点卡片轻微放大"是通行的光标语言：3 米观距下，密集网格里只靠一圈描边
   * 找光标很吃力，放大一档后眼睛能立刻锁定。倍数刻意取得小 ——
   * 再大会让相邻卡片看起来挤在一起，也容易压到上下两行。
   */
  static cardFocusScale(): number {
    return DeviceForm.isTv() ? 1.06 : 1;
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
   * 弹层焦点锁（AppStorage 键）：外壳的抽屉等常驻焦点弹层打开时置 1、关闭时置 0。
   *
   * 为什么需要它：嵌入式页签（首页/音乐）的货架数据是异步加载的，数据到位时
   * `MediaCollectionView.focusItem` 会自动把焦点申请到首卡上 —— 若这发生在抽屉打开后，
   * 焦点会被从抽屉行里夺走（v1001029 真机实测）。弹层打开期间页面内容不得参与
   * 初始焦点申请，以此锁为判据。
   */
  static readonly OVERLAY_FOCUS_LOCK_KEY: string = 'tvOverlayFocusLock';

  static setOverlayFocusLock(locked: boolean): void {
    AppStorage.setOrCreate(TvMode.OVERLAY_FOCUS_LOCK_KEY, locked ? 1 : 0);
  }

  static isOverlayFocusLocked(): boolean {
    return (AppStorage.get<number>(TvMode.OVERLAY_FOCUS_LOCK_KEY) ?? 0) === 1;
  }

  /**
   * 判断是不是「按下」事件 —— **所有按键处理都必须用它，不要直接比较 `KeyType.Down`**。
   *
   * TCL 电视（ArkUI-X on Android）实测：按下事件的 `event.type` 报的是 **3**，
   * 而 `KeyType.Down` 的值是 0，两者永不相等。于是凡是写 `event.type === KeyType.Down`
   * 的分支**一次都不会执行**（v1001099 之前的实际状况：输入框内上下键切换、遥控器
   * 确定键、菜单键的自定义处理全部静默失效，用户表现为"怎么按都没反应，
   * 打的字还进原来那个输入框"）。抬起事件报的是 1，正好等于 `KeyType.Up`，
   * 所以用"不是抬起"来判定按下 —— 在 OHOS 与 ArkUI-X/Android 上语义都正确。
   */
  static isKeyPress(event: KeyEvent): boolean {
    return event.type !== KeyType.Up;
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
   * @param nextIsButton nextId 指向的是**按钮等非文本控件**时必须传 true：
   *                     文本→按钮的焦点转移要先结束编辑会话（见 `handOffFromInput`），
   *                     直接 `requestFocus` 会把整页推进"焦点真空"。
   * @param prevIsButton prevId 指向按钮时传 true；上下两侧控件类型不同时必须分开声明
   *                     （例如 UP 是设置行、DOWN 是下一个输入框）。
   */
  static handleInputVerticalNav(uiContext: UIContext, event: KeyEvent,
                                prevId: string, nextId: string,
                                nextIsButton: boolean = false,
                                prevIsButton: boolean = false): boolean {
    if (!TvMode.isTv()) {
      TvMode.trace('nav:notTv');
      return false;
    }
    if (!TvMode.isKeyPress(event)) {
      TvMode.trace('nav:notDown');
      return false;
    }
    let target: string = '';
    let targetIsButton: boolean = false;
    if (event.keyCode === TvMode.KEY_DPAD_UP) {
      target = prevId;
      targetIsButton = prevIsButton;
    } else if (event.keyCode === TvMode.KEY_DPAD_DOWN) {
      target = nextId;
      targetIsButton = nextIsButton;
    }
    if (target.length === 0) {
      TvMode.trace(`nav:noTarget k${event.keyCode}`);
      return false;
    }
    TvMode.trace(`nav:${target}:${targetIsButton ? 'btn' : 'txt'}`);
    if (targetIsButton) {
      TvMode.handOffFromInput(uiContext, target);
    } else {
      TvMode.requestFocus(uiContext, target);
    }
    return true;
  }

  /**
   * 把焦点从「正在编辑的文本框」交给页面上的其它控件（按钮等）。
   *
   * **不要用 `requestFocus` 直接跳**（v1001093 TCL 真机实测，两种失败形态）：
   *  · 软键盘弹出时：DOWN / 确定 完全不起作用，连 blur 都不发生 —— 光标留在输入框里，
   *    输入法窗口继续吃掉后续按键，用户表现为"怎么按都出不去，打的字还进原来那个框"；
   *  · 软键盘已收起时：blur 发生了，但目标按钮**没有拿到焦点** → 整页进入"焦点真空"，
   *    之后方向键与确定键一律无效（实测只有一个返回键能退出，用户只能重启应用）。
   *
   * 正确顺序是先结束编辑会话（`clearFocus` 让 TextInput 失焦、IME 收摊），
   * **下一拍**再申请焦点：同一帧里"先清后申"会被引擎合并掉，目标节点拿不到焦点。
   * 再补一次重试：实测失焦那一帧目标节点还没重新参与焦点计算，第一次申请会静默落空。
   *
   * @param targetId 焦点要落到的控件 id（**不能**是 TextInput，文本→文本请直接
   *                 用 `requestFocus`：同类型之间由引擎自己搬运编辑会话，实测是通的）
   */
  static handOffFromInput(uiContext: UIContext, targetId: string): void {
    if (!TvMode.isTv() || targetId.length === 0) {
      return;
    }
    try {
      uiContext.getFocusController().clearFocus();
      TvMode.trace('clear ok');
    } catch (error) {
      TvMode.logFocus(`clearFocus 失败：${JSON.stringify(error)}`);
      TvMode.trace('clear FAIL');
    }
    const delays: number[] = [40, 220];
    for (let i = 0; i < delays.length; i++) {
      const delay: number = delays[i];
      setTimeout(() => {
        TvMode.requestFocus(uiContext, targetId);
      }, delay);
    }
  }

  /**
   * 离开输入页面前收掉软键盘：**只结束编辑会话，不申请任何新焦点**。
   *
   * 与 `handOffFromInput` 的区别：那个用于"本页内"从输入框跳到按钮，必须回焦；
   * 路由切换时回焦是有害的 —— 延迟申请落地时本页已销毁或正在退场，焦点被打到
   * 退场页面的节点上，目标页随即变成"有焦点事件、没焦点环、遥控器全无响应"。
   * 焦点交给目标页自己接管（`enterPageFocus` / `onPageShow`）。
   *
   * 调用方还要让本页的失焦兜底（`scheduleFocusRescue` 一类）放弃回焦：clearFocus
   * 会触发输入框 blur，若兜底定时器照常申请，焦点又被拽回本页。
   */
  static dismissInput(uiContext: UIContext): void {
    if (!TvMode.isTv()) {
      return;
    }
    try {
      uiContext.getFocusController().clearFocus();
      TvMode.trace('dismiss ok');
    } catch (error) {
      TvMode.logFocus(`clearFocus 失败：${JSON.stringify(error)}`);
      TvMode.trace('dismiss FAIL');
    }
  }

  /**
   * 进入页面时接管焦点：先结束任何进行中的文本编辑（收起软键盘），再把光标放好。
   *
   * 为什么必须显式结束编辑：从上一页带着输入框聚焦跳过来时，软键盘会留在屏幕上，
   * 而本页没有任何正在编辑的输入框 —— 此时**所有按键都被输入法窗口吃掉**，
   * 应用收不到方向键与确定键，页面直接变成"死页"（TCL 实测：登录页进来就再也
   * 动不了，用户只能按返回键退出）。`stopEditing()` 会把编辑会话正式结束掉，
   * 软键盘才会真的收起。
   *
   * @param id 页面主控件的 id（通常是主按钮）
   * @param editors 本页所有 TextInput 的控制器（没有就传空数组）
   */
  static enterPageFocus(uiContext: UIContext, id: string, editors: TextInputController[] = []): void {
    if (!TvMode.isTv()) {
      return;
    }
    for (let i = 0; i < editors.length; i++) {
      try {
        editors[i].stopEditing();
      } catch (error) {
        TvMode.logFocus(`stopEditing 失败：${JSON.stringify(error)}`);
        TvMode.trace('stopEditing FAIL');
      }
    }
    // **这里不能先 clearFocus**：页面刚装载时清焦点会让焦点管理器进入"无主"状态，
    // 紧接着的 requestFocus 被静默丢弃 —— v1001101 实测后果是整页没有任何焦点环、
    // 方向键与确定键全无反应。结束编辑会话（stopEditing）已经足够收掉软键盘。
    TvMode.requestFocus(uiContext, id);
    // 再补一拍：页面切换动画期间，上一页遗留的失焦兜底定时器（`scheduleFocusRescue`）
    // 可能晚于本页的首次申请落地，把焦点抢走 —— 被抢到的节点随上一页销毁后，
    // 本页就变成"有焦点事件、没焦点环、遥控器全无响应"（TCL 实测：进登录页后
    // 确定键毫无反应，环也没了）。等切换窗口过去再确认一次。
    setTimeout(() => {
      TvMode.requestFocus(uiContext, id);
    }, 320);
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
    if (!TvMode.isKeyPress(event) || event.keyCode !== TvMode.KEY_DPAD_CENTER) {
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
    if (!TvMode.isKeyPress(event)) {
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
    if (!TvMode.isKeyPress(event) || event.keyCode !== TvMode.KEY_MENU) {
      return false;
    }
    action();
    return true;
  }

  /**
   * 焦点操作轨迹（**排障用**，直接画在页面上）。
   *
   * TCL 电视把 hilog 的 sink 裁掉了、`console.log` 也不进 logcat，排障期没有任何日志通道，
   * 只能把关键步骤攒成字符串渲染到界面上看。正式版本保留空转（不调 trace 就没有内容）。
   */
  static focusTrace: string = '';

  /** 追加一条轨迹（只留最近若干条，避免无限增长）。 */
  static trace(message: string): void {
    const line: string = `${message}@${Date.now() % 100000} | `; // TEMP-DIAG：带毫秒戳
    TvMode.focusTrace = (TvMode.focusTrace + line).slice(-400);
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
    // 三段分开 try（实测踩坑）：整段包一个 try 时，只要 `activate()` 在 ArkUI-X 的
    // Android 适配层上抛异常，catch 就把后续的 `requestFocus` 一起吞掉，
    // 表面症状是"焦点怎么也落不下去"，而日志里只有一句笼统的"不可用"。
    // 电视没有触摸：ArkUI 默认可能在 touch-mode 下把焦点系统置为非激活，
    // 此时节点虽标记 focused，方向键/确认键却不会触发导航与点击 —— 每次要焦点前重新激活。
    let activeOk: boolean = false;
    try {
      // activate(true, false)：**autoInactive 必须关掉**。
      // 默认 true 表示"一碰触摸就退出焦点激活态"—— 电视上没有触摸，但
      // 模拟器/触屏机型上一次点击就会把焦点系统置为非激活，之后所有方向键静默失效
      // （表现为 requestFocus 报 HIT、焦点环不出现、遥控器彻底没反应）。
      uiContext.getFocusController().activate(true, false);
      activeOk = true;
    } catch (error) {
      TvMode.logFocus(`activate 失败：${JSON.stringify(error)}`);
    }
    let reqOk: boolean = false;
    try {
      uiContext.getFocusController().requestFocus(id);
      reqOk = true;
    } catch (error) {
      TvMode.logFocus(`requestFocus(${id}) 失败：${TvMode.focusErrorMeaning(error)}`);
    }
    TvMode.trace(`focus(${id}) act=${activeOk ? 1 : 0} req=${reqOk ? 1 : 0}`);
    // v1001043：移除尾部的 probeFocus 二次申请。它曾是返回值判据的遗留，
    // 现在返回值被丢弃、纯冗余；且「同一帧内对同一节点连续两次 requestFocus」
    // 在卡片路径上疑似触发 onFocus→onBlur 连锁（1001040/1042 时间线），先摘掉验证。
  }

  /**
   * 按 id 申请焦点，失败则短间隔重试（带 `activate()` 的 UIContext 通道）。
   *
   * 为什么不用 `requestFocusRetry`（全局 `focusControl` 通道）：v1001032 真机实测，
   * 当引擎里存在**悬挂焦点**时（焦点停在已被隐藏的节点上，如常驻挂载的抽屉行、
   * 或被数据刷新销毁重建的卡片），不带 `activate()` 的全局申请会被静默拒绝 ——
   * 连续重试全部 false，页面进来后遥控器完全无响应。`UIContext.getFocusController()`
   * 路径每次先 `activate(true)` 再申请就能命中（与 `requestFocus` 同一机制）。
   *
   * @param uiContext 组件的 `this.getUIContext()`（`setTimeout` 里捕获的实例仍有效，
   *                  外壳 `requestShellFocus` 已按此用法验证）
   * @param id 目标控件 id
   */
  static requestFocusActivateRetry(uiContext: UIContext, id: string, attempt: number = 0): void {
    if (!TvMode.isTv() || id.length === 0) {
      return;
    }
    try {
      // 同上：autoInactive 关掉，否则触摸一次后遥控器完全失效
      uiContext.getFocusController().activate(true, false);
    } catch (error) {
      TvMode.logFocus(`activate 失败：${JSON.stringify(error)}`);
    }
    let hit: boolean = false;
    try {
      uiContext.getFocusController().requestFocus(id);
      hit = true;
    } catch (error) {
      TvMode.logFocus(`requestFocus(${id}) 失败：${TvMode.focusErrorMeaning(error)}`);
    }
    TvMode.logFocus(`activateRetry#${attempt} ${id} -> ${hit ? 'HIT' : 'MISS'}`);
    if (hit || attempt >= 6) {
      if (!hit) {
        TvMode.logFocus(`焦点 ${id} 重试 ${attempt} 次仍失败`);
      }
      return;
    }
    setTimeout(() => {
      TvMode.requestFocusActivateRetry(uiContext, id, attempt + 1);
    }, 120);
  }

  /**
   * 按 id 申请焦点，失败则短间隔重试。
   *
   * 为什么需要重试：目标节点往往是"数据到位后才渲染"的（列表首卡、货架首卡），
   * 在它 `onAppear` 的那一刻节点还没登记进焦点树，一次性申请会静默落空，
   * 于是页面进来后遥控器完全没反应。`focusControl.requestFocus` 会返回"有没有命中"，
   * 用它做重试判据（不依赖 UIContext，避免 `setTimeout` 里上下文失效）。
   */
  static requestFocusRetry(id: string, attempt: number = 0): void {
    if (!TvMode.isTv() || id.length === 0) {
      return;
    }
    // 排障期日志（验证完移除）：probeFocus 返回 true 不代表焦点真落上了（HIT 假阳性），也要留痕
    const probed: boolean = TvMode.probeFocus(id);
    TvMode.logFocus(`probeRetry#${attempt} ${id} -> ${probed ? 'HIT' : 'MISS'}`);
    if (probed) {
      return;
    }
    if (attempt >= 6) {
      TvMode.logFocus(`焦点 ${id} 重试 ${attempt} 次仍失败`);
      return;
    }
    setTimeout(() => {
      TvMode.requestFocusRetry(id, attempt + 1);
    }, 120);
  }

  /**
   * 焦点相关诊断日志（hilog + console 双写）。
   *
   * TCL 电视上 `hilog` 不进 logcat（该系统把 hilog 的 sink 裁掉了），而 `console.log`
   * 走 ArkUI-X 的 Android 桥、能进 logcat —— 排障期间两路都留，正式运行几乎不会命中。
   */
  static logFocus(message: string): void {
    hilog.warn(0x0000, 'TvFocus', '%{public}s', message);
    console.log(`[TvFocus] ${message}`);
    // 排障期上屏通道：TCL 的 hilog/console 都进不了 logcat 时，把日志写进 AppStorage，
    // 由页面用 @StorageProp 显示（见 ContinueWatchingPage 的调试 overlay）。验证完移除。
    try {
      const prev: string = (AppStorage.get<string>('tvFocusDebugLog') ?? '');
      AppStorage.setOrCreate('tvFocusDebugLog', (prev + '\n' + message).slice(-700));
    } catch (_) {
      // 忽略：非 UI 环境下 AppStorage 可能不可用
    }
  }

  /**
   * 把 focusController 抛出的异常翻译成可读含义（排障期，验证完可简化）。
   *
   * 焦点错误码（官方《焦点错误码》文档）：
   * - 150001 目标组件不可聚焦
   * - 150002 目标组件存在不可聚焦的祖先
   * - 150003 目标组件不在组件树上或不存在
   * 用 JSON 串匹配而非读 error.code：ArkTS 的 catch 形参类型上没有 code 字段，
   * 直接取值过不了类型检查，而 JSON.stringify 的输出稳定包含错误码。
   */
  static focusErrorMeaning(error: Error): string {
    let raw: string = '';
    try {
      raw = JSON.stringify(error);
    } catch (_) {
      return '未知错误';
    }
    if (raw.includes('150001')) {
      return '150001(组件不可聚焦)';
    }
    if (raw.includes('150002')) {
      return '150002(存在不可聚焦祖先)';
    }
    if (raw.includes('150003')) {
      return '150003(不在树上或不存在)';
    }
    return raw;
  }

  /**
   * 按 id 查找并申请焦点，返回"是否命中"。
   *
   * 单个 try：`focusControl` 是全局 API（不依赖 UIContext 实例），在 `setTimeout`
   * 回调里同样可用 —— 这正是页面内"数据到位后再要焦点"需要的通道。
   */
  static probeFocus(id: string): boolean {
    try {
      return focusControl.requestFocus(id);
    } catch (error) {
      TvMode.logFocus(`requestFocus(${id}) 失败：${TvMode.focusErrorMeaning(error)}`);
      return false;
    }
  }
}
