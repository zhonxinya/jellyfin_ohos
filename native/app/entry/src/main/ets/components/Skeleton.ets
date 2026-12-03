import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';

/**
 * 骨架屏（Skeleton）——首屏加载时先画出**与真实内容同尺寸的占位块**，
 * 而不是居中转圈。
 *
 * 为什么值得做：转圈加载是"一片空白 + 一个圈"，内容到位时布局整体跳动；
 * 骨架屏提前占好位，内容到达后几乎不跳，用户也能一眼看出"这里将会是什么"。
 *
 * 性能约定：
 * - 单个骨架块只是一块纯色圆角矩形，无图片、无嵌套绘制；
 * - 呼吸效果是 **opacity 动画**（合成器层），组件销毁即停止，不使用定时器。
 */
/**
 * 单个骨架块：纯色圆角矩形 + opacity 呼吸。
 *
 * 刻意写成**模块级 @Builder 而不是 @Component**：货架里几十个块逐个 new 一个组件不划算，
 * 呼吸状态也由父级统一驱动（所有块本来就同起同落）。
 */
@Builder
function skeletonBlock(boxWidth: Length, boxHeight: Length, radius: number, lifted: boolean,
                       fill: ResourceColor) {
  Column()
    .width(boxWidth)
    .height(boxHeight)
    .borderRadius(radius)
    .backgroundColor(fill)
    .opacity(lifted ? 0.95 : 0.55)
    .animation({
      duration: 800,
      curve: Curve.EaseInOut,
      iterations: -1,
      playMode: PlayMode.Alternate
    })
}

/**
 * 横向货架骨架 —— 首页「继续观看 / 接下来 / 最新添加 / 我的媒体」加载时用。
 * 占位块尺寸与真实卡片一致（默认海报，传入媒体库瓦片尺寸即可复用）。
 */
@Component
export struct ShelfSkeleton {
  /** 占位块个数 */
  @Prop count: number = 5;
  @Prop tileWidth: number = ThemeConstants.RAIL_POSTER_WIDTH;
  @Prop tileHeight: number = ThemeConstants.RAIL_POSTER_HEIGHT;
  /** appear 后翻转一次，驱动所有占位块的呼吸动画（同起同落） */
  @State private lifted: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.lifted = true;
  }

  private indices(): number[] {
    const list: number[] = [];
    for (let i: number = 0; i < this.count; i++) {
      list.push(i);
    }
    return list;
  }

  build() {
    Row({ space: ThemeConstants.GRID_COLUMN_GAP }) {
      ForEach(this.indices(), (i: number) => {
        Column({ space: 8 }) {
          skeletonBlock(this.tileWidth, this.tileHeight, ThemeConstants.POSTER_RADIUS,
            this.lifted, this.colors().surfacePressed)
          // 标题占位：与真实卡片的两行文案区对齐，避免内容到位时整体下移
          Column()
            .width(this.tileWidth)
            .height(12)
            .borderRadius(4)
            .backgroundColor(this.colors().surfacePressed)
            .opacity(0.55)
        }
      }, (i: number) => `sk${i}`)
    }
    .width('100%')
    .height('100%')
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 首页推荐横幅骨架 —— 替代「一大块纯色 + 居中转圈」。
 *
 * 为什么单独一个：横幅是整屏最显眼的一块，转圈态看起来像"页面破了个洞"，
 * 而真实横幅到位时高度一致、内容突现（v1001080 TCL 走查结论）。
 * 占位块与真实横幅**同高同宽**，内容到达时布局零跳动。
 */
@Component
export struct HeroSkeleton {
  @Prop bannerHeight: number = 260;
  @State private lifted: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.lifted = true;
  }

  build() {
    Column() {
      skeletonBlock('100%', this.bannerHeight, 0, this.lifted, this.colors().surfacePressed)
    }
    .width('100%')
    .height(this.bannerHeight)
  }
}

/**
 * 网格骨架 —— 媒体库列表页首屏加载时用（替代整页转圈）。
 * 列数与 MediaCollectionView 的默认栅格一致。
 */
@Component
export struct GridSkeleton {
  /** 列数 */
  @Prop columns: number = 3;
  /** 占位块个数 */
  @Prop count: number = 9;
  @Prop tileWidth: number = ThemeConstants.COVER_TILE_WIDTH;
  @Prop tileHeight: number = ThemeConstants.COVER_TILE_HEIGHT;
  /** appear 后翻转一次，驱动所有占位块的呼吸动画（同起同落） */
  @State private lifted: boolean = false;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.lifted = true;
  }

  private indices(): number[] {
    const list: number[] = [];
    for (let i: number = 0; i < this.count; i++) {
      list.push(i);
    }
    return list;
  }

  private columnsTemplate(): string {
    let template: string = '';
    for (let i: number = 0; i < this.columns; i++) {
      template = i === 0 ? '1fr' : `${template} 1fr`;
    }
    return template;
  }

  build() {
    Grid() {
      ForEach(this.indices(), (i: number) => {
        GridItem() {
          skeletonBlock(this.tileWidth, this.tileHeight, ThemeConstants.POSTER_RADIUS,
            this.lifted, this.colors().surfacePressed)
        }
      }, (i: number) => `gsk${i}`)
    }
    .columnsTemplate(this.columnsTemplate())
    .columnsGap(ThemeConstants.GRID_COLUMN_GAP)
    .rowsGap(ThemeConstants.GRID_ROW_GAP)
    .width('100%')
    .layoutWeight(1)
    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })
  }
}
