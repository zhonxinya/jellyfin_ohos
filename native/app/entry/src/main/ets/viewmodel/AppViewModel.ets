import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';

/**
 * App-level session flags and theme (singleton).
 */
export class AppViewModel {
  private static instance: AppViewModel = new AppViewModel();

  hasServer: boolean = false;
  isLoggedIn: boolean = false;
  serverUrl: string = '';
  /** 服务器名称（来自 /System/Info/Public，经 configureServer 返回） */
  serverName: string = '';
  userName: string = '';
  isAdmin: boolean = false;
  themeMode: string = 'dark';
  accent: string = 'ocean';
  systemDark: boolean = true;
  themeVersion: number = 0;
  onThemeChanged: () => void = () => {};
  /**
   * 本地偏好变更信号（与 `onThemeChanged` 同一套路）。
   *
   * 用途：设置主页有几行是"现读本地偏好"算出来的（例如短视频模式的「已选 N 个媒体库」），
   * 而设置页是从子页返回时**不会重建**的嵌入式组件 —— 子页改完偏好后得有人通知外壳，
   * 外壳再给设置页一个刷新信号；否则返回设置页看到的还是进子页之前的旧数字（设备实测过）。
   */
  onLocalPrefsChanged: () => void = () => {};

  /** 子页改完本地偏好后调用 */
  notifyLocalPrefsChanged(): void {
    this.onLocalPrefsChanged();
  }

  /**
   * 输入框草稿值（单例保存）。
   *
   * 为什么放单例而不是页面里的普通成员：ArkUI-X 上 TextInput 的 onChange 回调里
   * 给 struct 的普通成员赋值，随后在按钮回调里再读，会拿到空串（实测连接服务器
   * 直接报"请输入服务器地址"）—— 组件实例在渲染中被重建时这类成员不可靠。
   * 单例的字段不受组件重建影响，是 ArkUI-X 下保存这类"纯输入态"的稳妥位置。
   * 注意：草稿**不进** @State，写入不触发任何 UI 重建（输入期间重建 TextInput
   * 会让引擎侧回调悬空，见 TvMode.handleInputEnterKey 的说明）。
   */
  private drafts: Map<string, string> = new Map();

  setDraft(key: string, value: string): void {
    this.drafts.set(key, value);
  }

  getDraft(key: string): string {
    const v: string | undefined = this.drafts.get(key);
    return v === undefined ? '' : v;
  }
  /** @deprecated use themeMode */
  theme: string = 'dark';

  static getInstance(): AppViewModel {
    return AppViewModel.instance;
  }

  colors(): ThemeColors {
    return ThemeConstants.resolve(this.themeMode, this.accent, this.systemDark);
  }

  notifyThemeChanged(): void {
    this.themeVersion = this.themeVersion + 1;
    this.onThemeChanged();
  }

  setThemeMode(mode: string): void {
    this.themeMode = mode;
    this.theme = mode === 'light' ? 'light' : 'dark';
    this.notifyThemeChanged();
  }

  setAccent(accent: string): void {
    this.accent = accent;
    this.notifyThemeChanged();
  }

  resetAuth(): void {
    this.isLoggedIn = false;
    this.userName = '';
    this.isAdmin = false;
  }

  setServerName(name: string): void {
    this.serverName = name;
  }

  setServer(url: string): void {
    this.serverUrl = url;
    this.hasServer = url.length > 0;
  }

  setLoggedIn(userName: string, isAdmin: boolean): void {
    this.isLoggedIn = true;
    this.userName = userName;
    this.isAdmin = isAdmin;
  }
}
