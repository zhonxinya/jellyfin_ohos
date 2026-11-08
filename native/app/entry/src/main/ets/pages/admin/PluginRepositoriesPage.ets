import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../../plugins/JellyfinNative';
import { JsonUtil } from '../../common/JsonUtil';
import { UiState } from '../../common/UiState';
import { ThemeColors, ThemeConstants } from '../../common/ThemeConstants';
import { AppViewModel } from '../../viewmodel/AppViewModel';
import { PageHeader } from '../../components/PageHeader';
import { SectionCard } from '../../components/SectionCard';
import { SettingCell } from '../../components/SettingCell';
import { LoadingState } from '../../components/LoadingState';
import { EmptyState } from '../../components/EmptyState';
import { PrimaryButton } from '../../components/PrimaryButton';
import { SecondaryButton } from '../../components/SecondaryButton';
import { ChipButton } from '../../components/ChipButton';
import { TvMode } from '../../common/TvMode';

/**
 * 一个插件仓库（`RepositoryInfo`：Name / Url / Enabled）。
 *
 * `@Observed` 是电视端开关能连续切换的前提：ForEach 用 url 做 key（避免重建行丢焦点），
 * 但 key 相同的 item 不会重跑构建函数，普通参数会一直停在首次构建的值。
 */
@Observed
class RepoEntry {
  name: string = '';
  url: string = '';
  enabled: boolean = false;

  constructor(name: string, url: string, enabled: boolean) {
    this.name = name;
    this.url = url;
    this.enabled = enabled;
  }
}

/**
 * 仓库行：开关状态挂在 `@Observed` 的 `RepoEntry` 上，靠 `@ObjectLink` 刷新。
 *
 * 为什么不让页面直接把 `repo.enabled` 当参数传进 SettingCell：ForEach 的 key 不变时
 * item 内容不重建，`@Prop` 不会更新 —— 实测连按两次确定键，第二次仍用旧的 `toggleOn`
 * 算出 `false` 再设一遍，开关永远关不掉。`@ObjectLink` 只重绘这一行，焦点不丢。
 */
@Component
struct RepoRow {
  @ObjectLink repo: RepoEntry;
  index: number = 0;
  onChanged: () => void = () => {};

  build() {
    SettingCell({
      title: this.repo.name,
      subtitle: this.repo.url,
      showToggle: true,
      toggleOn: this.repo.enabled,
      controlId: `repo-row-${this.index}`,
      onToggle: (value: boolean) => {
        this.repo.enabled = value;
        this.onChanged();
      }
    })
  }
}

/**
 * 设置 → 控制台 → 插件 → 插件仓库。
 *
 * 对应服务端 `PackageController` 的两个端点：
 * - `GET  /Repositories` 读当前仓库列表；
 * - `POST /Repositories` **整体替换**列表（`PluginRepositories` 是 `ServerConfiguration` 的字段，
 *   这个端点直接把它换掉并保存）。
 *
 * 为什么需要这一页：应用里能装插件，但**只能从已经配好的仓库里装** ——
 * 想加第三方仓库（很多插件不在官方仓库里）原本必须去 Web 控制台。
 *
 * 两个刻意的设计：
 * - 新增仓库默认**不启用**：URL 填错时服务端不会立刻去拉目录、也不会刷一屏错误日志，
 *   用户确认无误后再打开开关；
 * - 保存是整体替换，所以按"整份列表"提交（与服务端语义一致），删除就是把条目从列表里去掉。
 */
@Entry
@Component
struct PluginRepositoriesPage {
  @State private status: string = UiState.LOADING;
  @State private errorMsg: string = '';
  @State private actionMessage: string = '';
  @State private actionOk: boolean = false;
  @State private saving: boolean = false;
  @State private repos: RepoEntry[] = [];
  /** 保存时的底本：用来判断有没有改动、以及"恢复"回到哪一份 */
  private original: string = '';
  @State private newName: string = '';
  @State private newUrl: string = '';

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  aboutToAppear(): void {
    this.load();
  }

  private payload(): string {
    const out: Object[] = [];
    for (let i = 0; i < this.repos.length; i++) {
      out.push({
        'Name': this.repos[i].name,
        'Url': this.repos[i].url,
        'Enabled': this.repos[i].enabled
      } as ESObject);
    }
    return JSON.stringify(out);
  }

  private isDirty(): boolean {
    return this.payload() !== this.original;
  }

  private async load(): Promise<void> {
    this.status = UiState.LOADING;
    this.errorMsg = '';
    const result: NativeResult = JellyfinNative.parseResult(
      await JellyfinNative.adminGenericGet('/Repositories'));
    if (!result.ok) {
      this.status = UiState.ERROR;
      this.errorMsg = result.message.length > 0 ? result.message : '读取插件仓库失败';
      return;
    }
    const items: Object[] = Array.isArray(result.data) ? result.data as Object[] : [];
    const parsed: RepoEntry[] = [];
    for (let i = 0; i < items.length; i++) {
      const src: ESObject = items[i] as ESObject;
      const url: string = JsonUtil.getString(src, 'Url', '');
      if (url.length === 0) {
        continue;
      }
      parsed.push(new RepoEntry(
        JsonUtil.getString(src, 'Name', url),
        url,
        JsonUtil.getBoolean(src, 'Enabled', false)));
    }
    this.repos = parsed;
    // 底本用**重新序列化**的结果：服务端可能省略 Enabled 之类的默认字段，
    // 直接比原始字符串会把"没改"误判成"改过"
    this.original = this.payload();
    this.newName = '';
    this.newUrl = '';
    this.actionMessage = '';
    this.status = parsed.length === 0 ? UiState.EMPTY : UiState.SUCCESS;
  }

  private addRepo(): void {
    const name: string = this.newName.trim();
    const url: string = this.newUrl.trim();
    if (name.length === 0) {
      this.actionOk = false;
      this.actionMessage = '请填写仓库名称';
      return;
    }
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      this.actionOk = false;
      this.actionMessage = '仓库地址要以 http:// 或 https:// 开头';
      return;
    }
    for (let i = 0; i < this.repos.length; i++) {
      if (this.repos[i].url === url) {
        this.actionOk = false;
        this.actionMessage = '这个地址已经在列表里了';
        return;
      }
    }
    // 新加的仓库默认不启用：地址填错也不会让服务端立刻去拉目录
    this.repos = this.repos.concat([new RepoEntry(name, url, false)]);
    this.newName = '';
    this.newUrl = '';
    this.actionOk = true;
    this.actionMessage = `已加入列表（未启用）：${name}，记得点保存`;
  }

  private removeRepo(index: number): void {
    const next: RepoEntry[] = [];
    for (let i = 0; i < this.repos.length; i++) {
      if (i !== index) {
        next.push(this.repos[i]);
      }
    }
    this.repos = next;
    this.actionMessage = '';
    if (next.length === 0) {
      this.status = UiState.SUCCESS;
    }
  }

  /**
   * 行内开关已经就地改好了（`@ObjectLink` 负责那一行重绘），这里只做页面级收尾：
   * 换一次数组引用让页面重算 `isDirty()` 与保存按钮可用态 —— 这些表达式在页面 build 里，
   * 不认子对象的字段变化。key 不变，行不会重建，遥控器焦点保留。
   */
  private markRepoChanged(): void {
    this.repos = this.repos.slice();
    this.actionMessage = '';
  }

  private async save(): Promise<void> {
    if (this.saving || !this.isDirty()) {
      return;
    }
    this.saving = true;
    this.actionMessage = '';
    const result: NativeResult = JellyfinNative.parseResult(
      await JellyfinNative.adminGenericPost('/Repositories', this.payload()));
    this.saving = false;
    if (!result.ok) {
      this.actionOk = false;
      this.actionMessage = result.message.length > 0 ? result.message : '保存失败';
      return;
    }
    this.actionOk = true;
    this.actionMessage = '仓库列表已保存';
    this.load();
  }

  build() {
    Column() {
      PageHeader({
        title: '插件仓库',
        onBack: () => {
          router.back();
        }
      })

      if (this.status === UiState.SUCCESS || this.status === UiState.EMPTY) {
        Column({ space: 2 }) {
          Text('插件从这些仓库里获取；启用后服务端会定期拉取它的插件目录')
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontColor(this.colors().textPrimary)
          if (this.actionMessage.length > 0) {
            Text(this.actionMessage)
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.actionOk ? this.colors().success : this.colors().error)
              .maxLines(3)
          } else {
            Text(this.isDirty() ? '有未保存的修改' : '与服务器一致')
              .fontSize(ThemeConstants.META_SMALL)
              .fontColor(this.isDirty() ? this.colors().warning : this.colors().textSecondary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING, bottom: 6 })
      }

      if (this.status === UiState.LOADING || this.status === UiState.REFRESHING) {
        LoadingState()
      } else if (this.status === UiState.ERROR) {
        EmptyState({
          message: this.errorMsg.length > 0 ? this.errorMsg : '加载失败',
          actionLabel: '重试',
          onAction: () => {
            this.load();
          }
        })
      } else {
        Scroll() {
          Column() {
            SectionCard({ title: `已配置的仓库（${this.repos.length}）`,
              icon: $r('sys.symbol.puzzle'), showHeaderIcon: true }) {
              Column() {
                if (this.repos.length === 0) {
                  Text('还没有配置任何仓库。下面添加一个（例如官方仓库）后再去「插件」页安装。')
                    .fontSize(ThemeConstants.META_SMALL)
                    .fontColor(this.colors().textSecondary)
                    .width('100%')
                    .padding(ThemeConstants.PAGE_PADDING)
                }
                ForEach(this.repos, (repo: RepoEntry, index: number) => {
                  Column() {
                    // 整行开关交给 SettingCell：电视焦点由内部的透明标签按钮焦点层承担
                    // （`Button({type}){子节点}` 与可聚焦容器在本平台进不了焦点树）
                    RepoRow({
                      repo: repo,
                      index: index,
                      onChanged: () => {
                        this.markRepoChanged();
                      }
                    })
                    Row({ space: 8 }) {
                      ChipButton({
                        label: '删除',
                        tone: 'danger',
                        controlId: `repo-delete-${index}`,
                        onTap: () => {
                          this.removeRepo(index);
                        }
                      })
                      Blank()
                    }
                    .width('100%')
                    .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING,
                      bottom: 10 })
                    if (index < this.repos.length - 1) {
                      Divider().color(this.colors().divider).strokeWidth(0.5)
                    }
                  }
                  .width('100%')
                // key 只用 url：开关状态变化时不能重建行，否则焦点层被销毁、遥控器焦点掉进输入框
                }, (repo: RepoEntry) => repo.url)
              }
              .width('100%')
            }

            SectionCard({ title: '添加仓库', icon: $r('sys.symbol.plus_circle'),
              showHeaderIcon: true }) {
              Column({ space: 10 }) {
                TextInput({ text: this.newName, placeholder: '仓库名称（随便起，例如 我的插件仓库）' })
                  .id('repo-add-name')
                  .width('100%')
                  .onChange((value: string) => {
                    this.newName = value;
                  })
                  // 输入框会吞掉方向键，不显式改道，遥控器进了输入框就出不来
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                      '', 'repo-add-url', false)) {
                      event.stopPropagation();
                    }
                  })
                TextInput({ text: this.newUrl,
                  placeholder: '仓库地址（https://…/manifest.json）' })
                  .id('repo-add-url')
                  .width('100%')
                  .onChange((value: string) => {
                    this.newUrl = value;
                  })
                  // DOWN 去向是按钮 → nextIsButton=true（见 TvMode.handleInputVerticalNav）
                  .onKeyEvent((event: KeyEvent) => {
                    if (TvMode.handleInputVerticalNav(this.getUIContext(), event,
                      'repo-add-name', 'repos-add', true)) {
                      event.stopPropagation();
                    }
                  })
                Row({ space: 8 }) {
                  SecondaryButton({
                    label: '加入列表', fullWidth: false,
                    controlId: 'repos-add',
                    onTap: () => {
                      this.addRepo();
                    }
                  }).layoutWeight(1)
                  PrimaryButton({
                    label: '保存', fullWidth: false, busy: this.saving || !this.isDirty(),
                    controlId: 'repos-save',
                    onTap: () => {
                      this.save();
                    }
                  }).layoutWeight(1)
                }
                .width('100%')
                Text('新加的仓库默认**不启用**，确认地址没问题后再打开开关；')
                  .fontSize(ThemeConstants.META_SMALL)
                  .fontColor(this.colors().textTertiary)
                  .width('100%')
              }
              .width('100%')
              .padding(ThemeConstants.PAGE_PADDING)
            }

            Row({ space: 8 }) {
              SecondaryButton({
                label: '恢复', fullWidth: false, busy: this.saving || !this.isDirty(),
                controlId: 'repos-reset',
                onTap: () => {
                  this.load();
                }
              }).layoutWeight(1)
            }
            .width('100%')
            .padding({ left: ThemeConstants.PAGE_PADDING, right: ThemeConstants.PAGE_PADDING })

            Blank().height(24)
          }
          .width('100%')
          .constraintSize({ maxWidth: ThemeConstants.SETTINGS_MAX_WIDTH })
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
  }
}
