/**
 * 播放页返回信号。
 *
 * `PlayerPage` 销毁时登记刚播过的条目 id，详情页 `onPageShow` 取走：
 * 播放期间服务端会更新「已看」标记与进度，详情页若不刷新，
 * 用户返回后看到的还是开播前的状态（分集没有进度条、已看完标记也不出现）。
 *
 * 支持多个 id（任务#1565）：播剧集里的某一集时，播放页拿到的 itemId 是**集** id，
 * 而详情页的 itemId 是**季/剧** id —— 单槽版本永远对不上，返回后「继续观看」
 * 与分集进度全都不刷新。mark 可重复调用登记全部相关 id，consume 认领即清。
 *
 * 只认领登记过的 id：从 A 的播放页返回 B 的详情页时不该触发 B 的重载。
 */
export class PlaybackReturnSignal {
  private static pending: Set<string> = new Set<string>();

  static mark(itemId: string): void {
    if (itemId.length > 0) {
      PlaybackReturnSignal.pending.add(itemId);
    }
  }

  /** 取走即清；只有登记过的条目才认领 */
  static consume(itemId: string): boolean {
    if (itemId.length === 0 || !PlaybackReturnSignal.pending.has(itemId)) {
      return false;
    }
    PlaybackReturnSignal.pending.delete(itemId);
    return true;
  }
}
