import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { TvMode } from '../common/TvMode';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { AppIconButton } from './AppIconButton';

/**
 * 每个顶栏实例一个唯一 id。
 *
 * 压栈页面会同时存在多个顶栏（下层页面仍挂在组件树上），若返回按钮都用同一个 id，
 * `requestFocus` 可能落到下层页面的按钮上；用序号保证当前页请求的节点唯一。
 */
let headerIdSeq: number = 0;
function nextHeaderId(): string {
  headerIdSeq++;
  return `page-header-back-${headerIdSeq}`;
}

/**
 * 页面顶栏（兼容壳）—— 内部实现已换成 mybooks_ohos 的 `HarmonyTopBar` / `AppTopBar` 规格。
 *
 * 规格：高度 **56vp**（原 64vp）；底色 `card_background`，与页面底色 `page_background` 形成层次；
 * 标题 20fp / Medium / `text_primary`，左侧留白 16vp（有返回按钮时为 4vp，由 40vp 圆形按钮补足）；
 * 右侧插槽 `action`；底部一条 0.5vp `divider`；返回按钮为 40vp ghost 圆形按钮（18fp 图标）。
 *
 * 说明：保留 `title` / `showBack` / `onBack` 原 API，因此所有既有调用点无需改动即切换到新规格。
 * `transparent` 用于需要叠在图片上的场景（不画底色与分隔线）。
 *
 * @deprecated 新代码建议直接用 `PageScaffold` + `AppTopBar`（可承载 `action` 插槽）。
 */
@Component
export struct PageHeader {
  @Prop title: ResourceStr = '';
  @Prop showBack: boolean = true;
  /** 叠在图片上时使用：不画底色与底部分隔线 */
  @Prop transparent: boolean = false;
  /**
   * 电视上进入页面时把焦点放到返回按钮（默认开）。
   *
   * 压栈页面（设置/管理/关于…）的内容大多是普通 Text/Row，没有可聚焦控件；
   * 不主动给一个焦点起点，遥控器在本页会完全失灵（方向键与确定键都无响应）。
   * 页面若有更合适的初始焦点（播放页的播放键、列表页的第一张卡片），
   * 会在数据到位后另行 requestFocus，后到的焦点覆盖这里的返回按钮。
   */
  @Prop autoFocusBack: boolean = true;
  /**
   * 稳定的返回按钮 id（可选）。
   *
   * 默认 backId 用模块级自增序号，页面外拿不到具体值；网格首行卡片 UP 逃逸
   * （MediaCollectionView.escapeUpTargetId）需要一个**可预测的 id**，页面传本属性覆盖。
   */
  @Prop backControlId: string = '';
  private backId: string = nextHeaderId();
  onBack: () => void = () => {};
  @BuilderParam action: () => void = this.defaultAction;
  /**
   * 挖孔（刘海/胶囊）要避让的高度（vp，由外壳写入 `AppStorage`）—— 见 `AppTopBar` 同名字段说明。
   *
   * 本组件被近 40 个压栈页面共用，一处内缩即覆盖它们全部（外壳是整屏沉浸式，
   * 压栈页面同样顶到屏幕最上边）。外壳不在栈上（例如登录页）或无挖孔时为 0。
   */
  @StorageProp('shellTopInsetVp') topInsetVp: number = 0;

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  @Builder
  defaultAction(): void {
  }

  build() {
    Column() {
      Row() {
        if (this.showBack) {
          AppIconButton({
            icon: $r('sys.symbol.chevron_left'),
            variant: 'ghost',
            iconSize: 18,
            controlId: this.backControlId.length > 0 ? this.backControlId : this.backId,
            onTap: () => {
              this.onBack();
            }
          })
        }
        Text(this.title)
          .fontSize(ThemeConstants.TITLE_LARGE)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.colors().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .margin({ left: this.showBack ? 4 : ThemeConstants.PAGE_PADDING })
        this.action()
      }
      .width('100%')
      .height(ThemeConstants.TOP_BAR_HEIGHT)
      // 左侧留白：无返回按钮时按页面内边距对齐；有返回按钮时按钮自己补足（手机 0）。
      // 电视上必须留一点安全边距 —— 返回按钮会整好顶在屏幕最左边，
      // 焦点环贴在屏幕边缘（TCL 实测观感像被裁掉），且与下方内容的 32vp 内边距不对齐。
      .padding({
        left: this.showBack ? (TvMode.isTv() ? TvMode.sz(12) : 0) : ThemeConstants.PAGE_PADDING,
        right: ThemeConstants.PAGE_PADDING
      })
      .alignItems(VerticalAlign.Center)

      if (!this.transparent) {
        Divider()
          .color(this.colors().divider)
          .strokeWidth(0.5)
      }
    }
    .width('100%')
    // 挖孔避让（透明顶栏压在图片上时不加，否则会在图上留一条色带）
    .padding({ top: this.transparent ? 0 : this.topInsetVp })
    .backgroundColor(this.transparent ? Color.Transparent : this.colors().cardBackground)
    .onAppear(() => {
      if (this.autoFocusBack && this.showBack) {
        // 带重试：返回按钮在 onAppear 这一刻可能还没登记进焦点树，
        // 一次性申请会静默落空 —— 表现就是"进入设置类页面后遥控器完全没反应"
        // v1001051：全局通道（focusControl，无 activate）。压栈页加载后的第一个焦点
        // 操作不走 activate —— activate 的批量副作用在排查期间干扰过多个实验
        // （真正的夺焦源是 JellyfinImage 分支重建，见该文件 build 注释），
        // v1001025 时代全局通道在压栈页（DetailPage）上工作正常。
        // v1001075：改用 **UIContext 通道 + 多轮申请**。
        // 原先走全局通道（focusControl）在本平台恒 MISS —— 日志里每个压栈页都是
        // `probeRetry page-header-back-N -> MISS`，结果"进页后遥控器完全没反应"。
        // UIContext 通道（activate + request）是工程里唯一被验证能落上的通道，
        // 且首帧节点可能还没登记，因此补两轮。
        const backId: string = this.backControlId.length > 0 ? this.backControlId : this.backId;
        TvMode.requestFocus(this.getUIContext(), backId);
        setTimeout(() => {
          TvMode.requestFocus(this.getUIContext(), backId);
        }, 160);
        setTimeout(() => {
          TvMode.requestFocus(this.getUIContext(), backId);
        }, 340);
      }
    })
  }
}
