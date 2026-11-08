/**
 * 播放页返回信号。
 *
 * `PlayerPage` 销毁时登记正在播放的条目 id，详情页 `onPageShow` 取走：
 * 播放期间服务端会更新「已看」标记与进度，详情页若不刷新，
 * 用户返回后看到的还是开播前的状态（分集没有进度条、已看完标记也不出现）。
 *
 * 只认领同一个 itemId：从 A 的播放页返回 B 的详情页时不该触发 B 的重载。
 */
export class PlaybackReturnSignal {
  private static pending: string = '';

  static mark(itemId: string): void {
    PlaybackReturnSignal.pending = itemId;
  }

  /** 取走即清；只有同一个条目才认领 */
  static consume(itemId: string): boolean {
    if (itemId.length === 0 || PlaybackReturnSignal.pending !== itemId) {
      return false;
    }
    PlaybackReturnSignal.pending = '';
    return true;
  }
}
