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
组件侧统一用 `.focusable(true)` + `stateStyles.focused` 描焦点环，颜色取 `textPrimary`
（深色主题=白、浅色=黑），在品牌色底上才看得见。

## 4. ArkUI-X 在 Android TV 上的实测结论（踩坑记录）

| 事项 | 结论 |
| --- | --- |
| `getFocusController().requestFocus(id)` | **可用**，能在 `uiautomator dump` 里看到 `focused="true"` |
| `defaultFocus(true)` | 对**异步判断后才渲染**的组件（隐私弹窗）不生效，只能在自身 `onAppear` 里主动要焦点 |
| 一个焦点节点都没有时 | 遥控器方向键与确认键**完全无响应**（实测连隐私弹窗都过不去），所以入口页必须主动要焦点 |
| D-pad 几何焦点移动 | **不工作**。引擎能收到 keycode 2012–2016 与 Down/Click/Up 全序列，但不做焦点迁移；SDK d.ts 里也没有 `keyboardActive` / `focusNext` 一类开关 |
| DPAD_CENTER(2016) / ENTER(2054) 激活 | **不触发** `onClick`，按钮点了没反应 |
| `stateStyles.focused` 焦点环 | **正常**（模拟器强制 TV 模式目视确认） |
| `napi_get_value_string_utf8` 的"先传 nullptr 查长度"形式 | **不可靠**：Android 上把 41 字节的服务器地址报成 3，URL 被截成头几个字符。改成一次给足固定缓冲区、按实际拷贝长度构造，两端都稳 |
| `input text` 落字符 | 会吞前导字符；先灌 KEYCODE_DEL 清空、打一个占位字符，再分段输入 |

**因此 Android TV 上目前只能操作"已被 requestFocus 聚焦的那一个组件"，跨组件导航不可用。**
可选出路是在 ArkTS 侧自建焦点路由（容器 `onKeyEvent` + 声明邻居 id + 显式 `requestFocus`
+ 自己响应确认键），代价是每个页面都要维护焦点表；这层没做，属于范围决策。

## 5. 验证手段与设备限制

- 目标机型 TCL m7642（`armeabi-v7a`、API 28、1920×1080、`android.hardware.type.television`）。
- **TCL 改了 framework**：`adb install` / `pm install` 被 `persist.tcl.debug.installapk` 拦住
  （shell 无权 setprop、无 root）。可用通道是把 APK push 到 `/sdcard/Download/` 后触发
  系统自带的 PackageInstallerRenew 静默安装；**该通道在本机会话中途失效过一次**
  （服务收到指令但完全不做事、logcat 无痕迹），失效时只能改在电视端手动确认安装。
- 该电视 `screencap` 返回 0 字节，**截图不可用**；logcat 也会被截断。
  所以验证走 `uiautomator dump`（看文本与 `focused` 属性）+ 临时在 UI 上显示探针文本，
  验证完再撤掉探针代码。
- 装完记得提醒：**关掉电视的 ADB 开关**（5555 常开有风险）。
