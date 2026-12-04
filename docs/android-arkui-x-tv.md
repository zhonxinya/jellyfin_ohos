# Android 化（ArkUI-X）与电视形态适配

主交付路径仍是鸿蒙原生（`native/app/` + `native/core/` + `native/feature/player/`）。
本文记录**把同一套 ArkTS/C++ 工程编成 Android APK** 的做法，以及电视（遥控器 D-pad）形态下的
实测结论。分支：`feat/android-arkui-x`。

## 1. 构建路径

```bash
scripts/build-apk.sh                 # release APK，arm64（真机/电视默认）
scripts/build-apk.sh release arm     # release APK，armeabi-v7a（TCL m7642 电视用这个）
scripts/build-apk.sh release x86_64  # Android 模拟器
scripts/build-apk.sh debug
```

脚本顶部注释里写清了依赖：ArkUI-X SDK（内含 ACE Tools）+ Android SDK/NDK + JDK 17，
机器相关路径集中在 **`scripts/android-env.sh`（已 gitignore，不入库）**。

**为什么要脚本单独交叉编译原生模块**：`ace build apk` 会用鸿蒙工具链编译工程里的 C++
（`.cxx` 缓存的 `CMAKE_SYSTEM_NAME=OHOS`），产物链的是 `libace_napi.z.so` / `libhilog_ndk.z.so`，
在 Android 上 `dlopen` 必失败，表现为"应用能启动但页面空白"。所以脚本用 NDK 重新交叉编译
（`native/app/entry/src/main/cpp/CMakeLists.txt` 的 Android 分支改链引擎库 `libarkui_android.so`，
它导出 `napi_*` 与 `HiLogPrint`），产物直接投放 gradle 的 `app/libs/<abi>/`。
`ace` 失败时返回 0，故脚本用 grep `COMPILE RESULT:FAIL` 判定，并在结尾校验 APK 内的 `.so` 数量。

ArkUI-X 工程目录 `native/app/.arkui-x/` 整体不入库（gradle/ios 工程与 NDK 产物均可再生），
但 **`.arkui-x/arkui-x-config.json5` 必须入库**：它登记 `modules` 与 `ignoreCrossPlatform`，
缺了 Android 构建会漏模块。跨端 API 检查（11706007）在 Android 侧必然大量命中
（本工程用了 `asset` / `avsession` / `backgroundTaskManager` 等平台专属 Kit），
所以放行编译、把"哪些能力不可用"交给运行时分派。

## 2. Android 侧裁掉了什么

- **播放能力整体不可用**：`native/feature/player/` 依赖 XComponent 的 `OH_NativeXComponent` 回调
  与 `OH_NativeImage`（TEXTURE 路径），前者在 Android 引擎无对应实现，后者是 OHOS 专有 API；
  FFmpeg 也还没有 Android 产物。故 `jellyfin_napi.cpp` 用 `#ifndef __ANDROID__` 裁掉整块，
  并把所有播放相关导出注册成同一个 `AndroidUnsupported` 桩，返回结构一致的
  `{ok:false, statusCode:501}`——ArkTS 调用不会撞"函数不存在"抛异常，UI 按普通错误展示。
  Android 侧真正的播放需要另起方案（`Media3/ExoPlayer` 或 AAck 桥），属待办。
- **无 hilog**：`jellyfin_napi.cpp` 里给出 `OH_LOG_Print` 的同名垫片，先把 `%{public}` 前缀剥掉
  再交给 `vsnprintf`（Android printf 不认这套占位符，直接透传会读错栈）。
  注意 hilog 真实签名是 `(类型, 级别, domain, tag, fmt, ...)`——第 3 参是 domain，别当 tag 用。
- **网络排查日志**：`native/core/{http_client,api_client}.cpp` 与 NAPI 桥在 `__ANDROID__` 分支
  直连 liblog，**只输出长度与状态码**（服务器地址、口令、令牌、响应体内容一律不落日志）。
- **ArkUI-X 插件库漏拷 → Kit 能力静默失效**：`ace` 只拷它识别到的插件 `.so`，用 Kit 形式
  `import` 的模块会漏。缺 `@ohos.security.cryptoFramework` / `@ohos.security.cert` 时
  `import` 得到 `undefined`，登录能成功但会话落盘报
  `Cannot read property createSymKeyGenerator of undefined`；再缺 `@ohos.buffer` 时报
  `Cannot read property from of undefined`（AES 密钥/密文走 base64）。修法：在
  `scripts/build-apk.sh` 的 `PLUGIN_LIBS` 里补 `security/libsecurity_cryptoframework.so`、
  `security/libsecurity_cert.so`、`buffer/libbuffer.so`，脚本结尾的 APK 内 `.so` 校验会兜底。
  这类故障表现为"功能不可用但没有任何异常栈"，只能靠逐个补库定位。

## 3. 电视形态判定：`common/TvMode.ets`

判定走**运行时信号**，不做 `//#if` 条件编译（DevEco/hvigor 不认识那套预处理，两个分支会被同时编译）。
两个信号任一命中即算电视，取不到任何信号时按**非电视**处理（触屏是主目标，保守更安全）：

1. `deviceInfo.deviceType` 归一化小写后 `== 'tv'`。两端大小写不一致：ArkUI-X 在 Android TV 实测返回
   **`Tv`**，鸿蒙侧返回 `tv`，所以必须忽略大小写，否则电视上永远判不出 TV。
2. `Configuration.uiMode` 低 4 位 `== 3`（TELEVISION）。ArkTS 的 `Configuration` 类型上没有
   `uiMode` 字段声明，故由 `EntryAbility` 把 `JSON.stringify(context.config)` 交给本类解析。
   注意 `2` 分别是 DESKTOP 与 TABLET，取错会把台式机/平板误判成电视；
   Android 侧序列化出的 config 里**没有** uiMode（实测 -1），这条只是鸿蒙侧兜底。

TV 专属 UI 开关只有两个，集中在这一个类里，避免各页面散写 `deviceType === 'tv'`：
`focusRingWidth()`（触屏置 0，否则焦点环会随每次点按闪出）与 `requestFocus(uiContext, id)`。
组件侧统一 `.focusable(true)`，焦点环优先用 `.border({ width: TvMode.focusRingWidth() })`
（圆形按钮、自定义 Row 都能画，触屏宽度 0 不闪边），颜色取 `textPrimary`
（深色主题=白、浅色=黑），在品牌色底上才看得见。

## 4. ArkUI-X 在 Android TV 上的实测结论（踩坑记录）

| 事项 | 结论 |
| --- | --- |
| `getFocusController().requestFocus(id)` | **可用**，能在 `uiautomator dump` 里看到 `focused="true"` |
| `defaultFocus(true)` | 对**异步判断后才渲染**的组件（隐私弹窗）不生效，只能在自身 `onAppear` 里主动要焦点 |
| 一个焦点节点都没有时 | 遥控器方向键与确认键**完全无响应**（实测连隐私弹窗都过不去），所以入口页必须主动要焦点 |
| D-pad 几何焦点移动 | **可用**（`DPAD_UP` 能从「继续」按钮挪到它上面的输入框，`DPAD_DOWN` 能从「登录」挪到「更换服务器」）。但**输入框会把方向键吃掉做光标移动**，焦点停在输入框里就再也走不出去 |
| 软键盘打开时 `requestFocus` 另一个 `TextInput` | **经常失败**：抛 `150003`「节点不在树上或不存在」或静默返回 false，输入框的 DOWN 看起来"没反应"。故 `TvMode.handleInputVerticalNav` 一律走 `handOffFromInput`（先 `clearFocus` 让输入框退出编辑态，再延时 40/220/600ms 重试），不直接调 `requestFocus`；实测输入框 → 按钮最稳，输入框 → 输入框仍有偶发失败（平台限制，见「仍待补」） |
| 遥控器确定键 | 遥控器上报 **`KEYCODE_DPAD_CENTER`(23 → ArkTS 2016)**，**不触发 `onClick`**；`KEYCODE_ENTER`(66 → 2054)、`KEYCODE_NUMPAD_ENTER`(160 → 2055)、`KEYCODE_SPACE`(62 → 2050) 都**能**触发 `onClick` |
| `stateStyles.focused` 焦点环 | **正常**（模拟器强制 TV 模式目视确认） |
| `napi_get_value_string_utf8` 的"先传 nullptr 查长度"形式 | **不可靠**：Android 上把 41 字节的服务器地址报成 3，URL 被截成头几个字符。改成一次给足固定缓冲区、按实际拷贝长度构造，两端都稳 |
| `input text` 落字符 | 会吞前导字符；先灌 KEYCODE_DEL 清空、打一个占位字符，再分段输入 |

### 确定键为什么没反应

ArkUI 的焦点系统只在 `FocusEvent::GetFocusIntension`（`arkui_ace_engine` 的
`focus_event_handler.cpp`）里把 **ENTER / NUMPAD_ENTER（SELECT）与 SPACE** 当成"激活"意图，
**没有 `KEY_DPAD_CENTER` 分支**；OHOS 侧 MMI 会给遥控器确定键带上 `INTENTION_SELECT` 意图，
而 ArkUI-X 的 Android 桥（`virtual_rs_window.cpp` 的 `KeyCodeToAceKeyCode`）只翻译键码、
**不填意图**，于是引擎收到了 2016 却走不到 `OnClick`。

修法见 `common/TvMode.ets` 的 `handleConfirmKey()`：可点击组件在 `onKeyEvent` 里自己响应
2016 并 `stopPropagation`（`PrimaryButton` / `SecondaryButton` / `MediaCard` / `LibraryTile` /
`ChipButton` / 隐私弹窗 / 登录页密码可见性按钮）。**只拦 2016**，ENTER/SPACE 交给引擎，
否则会点两次。

**不要试图在 Activity 层把确定键改写成 ENTER/SPACE**：改写后按钮确实能点了（真机验证），
但**焦点在输入框里时会直接 SIGBUS 崩溃**（合成按键进引擎的文本输入路径，实测必崩），
而 `InputMethodManager.isAcceptingText()` 在 ArkUI-X 上首次聚焦输入框后就一直为 true，
没法可靠判断"当前是否在输入"。

**输入框里出不来**：方向键被 `TextInput` 吃掉（原有的 `handleInputVerticalNav` 因此不会被回调），
电视上要靠软键盘的「完成」触发 `onSubmit` 把光标交回按钮。

### 软键盘弹出时整页上移

Android 侧的 `AndroidManifest.xml` 是 `windowSoftInputMode="adjustNothing"`（系统不会平移/缩放窗口），
所以页面往上跑是 **ArkUI 自己**做的：默认 `KeyboardAvoidMode.OFFSET` —— 键盘一弹，整个窗口内容
按键盘高度往上顶。电视的软键盘是全屏浮层（Sogou TV），报上来的键盘高度接近整屏，页面于是被顶出
屏幕，标题、输入框、焦点框全被裁掉；收起键盘后布局还停在错位状态（`uiautomator dump` 里输入框
bounds 变成 `[0,0][0,0]`）。

修法在 `EntryAbility.applyKeyboardAvoidMode()`：**电视形态**下把键盘避让改成
`KeyboardAvoidMode.NONE`（`window.getUIContext().setKeyboardAvoidMode`），键盘弹出/收起都不动布局；
电视不需要给键盘让位（键盘本来就盖在整屏上，输入内容由键盘自己的输入框回显）。
触屏设备保持默认 OFFSET —— 否则键盘会盖住正在编辑的输入框。
`ServerPage` / `LoginPage` 在 `aboutToAppear` 里再调一次（ArkUI-X 换页时可能用新的 UIContext
重置避让模式，页面级兜底避免"第一次进登录页没生效、重进就好了"）。

### 遥控器可达性：初始焦点与组件覆盖

方向键导航依赖"当前焦点节点"，因此每个页面都要有明确的落点。入口页统一在
`onAppear`/`aboutToAppear` 里调用 `TvMode.requestFocus()`：

| 页面 | 初始焦点 |
| --- | --- |
| `MainShell` | 当前底部 Tab（`shell-tab-<index>`）；抽屉打开时首个菜单项；`onPageShow` 再补一次 |
| `SearchPage` | 搜索输入框 |
| `DetailPage` | 主播放按钮（按钮自身 `onAppear`，等异步内容渲染完才要焦点） |
| `MusicPlayerPage` | 播放/暂停 |
| `AlbumDetailPage` | 「播放全部」 |
| `PlayerPage` | 中央播放/暂停；播放结束落「重播」；音频/字幕面板落「关闭」；锁屏提示落解锁按钮 |
| 所有带 `PageHeader` 的二级页 | 返回按钮（`PageHeader` 默认 `autoFocusBack`），设置/管理等约 30 个页面无需各自实现 |
| 协议页（`PageScaffold` + `AppTopBar`） | 返回按钮（`autoFocusBack: true`）；页面只有静态文本，否则无任何焦点节点 |
| 媒体库 / 播放列表 / 筛选浏览 / 继续观看 / 人物页 | 首个卡片（`MediaCollectionView({ focusFirst: true })`） |
| 艺术家详情 / 播放列表详情 | 首张专辑 / 首条曲目（`onAppear` 只触发一次） |

`PageHeader` 的返回按钮 id 由模块级自增序号生成（`page-header-back-N`），避免多个页面的
返回按钮在组件树里重名后 `requestFocus` 拿到栈底那个；页面自己的落点（卡片、播放按钮）
`onAppear` 晚于顶栏，后请求的焦点会覆盖返回按钮，符合"直接进内容"的预期。

交互组件不再逐个手写：`AppIconButton` / `PrimaryButton` / `SecondaryButton` / `TextButton` /
`DangerButton` / `ChipButton` / `SettingCell` / `SettingRadioRow` / `SectionTitle` /
`PlayerToolButton` / `MediaCard` / `EpisodeCard` / `LibraryTile` / `HeroBanner` / 首页 Tab /
播放列表曲目行 / 专辑曲目行 都已带 `.focusable(true)` + 焦点环 + `TvMode.handleConfirmKey`。
焦点环用 `.border({ width: TvMode.focusRingWidth(), ... })` 而不是 `stateStyles.focused`：
前者在圆形按钮/自定义 Row 上都能画，且触屏设备宽度为 0（不闪边）。

**播放页的"隐形焦点锚点"**：控制条 5 秒后自动隐藏，原焦点节点会随 `if (showControls)`
一起卸载，遥控器随即失去导航起点。`PlayerPage` 在控制条隐藏（或锁定）时渲染一个
1vp 的透明 `IdleFocusAnchor`（id `player-idle-anchor`）接住焦点，任意按键先唤回控制条；
控制条重新挂载后由播放按钮的 `onAppear` 把焦点接回去。锁定态同理：锚点唤出锁提示，
提示自动收起时再把焦点交还锚点。

**结论**：D-pad 几何导航本身可用（不需要自建焦点路由），缺的只是「确定」键的激活意图 ——
所以修法就是在可点击组件上补一次 `onKeyEvent` 响应（`TvMode.handleConfirmKey`）。
输入框仍是特殊区域：焦点进去后方向键被 `TextInput` 吃掉，只能在 `onKeyEvent` 里用
`handleInputVerticalNav` 把上下键改写成"聚焦相邻控件"。登录页、服务器页、搜索页已接
（搜索框 DOWN → 类型筛选第一个 chip）。

管理端设置页的表单（2026-11 补齐）：`NetworkSettingsPage` / `TranscodingSettingsPage` /
`ResumeSettingsPage` / `PlaybackSettingsPage` / `LibraryDisplaySettingsPage` /
`PluginRepositoriesPage` / `LibraryOptionsPage` / `BrandingSettingsPage` 的每个
`TextInput` / `TextArea` 都挂了 `.id()` + `onKeyEvent`，相邻控件按页面里真实的上下顺序接成链：
UP/DOWN 落在下一个输入框时直接 `requestFocus`，落在设置行/按钮时走 `handOffFromInput`
（先结束编辑会话再回焦）。`handleInputVerticalNav` 的第 5/6 个参数分别是
`nextIsButton` / `prevIsButton` —— 两侧控件类型不同时（例如 UP 是设置行、DOWN 是下一个
输入框）必须分开声明，否则会走错转移路径。每条链的最后一环都落在保存按钮上，
遥控器进了表单也能一路走到保存。

### 焦点树登记的三条平台限制（2026-10 实测，v1001025 已修）

这三条是本项目在 TCL 电视上"遥控器完全没反应"的真正根因，之前误判为"引擎不支持焦点"：

1. **可聚焦容器不登记焦点**。`Row`/`Column` 即使显式 `.focusable(true)` 并挂了 `.id()`，
   `focusControl.requestFocus(id)` 也返回 `false`，遥控器永远落不上去。
   只有 `Button`、`Text` 这类**真实控件**才会被登记（`PrimaryButton` 里的 `Button` 一直能命中）。
   修法：`MediaCard` / `LibraryTile` / `EpisodeCard` / `SettingCell` / `SettingRadioRow` /
   `ShellTab` 的根统一改成 `Button({ type: ButtonType.Normal, stateEffect: false })`，
   加 `.padding(0)` + 透明底，视觉与布局不变，焦点环仍由显式状态画。
   > 判据：拿 `focusControl.requestFocus(id)` 的布尔返回值探；`false` 就是没登记。
2. **`if` 条件分支里创建的节点不进焦点树**。底部页签行原本整块包在
   `if (!this.videoFullscreen)` 里，页签 id 一律查不到。改用
   `.visibility(Visibility.None)` 收起（节点留在树上、不占布局、不吃点击）；
   不能用 `opacity(0)`（透明按钮仍可点）。
3. **`stateStyles.focused` 只加不清**。一张卡拿到焦点后，后续被焦点命中的卡都会各自
   留一圈品牌色描边（媒体库 6 列同时亮 3~4 个框）。焦点环一律改成 `onFocus`/`onBlur`
   驱动 `@State focusedRing`，边框与缩放都跟着真实焦点走。

另外两点配套修正：

- **一次性申请会静默落空**。卡片/设置行多是"数据到位后才渲染"，在它 `onAppear` 那一刻
  节点还没登记，`requestFocus` 返回 false 且不抛异常。`TvMode.requestFocusRetry(id)`
  用返回布尔值做有限次重试（120ms × 6），列表首页卡、压栈页返回按钮都改走它 ——
  这修掉了"进入列表页/设置页后遥控器没反应"。
- **`activate()` 抛异常会连带吞掉 `requestFocus`**。`TvMode.requestFocus` 内部拆成
  分段 try，并补 `focusControl` 全局通道（不依赖 `UIContext` 实例，`setTimeout` 里也可用）。

诊断手段：release 包不可 `run-as`、TCL 的 hilog 又不进 logcat，排障期临时在页面根
`.overlay()` 一个显示 `focusControl` 探针结果的 HUD（查得到/查不到直接上屏），
比猜快得多；验证完记得删掉。日志用 `TvMode.logFocus`（hilog + console 双写）。
**v1001114 已移除**登陆/服务器页的轨迹 HUD、`TvMode.trace` 与 EntryAbility 的延后 CA 重跑，
正式包里不再有排障代码；需要时按本节方法临时加回。

### 弹层关闭后焦点失效

`bindSheet` / 自绘浮层关闭时，里面的焦点节点随组件卸载，**焦点不会还给打开它的按钮**。
电视上表现为：弹一次「播放选项/标记已看/更多」再关掉，遥控器方向键和确定键全部没反应
（没有焦点节点时按键无处可去）。修法分两步：

- **进**：每个弹层根节点 `onAppear` 主动 `TvMode.requestFocus` 到自己的首控件
  （`DetailPage` 的 `sheet-play-transcode` / `sheet-mark-confirm` / `sheet-playlist-create` /
  `sheet-info-close`；`AudioSettingsPage` 的 `audio-lang-any`；`HomeSettingsPage` 的 `home-sheet-done`；
  媒体库自绘筛选面板 `library-filter-first`）。
- **出**：记录打开弹层的入口控件 id（`sheetFocusReturn`），
  `bindSheet` 的 `onDisappear` 或浮层 `Column` 的 `.onDisAppear` 里显式回焦。
  媒体库筛选面板的「完成」与遥控器返回键都走 `closeFilterPanel()`，统一回焦「筛选」按钮
  （返回键用 `KEY_BACK`/`KEY_ESCAPE` 在遮罩层 `onKeyEvent` 里接管，先收面板而不是退出页面）。

弹层内的 Toggle / Checkbox / Select 本身设为 `.focusable(false)`，焦点交给整行，
由整行的 `onKeyEvent` 响应确定键完成切换；`TextInput` 用 `handleInputVerticalNav` 把
DOWN 键交给下面的列表/按钮，否则遥控器会卡在输入框里。

`@Entry` 页面还要实现 `onBackPress(): boolean`：**弹出层打开时返回键必须先收弹层**，
否则 ArkUI 直接把整页出栈，用户以为"按返回没生效"却已经被弹回上一页。
写法统一为"有弹层就 close 并 return true，否则 return false"：
`UsersPage`、`LibrariesAdminPage`、`LibraryPathsPage`、`PluginsPage`、`ApiKeysPage`、
`DevicesPage`、`TasksPage` 已接。自绘筛选面板另有遮罩层 `onKeyEvent` 接管 BACK，
两者不冲突（面板打开时页面根仍会收到按键，但 `closeFilterPanel()` 幂等）。

弹层进入时的回焦 id 必须和弹层里控件**实际登记的 id 完全一致**。`UsersPage` 编辑用户弹层
曾把「管理员」行的 id 写成 `user-edit-cfg-IsAdministrator`，但用户策略行用的是 `ToggleRow`
（登记 `user-edit-row-<key>`），`user-edit-cfg-*` 只属于「用户偏好」区的
`ConfigurationToggleRow`。`requestFocus` 报 `150003`，光标落到弹层末尾的「取消」上，
表现为"弹层出来了但方向键乱跳、管理员开关进不去"。改 id 前先 grep 实际的 `.id(...)`，
并注意同页同名前缀的两套行模板。

### 弹层里的"整行开关"：焦点层与滚动（2026-11 真机）

两个叠加问题，只有上机走查才会暴露：

1. **`Button({ type }) { 自定义子节点 }` 在弹层里登记不进焦点树**。同样写法在普通页面
   （`MediaCard`）能聚焦，但放进 `if` 条件渲染的自绘弹层后，`requestFocus` 不报错、
   `onFocus` 永不触发，`uiautomator dump` 里该节点 `focusable="false"`。这是平台限制
   （`SettingCell` 顶部注释记录过同一现象），不是 `.focusable(true)` 写错。
   修法同 `SettingCell`：内容层不参与焦点，电视上叠一个透明的**标签按钮**
   `Button(' ')` 作焦点层，id / 焦点环 / 确定键都挂在这一层。
   焦点层高度不能写 `'100%'`——在 `Scroll` 里会解析成整块视口，焦点环糊满全屏；
   用内容行 `onAreaChange` 实测高度（`UsersPage.switchRowHeight`），和 `SettingCell.bodyHeight` 同理。
2. **弹层内容超过一屏时没有滚动**。`UsersPage` 编辑用户弹层有 8 个策略开关 + 2 个输入框 +
   4 个偏好开关 + 按钮，1080p 下「保存/取消」在屏幕外（`uiautomator` 里 bounds 为 `[0,0][0,0]`），
   触摸和遥控器都够不到。内容必须套 `Scroll` + `constraintSize({ maxHeight: '92%' })`；
   焦点移动时 `Scroll` 会自动把目标滚进视口（实测从「管理员」一路 DOWN 到「取消」全程跟焦）。

已上机验证（TCL m7642，v1001118）：编辑用户弹层打开即落焦「管理员」；DOWN 逐行走完
两段开关与输入框，焦点环与滚动跟随；BACK 关闭弹层、页面不弹出、光标回到「编辑」。
`LibrariesAdminPage` 的重命名弹层同样验证了 BACK 收弹层 + 回焦「重命名」。

### "值改了画面不变"：`@Builder` 参数与 ForEach 稳定 key 的坑（2026-11 真机）

电视走查时反复出现"状态明明改了、界面不动、再按又回到原样"，根因是同一个：
**ArkUI 只在首次构建时给 `@Builder` 传参；ForEach 的 key 不变时也不重跑 item 构建函数。**
两种写法都会让界面（以及后续回调算出的新值）永久停在旧值。

1. **`@Builder` 参数按值传入、只求值一次**。`SubtitleSettingsPage` 的 `PickerRow(title,
   displayValue, ...)` 把它改成 `@Component SubtitlePickerRow` + `@Prop displayValue` 后
   才随父级刷新。判据：父级 `@State` 变了、`Text` 还是旧字符串，就是这个问题。
   跨行复用的、依赖状态的设置行一律用 `@Component`，不要用 `@Builder` 省事。
2. **ForEach 用稳定 key 保焦点，就要接受 item 不重建**。`PluginRepositoriesPage` 与
   `HomeSettingsPage` 的弹层都用 `key = url / id`（换 key 会销毁焦点层、焦点掉进输入框），
   结果行里的 `@Prop toggleOn` / `@Prop checked` 停在首次值：
   - 仓库开关第一次按下把 `false` 传给页面，第二次仍用旧的 `toggleOn=true` 算出 `false`
     再传一遍 —— 开关永远关不掉、"有未保存的修改"也一直不消；
   - 多选行同理，`!this.checked` 恒为同一个值，勾不上也取消不掉。
   修法分两种，选哪个取决于状态归谁：
   - **状态在子对象上**：`@Observed class RepoEntry` + 行组件 `@ObjectLink repo`，
     行内直接改字段，只有这一行重绘、焦点不丢；页面再 `this.repos = this.repos.slice()`
     换一次数组引用，让 `isDirty()`/保存按钮这些页面级表达式重算。
   - **状态在页面数组里**：行内留 `@State checkedLocal` 镜像，`aboutToAppear` 从 `@Prop`
     初始化，确定键/点击走同一个 `flip()`（先改镜像→立即重绘，再把新值交给页面）。
     弹层关闭即销毁、重开重建，不会积累脏镜像。
3. **"内容 + 焦点"的组件，根节点形态也要逐个复查**。`SettingRadioRow` 原本根是
   `Button({ type: ButtonType.Normal }) { Row{...} }`，注释还写着"同 SettingCell" —— 但
   `SettingCell` 实际用的是透明 `Button(' ')` 焦点层。实测主题页方向键停在「返回」上不动，
   所有单选行都没进焦点树。改成同一套叠层（视觉层 + 透明标签按钮）后单选行才可达；
   ForEach 的 key 里带选中态（`${value}-${selected}`）让选中后重画，并在 120ms 后
   `requestFocus` 回同一行 —— 否则旧焦点节点随旧行销毁，焦点会掉回返回按钮。
   开关行同理：`ControlsSettingsPage` 的 `@Builder SwitchRow(..., isOn, ...)` 实测连按两次
   开关图形不动，改成 `@Component + @Prop` 后正常。多个管理页共用的是
   `components/SettingsToggleRow.ets`（标题 + 说明 + `@Prop isOn` + `controlId`）。

配套的两条确定键结论（v1001118 起）：`TvMode.handleConfirmKey` **只认 `KeyType.Down`** ——
一次 `DPAD_CENTER` 会依次送来 `2016/0`、`2016/3`、`2016/1`，按 `type !== Up` 判断会执行两次
（循环选择跳两格、开关连按两次等于没按）；而 `ENTER`（2054，依次 `3/1`）由平台转成默认点击，
走 `onClick`，`DPAD_CENTER` 不会走 `onClick`，所以焦点层的两条路径都要接、且不能互相重复。
滚动容器用 `.layoutWeight(1)` 而不是 `.height('100%')`，否则焦点自动滚动会把行对齐到视口外。

已上机验证（TCL m7642，adb 键值）：v1001136 插件仓库开关一次一档
（开→关并出现"有未保存的修改"→开并回到"与服务器一致"），首页多选弹层勾选/取消各一次生效、
焦点与"完成"回焦均正常；字幕 PickerRow 在 v1001134 验证为每次一格、开关行单次切换。
v1001137：主题页单选行可聚焦，选「浅色」「深色」各一次生效、焦点留在原行，强调色切换同步；
控制页「启用游戏手柄」「启用平滑滚动」各连按两次，开关图形与状态一一对应。
v1001138：网络页「自动创建端口映射」关→开（出现未保存）→关（回到与服务器一致），
`SettingsToggleRow` 的 `@Prop isOn` 链路正常。



### 从压栈页返回后的焦点恢复

详情页/播放页等压栈期间，下层页面的焦点节点会失活，`router.back()` 回来后若没有落点，
遥控器方向键与确定键全部无反应。各列表页在 `onPageShow` 里把 `restoreTick` 自增，
`MediaCollectionView` 的 `@Prop @Watch('onRestoreTick')` 收到后把焦点还给**用户最后停留的那张卡片**：
`MediaCard` 在 `onFocus` 里上报下标（`lastFocusedIndex`），恢复时按下标取组件 id。
不固定回第一项——那会把列表拽回顶部；下标越界（例如播放列表被删变短）时落到新的最后一张。

- 已接线：媒体库、浏览、筛选浏览、继续观看、人物、搜索、播放列表。
  `LibraryPage` 是「`@Entry` 外壳 + `LibraryContentView`」两层结构，外壳收页面生命周期、
  自增后以属性透传（内容组件不是 `@Entry`，收不到 `onPageShow`）。
- 内嵌底部页签的 `HomePage` / `MusicPage` 不接：外壳 `MainShell.onPageShow` 已有页签焦点锚点。
- `PlaylistsPage` 原来每次 `onPageShow` 都 `reload()` 切到「加载中」，列表被卸载重建、落点必丢；
  改为静默刷新（`reload(true)`：不切加载态、失败保留旧列表、成功后替换数据），列表不重建才能恢复焦点。
- `@Watch` 对初始值不回调，所以首次进页仍由 `focusFirst` / `onAppear` 负责；返回时才走恢复路径。

### 遥控器「菜单」键：长按的替代

条目操作菜单（收藏、标记已看、加入播放列表）原本挂在 `LongPressGesture` 上，D-pad 无法长按。
`MediaCard` 在 `onKeyEvent` 里额外响应 **`KEYCODE_MENU`（Android 82 → ArkTS 2067，`TvMode.handleMenuKey`）**，
按下即调起同一个 `MediaItemMenu`；网格与列表两种形态都接。若具体机型的遥控器没有菜单键，
菜单入口还可以从详情页右上角按钮进入。

### 设置页取值的电视方式

`Select` 的下拉弹层在电视上打不开（`DPAD_CENTER` 不转点击），因此：

- `SubtitleSettingsPage` 的 PickerRow：焦点交给整行，确定键**循环切换**取值；
- 开关行（Controls / Subtitle / `ItemMetadataPage` / `AdminConfigEditor`）：`Toggle.focusable(false)`，整行确定键切换；
- 排序行（HomeSettings）：▲/▼ 各自可聚焦，确定键执行上移/下移；
- 元数据编辑页的下拉（`ItemMetadataPage.SelectRow`）：整行确定键循环，首项「不设置」也参与循环；
- 详情页音轨/字幕下拉：整行确定键循环，「未选择」参与循环（切回即由服务端决定）；
- 多选弹层：Checkbox 不聚焦，整行确定键勾选，底部「完成」回焦到触发设置行。

错误态整页往往只剩一个动作：`EmptyState` 带「重试」时出现即落焦；启动失败页
`SplashPage` 的「重试」同样带焦点环与确定键处理，避免服务器异常时电视无入口可操作。

### 仍待补的电视可达项

- **管理端裸按钮（2026-11 已处理）**：`UsersPage`、`LibrariesAdminPage`、`LibraryPathsPage`、
  `LibraryOptionsPage`、`PluginRepositoriesPage`、`TranscodingSettingsPage` 等页的「保存/创建/删除」
  与确认弹层已统一换成 `PrimaryButton` / `SecondaryButton` / `DangerButton` / `ChipButton`
  （焦点环 + 确定键），弹层关闭时用各页的 `focusReturnId` + `refocus()` 把光标还给触发控件；
- **管理端表单（2026-11 已接）**：`NetworkSettingsPage`、`TranscodingSettingsPage`、
  `ResumeSettingsPage`、`PlaybackSettingsPage`、`LibraryDisplaySettingsPage`、
  `PluginRepositoriesPage`、`LibraryOptionsPage`、`BrandingSettingsPage`、`UsersPage` 的输入框
  逐个 `.id(...)` + `onKeyEvent`，按真实的从上到下顺序串成 `handleInputVerticalNav(prev, next)`，
  最后一环落到页面「保存」按钮。`prevIsButton/nextIsButton` 现在只用于标注两侧控件类型；
  实现上文本→文本与文本→按钮都走 `handOffFromInput`（软键盘未收时直接 `requestFocus` 会失败）。
- **整行 `Button({type}) { 子节点 }` 已并到焦点层（2026-11）**：`AdminHubPage`、
  `PluginRepositoriesPage`、`SubtitleSettingsPage`、`HomeSettingsPage` 的卡片/设置行统一走
  `SettingCell` 或同款"视觉层 + 透明 `Button(' ')`"结构；上机验证了焦点环、确定键、
  Picker 循环与多选勾选。
- **`@Builder` 取值行（2026-11 全量收口）**：`TranscodingSettingsPage`（14 处）、
  `LibraryOptionsPage`（13 处）、`NetworkSettingsPage`（10 处）、`ControlsSettingsPage`、
  `ShortVideoSettingsPage`、`ItemMetadataPage`（5 处）的开关行都改成直接实例化
  `components/SettingsToggleRow.ets`（`@Component + @Prop`），不再经过页面内 `@Builder`。
  勾选行与抓取器列表改用新增的 `components/SettingsCheckRow.ets`：整行透明焦点层 + 行内
  `@State` 镜像，`ForEach` 的 key 不再带勾选态（重建会丢焦点），勾选立即重绘。
  `MetadataSettingsPage` 的保存器/抓取器勾选行、按条目类型的 chip、`LibrariesAdminPage`
  添加媒体库的类型 chip 同样收口；`ItemMetadataPage` 的开关行已迁移，但该页输入框仍属盲区（见下）。
- **选中态重建后的回焦（2026-11）**：只要 `ForEach` 的 key 里带选中态（否则选中底/下划线
  不会重画），选择后整行/整排会被重建、焦点随旧节点销毁。统一在动作后
  `setTimeout(120ms)` + `TvMode.requestFocus(UIContext, id)` 把焦点还给同一项：
  `ThemeSettingsPage`、`ShortVideoSettingsPage`（媒体库开关与清晰度）、`HomeSettingsPage`
  的媒体库排序（移动后回到同方向按钮）、`SubtitleSettingsPage` 的文本颜色色块、
  `LibraryPage` 的分类 chip、`DetailPage` 的季标签、`PlayerPage` 的轨道行（补了
  `track-<kind>-<value>` 的 id）、`MetadataSettingsPage` 与 `LibrariesAdminPage` 的类型 chip。
- **`UsersPage` 仍需普通账号复测**：策略/偏好开关的嵌套 `@Builder`（取值陈旧的根因）已改为
  页内 `@Component UserSwitchRow`（`@Prop on` 随父级刷新，见 2026-11-21 一节）；
  当前登录管理员受保护、开关禁用，测试服上仍未实测过非管理员账号的开关图形跟随。
- **输入框之间仍偶发失败**：软键盘打开时 `requestFocus` 另一个 `TextInput` 在 ArkUI-X Android 上
  会抛 `150003` 或返回 false，`handOffFromInput` 的 40/220/600ms 重试只能缓解；
  真机上表现为"新输入框要再按一次 DOWN 才进得去"。属平台限制，未找到稳定规避手段。
- **`ItemMetadataPage` 表单盲区（2026-11-21 已接链，待上机）**：17 个输入行 + 6 个 Select 行
  + 外部 ID ForEach 输入框全部登记了 id，按渲染条件动态组链（`inputChain()`），
  UP/DOWN 经 `handleInputVerticalNav` 逐站走，末站是「保存」。
  注意：Select 行外层是 `Button({type}) { 子节点 }`（与 MediaCard 同形态，主体内容里
  预期可登记），若上机发现链在该站落空（焦点真空），按 `SettingCell` 换叠层；
- **从压栈页返回后的焦点恢复（2026-11 已上机确认）**：`restoreTick` 机制在 v1001141 实测有效 ——
  `HomeSettingsPage`、`播放（服务器）`、`品牌`、设置中心返回时焦点都回到触发卡片
  （设备实测 id 分别为 `settings-local-4`、`settings-server-2`/`7` 等）；若个别页面
  `onPageShow` 早于焦点节点可用，仍可能需要延后一帧再 `requestFocus`；
- **自绘筛选面板不限制焦点越界**：面板打开时焦点已能进入，但从底部 chip 按 DOWN 仍可能落到
  遮罩后的卡片上（ArkUI 的几何导航不理会 z 序）。彻底隔离需要 `focusScopeId`（API 12+，
  ArkUI-X Android 上未验证），当前先按"不引入未验证焦点作用域"处理；
- `MediaItemMenu`（系统 ActionMenu）弹出后的 D-pad 行为未上机验证 —— 系统菜单与 ArkUI 焦点是两套体系。

### 详情页与播放页遥控收口（2026-11 真机，v1001141）

- **详情页进入即落在「播放」**：`DetailPage` 的 `detail-play` 是首屏唯一主操作，进入页面后
  直接拥有焦点；收藏（`detail-favorite`）、已看（`detail-mark-played`）、元数据
  （`detail-metadata`）与每张分集卡（`episode-<id>`）都有 id，方向键可达、确定键生效。
- **收藏/已看图标不刷新**：`MediaItem` 不是 `@Observed`，原地改字段不会重绘。详情页改为
  `@State favorite/played` 镜像，`loadDetail` 与切换动作同时写两份；设备实测点按后图标
  与「已加入我的最爱 / 已取消收藏」提示同步变化，焦点停在原按钮。
- **已看确认弹层回焦**：`sheet-mark-confirm` 确认后弹层卸载，焦点自动回到 `detail-mark-played`；
  取消（`sheet-mark-cancel`/BACK）同理。
- **从播放页返回要重载**：播放期间服务端更新进度与「已看」，`PlayerPage.aboutToDisappear`
  通过 `common/PlaybackReturnSignal` 登记 `itemId`，详情页 `onPageShow` 只认领同一 id
  并 `reloadKeepingSeason()`，随后 160ms 回焦 `detail-play`。设备实测：播放 20s 后返回，
  分集列表出现进度条、焦点在「播放」；从别的条目返回不会误触发。
- **季标签切换后回焦**：季 chip 的 `ForEach` key 带选中态（`<id>_<index>_<selected?1:0>`），
  切换会重建整排；动作后 120ms 回焦 `season-<index>`。设备实测切到「第二季」后焦点仍在
  同一 chip，分集列表随之刷新。
- **播放页返回键此前完全无效（已修）**：`PlayerPage` 没有任何 BACK 处理，控制条按钮又把
  按键吃在自己那层，TCL 实测连按三次返回仍停在播放页 —— 用户只剩左上角 48vp 箭头，
  而遥控器点不到它。现在页面根与待机锚点都接 `TvMode.KEY_BACK`：先 `flushStop()` 补报
  最终进度再 `router.back()`；设备实测控制条显示/隐藏两种状态下都能一次返回详情页。

**已上机验证（v1001141）**：详情页初始焦点/收藏/已看（含确认弹层）/季切换/播放返回重载与回焦；
`HomeSettingsPage` 媒体库排序上移与还原（行内容、序号、脏标记、焦点环全部跟随）；
`TranscodingSettingsPage` 开关；`LibraryOptionsPage` 开关与勾选行；`MetadataSettingsPage`
勾选行与按条目类型 chip（依赖面板同步刷新）。`ShortVideoSettingsPage`、`SubtitleSettingsPage`
色块、`LibraryPage` chip 已在 v1001139 验证。

### 播放页工具行 / 元数据表单 / 用户开关行收口（2026-11-21，**待上机**）

- **播放页底部工具行遥控不可达（v1001141 遗留，本轮修复）**：根因与弹层一节相同 ——
  `PlayerToolButton` 是 `Button({type}) { Row{图标+文字} }`（自定义子节点 Button），
  在 `if (showControls)` 条件覆盖层里**不登记进焦点树**；`MediaCard`/`EpisodeCard` 同形态
  可聚焦是因为它们在主体内容里，不在条件覆盖层。中央播放键早在 v1001092 就因同一根因
  换成了叠层（代码注释可查）。修法：
  - `PlayerToolButton` 改「视觉层 + 透明 `Button(' ')` 焦点层」，焦点层尺寸取内容
    `onAreaChange` 实测的**宽和高**（按钮宽度按内容自适应，`'100%'` 会在 `Flex` 换行
    布局里反向撑坏父容器）；焦点环/发光画在视觉层上，与内容尺寸天然对齐；
  - 6 个按钮登记 id：`player-tool-aspect/orientation/track/speed/pip/soft`；
  - `player-play` 焦点层显式接管 **DOWN** → `requestFocus('player-tool-aspect')`：
    中央簇与工具行之间只有进度条与点击穿透区，而 **Slider 在本平台不登记焦点目标**，
    几何导航没有可落的中继点（这解释了 v1001141 实测"DOWN 后焦点原地不动"）。
  上机要验的点：DOWN 进工具行、左右走完 6 个按钮、确定键生效（尤其「音频/字幕」开面板）、
  UP 从工具行回中央簇（这一跳仍走几何导航，未显式接线）。
- **`UsersPage` 策略/偏好开关行**：嵌套 `@Builder`（`ToggleRow` → `SwitchRowBody(label, on)`）
  正是文档"取值行"一节的病根 —— `on` 按值传进嵌套层只求值一次，开关图形停在初始值。
  改为页内 `@Component UserSwitchRow`（`@Prop on/disabled` 随父级刷新；`flip` 回调只捕获
  稳定的 `key`，当前状态由页面方法现读，规避"父级重渲染不刷新子组件普通成员"）。
  焦点层从页面级 `focusedRow` 状态改回组件内部 `@State focused`（同 SettingCell），
  删掉了全页共享的 `switchRowHeight`（每行量自己的高度）。
- **`ItemMetadataPage` 表单链接力**：`TextRow`/`TextAreaRow`/`SelectRow` 增加 id 参数，
  27 处调用点全部接线；外部 ID 的 ForEach 输入框用 `meta-extid-<key>`（key 是 ASCII 提供方名）。
  该页行按条目类型条件渲染，所以**邻接关系不写死**：`inputChain()` 按与各 Section `if`
  相同的条件动态组链（`contentTypeOptions`/`showsMusicRows`/`itemType`/`providerEntries`/
  `remoteSearchType`），输入框在 `onKeyEvent` 里现查 `inputPrev/inputNext`。
  改页面结构时必须同步改 `inputChain()`（方法注释里写明了条件清单）。
  两个已知妥协：① 锁字段/刷新模式 chip 排不入链（与输入框隔着整块面板，
  焦点一旦落到 chip 上几何导航能继续走）；② Select 行外层仍是自定义子节点 Button
  （与 `MediaCard` 同形态、主体内容里预期可登记），若上机发现落点失效就换 `SettingCell` 叠层。
- **`Circle { SymbolGlyph }` 图标键批量换形（同批第二项）**：按平台限制对全工程做形态排查，
  把剩余的 `Button({type: Circle}) { SymbolGlyph }` + `focusable(true)` 统一换成
  `AppIconButton`（±10s 键同款形态，真机验证过可走位）：
  - **`PlayerPage` 解锁按钮（player-unlock）是本轮最实的发现**：它挂在
    `if (lockBadgeVisible)` 条件覆盖层里，遥控器此前根本够不到 —— 锁定态下
    待机锚点把 BACK 转成退出播放，用户实际只剩"退出"一条路，**解不了锁**；
  - `PlayerPage` 重播键（player-replay）：「播放结束落重播」的初始焦点此前静默失败；
  - `MusicPlayerPage` 上一首/播放/暂停/下一首（music-prev/play/next）：
    整页控制全押在 `requestFocus('music-play')` + 左右走位上，形态不换等于整页不可操作；
  - `AlbumDetailPage` 随机播放（album-shuffle）、`SearchBar` 清除按钮 ——
    后者注释写着"统一走 AppIconButton"但代码**漏转换**：
    排查这类问题不能信注释，要认形态。
  这些控件的 `focusKey`/`clearFocused` 环状态已无人消费，一并删除
  （`PlayerPage`/`AlbumDetailPage` 的 `focusKey` 仍服务其余主体内容控件，保留）。
  上机要验：锁定→单击显锁→确定键解锁；播放结束重播一键可达；音乐页三键走位与初始焦点。
- **弹层形态审计（同批第三项）**：对 `bindSheet` 与自绘 `if` 覆盖层逐行核查交互控件形态：
  `PlayOptionsSheet` 转码行、`TrackRow`（音轨/字幕行）、UsersPage 各行、各 `SettingCell`
  均已是叠层形态 ✓；唯一漏网的是 **DetailPage `PlaylistSheet` 的播放列表行** ——
  bindSheet 内容在 Android 侧是独立 `APPLICATION_PANEL` 子窗口，自定义子节点 Button
  在其中同样不登记（转码行 v1001085 实测），且这些行**连 id 都没登记**，
  遥控器在「新建并添加」按钮下就断了路（列表再多也选不到已有播放列表）。
  改为「视觉 Row + 透明标签按钮焦点层」并登记 `sheet-pl-<id>`；
  焦点层高度取 `onAreaChange` 实测（List 里 `'100%'` 会解析成整个列表视口，
  同 SettingCell 在 `Scroll` 里的坑）。
  其余合规保留：主体内容里的 `Button{children}`（PeopleRow、音频/字幕 Select 包裹、
  SectionTitle「更多」、ItemMetadataPage Select 行）与 `MediaCard` 同形、实测可登记。

### v1001142 真机走查结果（2026-11-21，TCL m7642）

- **播放页工具行全链路通过**（《功夫》《进击的刘备》双片验证）：DOWN 进工具行 ✓、
  左右移 ✓、确定开「音频/字幕」面板且焦点自动落「关闭」✓、面板行 UP/DOWN 可达、
  ENTER 生效（关字幕出 toast、切音轨行变蓝打勾）✓、UP 回中央 ✓。
  v1001141 的"DOWN 失败"实为《双瞳》播放崩溃态（`MediaPlayer what=-2147483648`）
  造成的假象 —— **走查必须先确认播放本身稳定，再判焦点**。
- **修正上一条的"Slider 不登记焦点目标"结论：它其实会被登记**。实测 UP 的几何搜索
  落在进度条 Slider 上：焦点环渲染成横贯屏幕的怪框（两条水平线），LEFT/RIGHT 直接
  触发 seek —— 而 HLS 转码流 seek 会崩（`MediaPlayer what=-38`，重试也拉不回，
  只能软解/退出）。v1001143 起电视上 `Slider.focusable(false)`，进度调整走 ±10s 键。
- **顶栏锁/返回键不可达（CP2 阻塞点）**：UP 被 Slider 截住，根本到不了顶栏 ——
  锁定功能在电视上整体不可用。v1001143 修复：锁/返回键登记 `player-topbar-lock` /
  `player-topbar-back`，`player-play` 焦点层 UP 显式接力 `requestFocus('player-topbar-lock')`。
  锁定→显锁→解锁的链路**待 v1001143 上机验证**。
- **软解按钮 ENTER 无反应 —— 根因与修复**（《双瞳》《进击的刘备》两种错误态均复现）：
  不是 `startSoftPlay` 没跑，而是两处状态机漏洞让它"跑了也看不见"：
  ①软解会话打开成功后 `status` 仍停在 ERROR —— 整屏错误覆盖层继续盖住软解画面；
  ②软解提示（打开中/转码流不支持/打开失败）的渲染条件带 `status !== UiState.ERROR` ——
  恰恰这些反馈都发生在错误态期间，全被抑制。修复：`startSoftPlay` 成功路径末尾
  复位 `status = SUCCESS` 并清 errorMsg；软解提示在错误态同样显示（它是软解自身
  的进度信息，与覆盖层里的硬解错误文案不重复）。**待上机验证**。
- 观察项（已登记为台账任务；除注明外未改）：
  - BACK 从音轨面板**直接退出播放页**而非先关面板（一次 BACK 穿透两层）→ #1557（已修，commit 6bc7f4f）；
  - 切音轨后进度回 0:00 —— 转码会话重建，与面板文案「切换即时生效，不中断播放」不符
    → #1563（已修，见下节，commit 6c7dd74）；
  - Slider 聚焦态下按 ENTER 会把滑块描成蓝环（v1001143 focusable(false) 后应消失）；
  - 播放页 BACK 回详情页偶发**转场卡死**（整页左偏、按键无响应，需 force-stop）→ #1558；
  - 首页轮播大图区疑似 D-pad 不可达（tab 栏 DOWN×4 直接跳到「查看全部」）→ #1560；
  - HLS seek 崩溃后「重试」在原位置重开、再崩，形同虚设 → #1564。
### 切轨保进度：改走服务端断点起转（任务 #1563，commit 6c7dd74，离线验证）

- 现象：《功夫》切音轨后进度回 0:00；详情页 9:55 续播实际从 0 播起（shot26 的 0:28
  = 从 0 播了 28 秒）。
- 根因链（依据 vendored `upstream-reference/jellyfin/jellyfin-10.8.12/` 源码）：本工程 `postPlaybackInfo` 请求体
  从不带 `StartTimeTicks`，续播/切轨回位全靠本机 `MediaPlayer.seekTo('.m3u8')` ——
  而这台 TCL 对 HLS 的 seek 要么无声忽略、要么 `what=-38` 打崩会话。
  服务端机制其实完全可用：`MediaInfoController` 接收 `StartTimeTicks` →
  `StreamInfo.BuildParams` 把它编进 TranscodingUrl → ffmpeg `-ss` 断点起转
  （`EncodingHelper.GetFastSeekCommandLineParameter`；HLS 保留原始时间戳，
  播放器时间轴天然是绝对位置），并回显 `MediaSources[0].StartPositionTicks`。
- 修复（三层贯通）：core `PlaybackInfoOptions.startTimeTicks`（按 64 位解析，ticks 超 int32，
  单测断言防回绕）；`PlayerPage.openAndroidPlayer` 每次重建会话前注入当前起点；
  `.m3u8` 本地 seek 降级为「URL 里没有服务端起点」时的兜底；
  `reopenWithTrack` 同步 `startPositionMs`，其 1200ms 盲 seek 不再作用于 Android。
- 待上机验证：切音轨保位、续播落点；若服务端未生效（旧版本）兜底仍会试一次本地 seek。
  同一机制是 #1564（seek 崩溃后重试）与 #1559（大步长 seek）的正解基础。

### 退出/切轨后「继续观看」位置不更新（任务 #1564/#1565，commit fb276d5 + 本次）

- 两处独立缺陷：
  1. **剧集返回不刷新详情页**：`PlaybackReturnSignal` 是单槽、只存播放页的
     `itemId`；播某一集时它是**集 id**，而详情页持有的是**剧 id**，`consume` 永远
     对不上 → 从集播放返回剧详情页不重载，分集进度与「已看」标记停在开播前。
     修复：信号改 `Set` 多 id；DetailPage.playItem 传 `seriesId`（剧 id），
     播放页 aboutToDisappear 同时 mark 集 id 与剧 id。
  2. **切轨悬空旧会话**：切音轨直接重建会话、不给旧会话补发最终状态，服务端要等
     会话超时才收尾，期间「继续观看」读到旧位置。修复：`reopenWithTrack` 重建前
     `reportPlaybackStopped(itemId, 当前位置)`（AGENTS：切换媒体必须补发最终状态）。
- seek 崩溃重试纠偏见 #1564（回退到播放器最后确认位置，两处入口共用）。
- 待上机验证：播一集返回剧详情页应立即带新进度；切轨后「继续观看」位置等于切轨时刻。

### 电视大步长 seek（任务 #1559，本次）

- Slider 移出焦点树后遥控器只剩固定 ±10s，跳片头/片尾要点十几下。
- 新增 `tvSeekBy`：同向 700ms 内连按步长递增 10s → 30s → 60s；连按期间只更新
  `positionMs` 与涟漪/秒数反馈，**最后一次按键 500ms 后**才落位 —— Android 路径
  以目标位置重建会话（走 #1563 的服务端断点起转，彻底避开本机不可靠的
  MediaPlayer HLS seek），鸿蒙/软解路径仍是本地 seek（这两条本来可靠）。
- 锚点键（控制条隐藏时）与控制条上的 ±10s 按钮都已接；页面销毁清理防抖定时器。
- 待上机验证：单按 10s 行为不回退、连按 2~3 下应到 30s、按住重复键 1s 后进入 60s 档；
  重建落位后的进度条位置与画面一致（HLS 保留原始时间戳的直接证据）。

### 首页轮播大图区 D-pad 可达性审计（任务 #1560，离线结论）

- 代码现状（审计过 `components/HeroBanner.ets`）：
  1. **两个历史坑均已修**：`@Builder` 里的 Button 不登记焦点树（UP 永远进不了横幅）
     → 已抽独立组件 `BannerSlide`；焦点反馈缺失（v1001074 实测：全宽元素的发光描边
     被屏幕边裁掉、1.008 缩放三米观距不可见，用户以为"不可达"）→ 已补
     **内缩品牌描边 + 「查看详情」胶囊**两层 opacity 常驻反馈。
  2. 接线完整：根 `Button{...}` + `.focusable(true)`（`Button{children}` 含文本形态
     实测可登记，同 MediaCard），左右键=换推荐位（stopPropagation 防焦点跳出）、
     ENTER=进详情；`Swiper.loop=false` 边界 showPrevious/showNext 自动 no-op。
  3. v1001142 的"tab DOWN×4 直接跳到「查看全部」"与上述现状矛盾——最可能仍是
     **反馈感知问题**（当时截图未聚焦横幅态），或 Swiper 容器内几何走焦被跳过。
- 为区分这两种情形，每个推荐位登记唯一焦点锚点 `hero-banner-{ordinal}`
  （Swiper 预加载相邻页也不重号）；真机若证实走焦被跳过，页签/内容行的
  UP/DOWN 显式 `requestFocus('hero-banner-0')` 接力即插即用。
- 真机走查清单（并入 #1490 CP3）：
  ① 页签 DOWN×1 后横幅是否出现品牌描边+胶囊；② LEFT/RIGHT 是否换推荐位；
  ③ ENTER 是否进详情；④ 横幅上 DOWN 是否到推荐行首卡（跳过→显式接力）；⑤ UP 是否回页签。
- **TCL 安装通道新坑**：第一次调用 extras 用错（`-d` + `--ei version_code`）不报错、
  静默无效，且**污染服务意图队列**（`mIntentList.size != 1` 后每次调用都走 "is installing"
  跳过分支）——重试必须等 4 分钟超时或按文档完整 extras（`--es uri`/`--es version_code`/
  `--es currentPackageName`/`--es install_flag`）重新起序列。走查中途电视失联
  （No route to host，疑待机），恢复后需先验证版本号再走查。

## 5. 验证手段与设备限制

- 目标机型 TCL m7642（`armeabi-v7a`、API 28、1920×1080、`android.hardware.type.television`）。
- **TCL 改了 framework**：`adb install` / `pm install` 被 `persist.tcl.debug.installapk` 拦住
  （shell 无权 setprop、无 root）。可用通道是把 APK push 到 `/sdcard/Download/` 后触发
  系统自带的 PackageInstallerRenew 静默安装：
  ```
  adb push app-release.apk /sdcard/Download/x.apk
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Download/x.apk
  adb shell am startservice -n com.tcl.packageinstaller.service.renew/.PackageInstallerService \
    -a com.tcl.packageinstaller.service.renew.PackageInstallerService \
    --es currentPackageName com.zhonxinya.jellyfin_hmos_flutter \
    --es version_code <AppScope/app.json5 的 versionCode> --es install_flag 0 \
    --es uri file:///sdcard/Download/x.apk
  ```
  **踩坑（2026-10-24 反汇编 PackageInstallerRenew 确认）**：`uri` 必须传 **file:// 路径**。
  服务的 `InstallAppProgressAPI28.initView` 会校验 `Uri.getPath()`：路径里没有 '/'、或没有
  带扩展名的 '.'（`lastIndexOf('.') <= 0`）就直接走 `DLG_URI_PATH_ERROR` 静默失败——
  `content://media/external/file/<id>` 的 path 是 `/external/file/<id>`（无扩展名），必然中招。
  表现为"服务启动了但什么都没发生、版本号不变"，且**失败意图不会移出队列**，
  之后每次调用都因 `mIntentList.size != 1` 走 "is installing" 分支被跳过——
  所以重试前要先等上一次超时（4 分钟）或换一个没被污染的调用序列。
  另外 `version_code` 必须比已安装的高，否则 PackageInstaller 静默跳过。
- 该电视 **screencap 可用**（写到 `/data/local/tmp/x.png` 再 `adb pull`；写 `/sdcard` 会得到
  0 字节）。logcat 只剩 avc 审计行，但 PackageInstallerRenew 的日志走 `MyLog`（tag `qinliang`），
  清一下缓冲区（`logcat -c`）后能抓到。
- 排障主力是 `uiautomator dump`（看文本与 bounds）+ 截图对比；`adb input text` 中文会被
  搜狗 TV 输入法整段丢弃（ASCII 正常），中文检索只能靠滚动列表。
- 装完记得提醒：**关掉电视的 ADB 开关**（5555 常开有风险）。

## 6. Android 播放链路（JfVideoLayer）实测结论

- 通路：`playerOpen`（C++ 协商 PlaybackInfo 出带 api_key 的地址）→ `androidVideoOpen`
  → JNI（应用 ClassLoader loadClass）→ `JfVideoLayer` 在 decorView 上叠 SurfaceView
  （`setZOrderMediaOverlay(true)`，视频在 ArkUI 窗口**下面**，控制条浮在视频上）
  → 系统 MediaPlayer 播放。HLS（m3u8）与渐进转码（stream.ts）两条都已在真机验证通过。
- 进度/状态轮询：`refreshState()` 每秒调 `androidVideoState()`。
  **坑**：起播后 1s 内的首次轮询会赶上 Java 侧"尚未 prepared"（`playing=false`），
  若用它回写 `isPlaying` 会被 `setInterval` 的 `if (this.isPlaying)` 门禁永久 latch 住——
  表现为进度条停在 0:00、控件不自动隐藏、中心键停在"播放"图标。修法：轮询门禁改用
  `androidPlaying || softPlaying || isPlaying`，且 `prepared` 之前不据 `playing` 翻转 `isPlaying`。
- **seek 限制**：渐进转码流（`accept-ranges: none`）缓冲区之外不可 seek，MediaPlayer
  静默失败/触发 onError；HLS 流可原生 seek。因此断点续播只对 m3u8 生效
  （`openAndroidPlayer` 里按 URL 判断），stream.ts 只能从 0 起播。
- 退出播放页：`flushStop` → `androidVideoControl('close')` 释放 MediaPlayer 与 SurfaceView，
  并上报 `Sessions/Playing/Stopped`，已实测连接断开、无残留视频层。
