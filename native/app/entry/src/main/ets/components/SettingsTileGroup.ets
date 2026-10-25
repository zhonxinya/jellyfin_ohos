import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { SettingsTile, TvTileData } from './SettingsTile';

/**
 * 电视设置页的一**组**瓦片（按 4 列排）。
 *
 * 为什么瓦片要放进组件、而不是在页面 build 里直接 `ForEach`：
 * 本平台实测「页面 build 里的 ForEach 生成的子树不登记焦点」——同一份数据、
 * 同样的 `SettingsTile`，放在页面里渲染时遥控器完全进不去（日志里 requestFocus
 * 静默无效），而放在组件的 build 里渲染（与 `MediaCollectionView` 的网格同一形态）
 * 才能被引擎识别为焦点目标。
 */
@Component
export struct SettingsTileGroup {
  /** 组内瓦片（4 个一行，最后一行不足 4 个时右对齐留空） */
  @Prop tiles: TvTileData[] = [];
  /** id 前缀：同页多组时避免重名 */
  @Prop idPrefix: string = 'tile';
  /** 该组第一块是否承担整页的初始焦点 */
  @Prop focusFirst: boolean = false;
  /** 是否显示分组标题（服务器 / 账号与关于这类二级分区） */
  @Prop groupTitle: string = '';
  onSelect: (t: TvTileData) => void = (_t: TvTileData) => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  /** 按 4 列切行 */
  private rows(): TvTileData[][] {
    const out: TvTileData[][] = [];
    let current: TvTileData[] = [];
    for (let i = 0; i < this.tiles.length; i++) {
      current.push(this.tiles[i]);
      if (current.length === 4) {
        out.push(current);
        current = [];
      }
    }
    if (current.length > 0) {
      out.push(current);
    }
    return out;
  }

  build() {
    Column({ space: TvMode.sz(12) }) {
      if (this.groupTitle.length > 0) {
        Text(this.groupTitle)
          .fontSize(ThemeConstants.TITLE_SECTION)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .width('100%')
          .padding({ left: TvMode.sz(4), top: TvMode.sz(6) })
      }

      ForEach(this.rows(), (row: TvTileData[], ri: number) => {
        Row({ space: TvMode.sz(14) }) {
          ForEach(row, (t: TvTileData, ci: number) => {
            Column() {
              SettingsTile({
                icon: t.icon,
                title: t.title,
                subtitle: t.subtitle,
                controlId: `${this.idPrefix}-${ri * 4 + ci}`,
                autoFocus: this.focusFirst && ri === 0 && ci === 0,
                onTap: () => {
                  this.onSelect(t);
                }
              })
            }
            .layoutWeight(1)
          }, (t: TvTileData, ci: number) => `${this.idPrefix}_${ri}_${ci}`)

          // 最后一行不足 4 个：补空列，保证每块瓦片等宽（否则会被 layoutWeight 拉宽）
          if (row.length < 4) {
            ForEach(new Array(4 - row.length).fill(0), (_v: number, pi: number) => {
              Column().layoutWeight(1)
            }, (_v: number, pi: number) => `${this.idPrefix}_spacer_${ri}_${pi}`)
          }
        }
        .width('100%')
      }, (row: TvTileData[], ri: number) => `${this.idPrefix}_row_${ri}`)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

}
