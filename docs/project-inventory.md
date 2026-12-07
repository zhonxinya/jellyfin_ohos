# 工程盘点结论（2026-11）

> 本文只记录**从仓库现状核出的事实**与团队约定，不重复「项目定位 / 分层 / 集成约定」——
> 那些以 [AGENTS.md](../AGENTS.md) 与 [README.md](../README.md) 为准。
> 本文由一次性只读盘点形成，后续结构变化时按事实更新，不写规划项。

## 工程结构现状

- 仓库名与 bundleName 仍带 `hmos_flutter`，但**工程已无 Flutter**：根目录无 `pubspec.yaml`，
  Flutter-OH 交付路径已退役；主交付为 `native/app/`（Stage + ArkUI）+ `native/core/` 等 C++ 模块。
  包名 `com.zhonxinya.jellyfin_hmos_flutter`，`versionName` `1.1.0` / `versionCode` `1001144`
  （唯一版本源头：`native/app/AppScope/app.json5`，CMake 读出注入 C++）。
- `native/` 五个目录：`app`（hvigor 工程根）、`core`（HTTP / Session / Jellyfin API）、
  `feature/player`（可整目录移植的播放能力：硬解优先、FFmpeg 软解、EGL、字幕，见其 README）、
  `napi`（JellyfinBridge / PlayerBridge）、`third_party`（mbedTLS / nlohmann/json / FFmpeg 8.0 及 NOTICE）。
- `scripts/` 现存脚本分三组：原生 HAP 构建与单测（`build.ps1`、`force-build.ps1`）、
  设备操作（`install.ps1`）、Linux 侧 ArkUI-X / FFmpeg 工具链（`android-env.sh`、`build-apk.sh`、
  `build_ffmpeg_ohos.sh`、`build_ffmpeg_android.sh`、`build_dav1d_ohos.sh`、`pkg-config-shim.sh`、
  `verify_hap_ffmpeg.sh`）。Linux 原生 HAP 构建走命令行工具链的 hvigorw，命令见 README
  「Linux 侧构建」。
- CI 在 `.github/workflows/build.yml`：`core-tests` 主机侧编译运行 `native/core/tests/test_*.cpp`，
  `build` 下载命令行工具、用 `native/app/build-profile.ci.json5`（无签名）构建 HAP 并跑 FFmpeg
  依赖闭包门禁；`release.yml` 按 `v*` 标签产出 arm64 精简包与双 ABI 通用包。
- 根目录的 `tv-*.png` / `.tv*` / `androguard.db` / `productConfig.json` / `.tmp/` / `.Trash-*/`
  均为调试残留，已被 `.gitignore` 覆盖；`docs/v10.8.12.tar.gz` 与其解压目录是 API 对照参考，
  保留。残留处置属破坏性操作，需单独批准，不在本文范围内。

## 基线命令（只记录、按需执行）

```powershell
# Windows / DevEco Studio
.\scripts\force-build.ps1                     # C++ 核心主机单测
.\scripts\build.ps1                            # 原生 debug HAP
.\scripts\build.ps1 -BuildMode release         # release HAP
.\scripts\install.ps1 -Action list             # 设备列表
```

```bash
# Linux（命令行工具链，见 README「Linux 侧构建」）
source /path/to/harmony-sdk-6.1.1/setenv.sh
cd native/app && ohpm install --all
hvigorw assembleHap -p module=entry@default -p product=default -p buildMode=debug --no-daemon
bash ../../scripts/verify_hap_ffmpeg.sh <hap 路径> arm64-v8a x86_64    # 需 LC_ALL=C
```

> 上述 Linux 命令已于 2026-12-07 在本机实跑：构建 `BUILD SUCCESSFUL`、
> `core-tests` 全通过；日志见 `/vol3/1000/Public/Share/workspace/_review/jellyfin-docs/`。

## 分支约定

- 主交付远端是 GitHub `zhonxinya/jellyfin_ohos` 的 `main`；本机同时配了 Gitea 镜像
  `git.speedtest.zhongxinya.top/zxy/jellyfin_hmos_flutter`，**不是基线**，判落地以 GitHub
  远端 `main` 为准（`git ls-remote origin refs/heads/main`）。
- 所有改动走「从主分支建功能分支 → 逐路径暂存 → PR → 门禁/构建全绿 → merge → 删远端与本地分支」，
  不直推 `main`，不用 `git add -A`（多 Bot 共用工作区，避免把凭据文件扫进提交）。
- PR 使用 merge commit，不 squash / rebase——账本、文档与记忆大量引用提交哈希，改写会失效。
- 提交信息用中文前缀 `feat:` / `fix:` / `refactor:` / `test:` / `docs:` / `chore:`。
- 凭据、服务器地址、签名材料与设备 UDID 不进仓库；本机相关配置（`local.properties`、
  `build-profile.json5`）由 `.gitignore` 排除。
