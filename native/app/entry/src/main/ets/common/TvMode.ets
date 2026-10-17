import { deviceInfo } from '@kit.BasicServicesKit';
import { UIContext } from '@kit.ArkUI';
import hilog from '@ohos.hilog';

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
      uiContext.getFocusController().requestFocus(id);
    } catch (_e) {
      hilog.warn(0x0000, 'TvMode', 'requestFocus(%{public}s) 不可用', id);
    }
  }
}
