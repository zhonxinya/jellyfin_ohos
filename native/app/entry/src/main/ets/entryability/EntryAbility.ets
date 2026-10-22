import AbilityConstant from '@ohos.app.ability.AbilityConstant';
import UIAbility from '@ohos.app.ability.UIAbility';
import Want from '@ohos.app.ability.Want';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import window from '@ohos.window';
import { KeyboardAvoidMode } from '@kit.ArkUI';
import hilog from '@ohos.hilog';
import util from '@ohos.util';
import { SessionStore } from '../services/SessionStore';
import { JellyfinNative } from '../plugins/JellyfinNative';
import { PlaybackState } from '../common/PlaybackState';
import { MusicPlayback } from '../common/MusicPlayback';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';

const DOMAIN: number = 0x0000;
const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  /**
   * 把随包内置的 Mozilla CA 根证书（resources/rawfile/cacert.pem）交给原生层。
   * 直接传 PEM 文本而不落地文件：ArkUI-X/Android 的沙箱目录与原生层看到的路径不一致，
   * "先写文件再按路径解析"会失败（表现为所有 https 请求报"未加载 CA 根证书"）。
   */
  private prepareCaBundle(): void {
    try {
      const data: Uint8Array = this.context.resourceManager.getRawFileContentSync('cacert.pem');
      const pem: string = util.TextDecoder.create('utf-8').decode(data);
      const result: string = JellyfinNative.setCaBundlePem(pem);
      hilog.info(DOMAIN, TAG, 'CA bundle ready (%{public}d bytes): %{public}s',
        data.byteLength, result);
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'CA bundle 加载失败：%{public}s', JSON.stringify(error));
    }
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate');
    // 电视形态判定要早于任何页面创建：焦点环/默认焦点等 UI 分支都会读它
    TvMode.probeDeviceInfo();
    this.prepareCaBundle();
    SessionStore.init(this.context).then(() => {
      const cacheDir: string = this.context.cacheDir + '/jellyfin_images';
      JellyfinNative.setImageCacheDir(cacheDir);
      // 供「清除全部本地数据」清理系统图片管线在沙箱内的预加载缓存。
      // 注意必须用 **application** 级 cacheDir：`context.cacheDir` 是模块级
      // （.../haps/entry/cache），而 preload_caches 在 bundle 级
      // （.../base/cache）。设备探针实测：app.cacheDir 下 preload_caches = 283 个文件。
      SessionStore.setAppCacheDir(this.context.getApplicationContext().cacheDir);
    });
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onDestroy');
    // 退出/被回收时结束播放会话：否则服务端会留下"看起来还在播"的会话，
    // 污染观看记录、继续观看与设备列表（实测 /Sessions 曾堆积到 60 条）。
    const itemId: string = PlaybackState.take();
    if (itemId.length > 0) {
      hilog.info(DOMAIN, TAG, 'onDestroy: report playback stopped for %{public}s', itemId);
      JellyfinNative.reportPlaybackStopped(itemId, PlaybackState.positionTicks());
    }
    // 音乐播放与页面解耦后（见 common/MusicPlayback），长时任务/AVSession 可能仍在运行：
    // 退出时必须显式收尾 —— 上报已停止、结束长时任务、销毁会话，
    // 否则下一次启动申请长时任务会被系统拒绝（#73 设备实测过的坑）。
    MusicPlayback.getInstance().shutdown();
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageCreate');
    try {
      const colorMode = this.context.config.colorMode;
      AppViewModel.getInstance().systemDark =
        colorMode !== ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT;
      AppViewModel.getInstance().notifyThemeChanged();
    } catch (_e) {
      AppViewModel.getInstance().systemDark = true;
    }
    try {
      // Configuration 类型上没有 uiMode 声明（点属性编译不过），但运行期存在，
      // 所以先序列化再交给 TvMode 解析；失败就保持"非电视"兜底。
      TvMode.probeUiMode(JSON.stringify(this.context.config));
    } catch (_e) {
      hilog.warn(DOMAIN, TAG, 'uiMode 探测失败，按非电视处理：%{public}s', JSON.stringify(_e));
    }
    windowStage.loadContent('pages/SplashPage', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading content.');
      // 内容装载后再改键盘避让：UIContext 是随窗口内容一起建的，太早拿不到可用的实例
      this.applyKeyboardAvoidMode(windowStage);
    });
  }

  /**
   * 调整「软键盘避让」模式。
   *
   * ArkUI 默认是 `KeyboardAvoidMode.OFFSET`：键盘一弹出，整个窗口内容按键盘高度往上顶。
   * 电视上的软键盘是**全屏浮层**（Sogou TV，1920×1080），键盘高度≈整屏，于是页面被顶出屏幕、
   * 标题和焦点框全被裁掉，收起键盘后布局还停在错位状态（真机 `uiautomator dump` 里输入框
   * bounds 变成 [0,0][0,0]）—— 就是"显示输入法时 UI 上移"。
   * 电视上不需要给键盘让位（键盘本来就盖在整屏上，输入内容由键盘自己的输入框回显），
   * 所以改成 `NONE`：键盘弹出/收起都不动布局。
   * 触屏设备保持默认 OFFSET：否则键盘会盖住正在编辑的输入框。
   */
  private applyKeyboardAvoidMode(windowStage: window.WindowStage): void {
    if (!TvMode.isTv()) {
      return;
    }
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
      hilog.info(DOMAIN, TAG, 'keyboard avoid mode = NONE (tv)');
    } catch (error) {
      hilog.warn(DOMAIN, TAG, 'setKeyboardAvoidMode(NONE) 失败：%{public}s', JSON.stringify(error));
    }
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, 'Ability onBackground');
  }
}
