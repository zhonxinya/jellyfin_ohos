import { SettingsPage } from './SettingsPage';
import { ThemeColors } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 电视端「设置」的独立承载页（压栈页）。
 *
 * 为什么设置不能继续做 `MainShell` 里的第 4 个 `TabContent`：
 * 本平台实测，遥控器从顶部菜单栏按 DOWN 无法把焦点送进该 TabContent 的内容区 ——
 * 节点在树上、bounds 正常、`requestFocus` 返回 HIT，但焦点始终停在页签上；
 * 同一 `Tabs` 里其它页签（如视频页空态按钮）却能正常拿到焦点。
 *
 * 而**压栈页里的 `Grid`** 是这份工程里被反复验证可聚焦的形态（媒体库网格、
 * 继续观看货架、搜索结果都是）。所以电视上点「设置」时改为 `pushUrl` 打开本页，
 * 内容复用同一个 `SettingsPage`（`embedded: false` → 带返回键的页头）。
 *
 * 手机端不受影响：仍走页签切换，`SettingsPage` 的 `embedded: true` 分支。
 */
@Entry
@Component
struct SettingsRoutePage {
  /** 主题切换信号：与外壳共享同一套「改主题 → 全站重建」机制 */
  @State private themeTick: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  build() {
    Stack() {
      SettingsPage({
        themeTick: $themeTick,
        // 非嵌入：设置页自己渲染 PageHeader（含返回键与它的初始焦点）
        embedded: false,
        settingsTick: 0
      })
    }
    .width('100%')
    .height('100%')
  }
}
