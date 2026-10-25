import { MediaItem } from '../models/MediaItem';

/**
 * `LazyForEach` 的数据源（ArkUI 的 IDataSource 实现）。
 *
 * 为什么需要它：媒体库动辄上千条，`ForEach` 会在首帧把**所有**条目的组件全部创建出来，
 * 电视上直接表现为「进媒体库要等好几秒 + 内存飙升 + 首次滚动卡顿」。
 * `LazyForEach` 只创建可视区 + `cachedCount` 窗口内的条目，滚动时增量创建/回收。
 *
 * 使用约定（与本类实现绑定）：
 * - 整体替换（切分类 / 刷新 / 换排序）：`reload(newItems)`；
 * - 分页追加：`append(moreItems)`（逐条 onDataAdd，避免整表重建导致焦点与滚动位置丢失）；
 * - 数据源实例必须挂在 `@State` 上，否则视图不会刷新。
 */
export class MediaItemDataSource implements IDataSource {
  private items: MediaItem[] = [];
  private listeners: DataChangeListener[] = [];

  constructor(items: MediaItem[] = []) {
    this.items = items;
  }

  /** 数据源当前长度 */
  totalCount(): number {
    return this.items.length;
  }

  /** 按索引取数据（LazyForEach 只对可视区调用） */
  getData(index: number): MediaItem {
    return this.items[index];
  }

  /** 注册监听（框架调用） */
  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  /** 注销监听（框架调用） */
  unregisterDataChangeListener(listener: DataChangeListener): void {
    const pos: number = this.listeners.indexOf(listener);
    if (pos >= 0) {
      this.listeners.splice(pos, 1);
    }
  }

  /** 整体替换数据 */
  reload(items: MediaItem[]): void {
    this.items = items;
    this.listeners.forEach((listener: DataChangeListener) => {
      listener.onDataReloaded();
    });
  }

  /** 追加一页数据（逐条通知，保留已创建条目的状态） */
  append(more: MediaItem[]): void {
    const start: number = this.items.length;
    this.items = this.items.concat(more);
    this.listeners.forEach((listener: DataChangeListener) => {
      for (let i = 0; i < more.length; i++) {
        listener.onDataAdd(start + i);
      }
    });
  }

  /** 只读快照（按索引取数据用） */
  snapshot(): MediaItem[] {
    return this.items;
  }
}
