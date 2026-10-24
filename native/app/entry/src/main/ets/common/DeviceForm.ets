import { deviceInfo } from '@kit.BasicServicesKit';
import hilog from '@ohos.hilog';

/**
 * 设备形态探测 —— **零依赖**模块，只回答一个问题：当前是不是电视（大屏 + 遥控器）。
 *
 * 为什么单独抽出来（而不是留在 `TvMode` 里）：
 * 设计令牌 `ThemeConstants` 需要按形态给出不同尺寸（电视字号/间距要放大），
 * 而 `TvMode` 又依赖 `ThemeConstants` 的令牌（如 `formMaxWidth`）。两边互相 import
 * 就形成循环依赖：ArkTS 的模块初始化顺序会让其中一边在顶层拿到 undefined。
 * 把"判形态"这件最底层的事放进本模块后，依赖方向变成单向：
 *
 *   DeviceForm  ←  ThemeConstants
 *   DeviceForm  ←  TvMode  →  ThemeConstants
 *
 * 判定信号（运行时探测，不做 `//#if` 条件编译：hvigor 不认识那套预处理）：
 *  1. `deviceInfo.deviceType` 归一化成小写后 == 'tv'。两端取值大小写不一致：
 *     ArkUI-X 在 Android TV 上实测返回 **`Tv`**（首字母大写），鸿蒙侧返回 `tv`；
 *  2. `Configuration.uiMode` 低 4 位 == 3（TELEVISION）。ArkTS 的 `Configuration` 类型上
 *     没有 `uiMode` 字段声明（点属性编译不过），故由调用方把 `JSON.stringify(config)`
 *     交进来解析。ArkUI-X 在 Android 上序列化出的 config 里没有 uiMode（实测 -1），
 *     这条只在鸿蒙侧兜底。
 * 任一命中即判定为电视；取不到任何信号时按**非电视**处理（触屏是主目标，保守更安全）。
 */
export class DeviceForm {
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
    DeviceForm.deviceTypeTv = type.toLowerCase() === 'tv';
    DeviceForm.probed = true;
    hilog.info(0x0000, 'TvMode', 'deviceType=%{public}s -> tv=%{public}s',
      type, DeviceForm.deviceTypeTv ? 'true' : 'false');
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
    DeviceForm.uiModeTv = (uiMode & 0x0f) === 3;
    hilog.info(0x0000, 'TvMode', 'uiMode=%{public}d -> tv=%{public}s',
      uiMode, DeviceForm.uiModeTv ? 'true' : 'false');
  }

  /** 当前是否运行在电视形态。未探测过时先做一次设备探测，避免拿默认值误判。 */
  static isTv(): boolean {
    if (!DeviceForm.probed) {
      DeviceForm.probeDeviceInfo();
    }
    return DeviceForm.deviceTypeTv || DeviceForm.uiModeTv;
  }
}
