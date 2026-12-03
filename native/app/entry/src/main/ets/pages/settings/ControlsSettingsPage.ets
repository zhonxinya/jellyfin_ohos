import router from '@ohos.router';
import { JellyfinNative, NativeResult } from '../../plugins/JellyfinNative';
import { SessionStore } from '../../services/SessionStore';
import { AppViewModel } from '../../viewmodel/AppViewModel';
import { ThemeColors, ThemeConstants } from '../../common/ThemeConstants';
import { PageHeader } from '../../components/PageHeader';
import { SettingCell } from '../../components/SettingCell';
import { PrimaryButton } from '../../components/PrimaryButton';
import { JsonUtil } from '../../common/JsonUtil';

/**
 * 操控设置页，对齐 Flutter ControlsSettingsPage：
 * 启用游戏手柄 + 启用平滑滚动，本地偏好，显式保存按钮。
 */
@Entry
@Component
export struct ControlsSettingsPage {

  @State private gamepad: boolean = false;
  @State private smoothScroll: boolean = true;
  @State private loading: boolean = true;
  @State private saving: boolean = false;
  @State private message: string = '';
  @State private messageError: boolean = false;

  aboutToAppear(): void {
    this.load();
  }

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private load(): void {
    this.loading = true;
    const raw: string = JellyfinNative.getPreferences();
    const result: NativeResult = JellyfinNative.parseResult(raw);
    this.gamepad = false;
    this.smoothScroll = true;
    if (result.ok && result.data !== null) {
      const prefs: ESObject = result.data as ESObject;
      this.gamepad = JsonUtil.getBoolean(prefs, 'gamepadEnabled', false);
      this.smoothScroll = JsonUtil.getBoolean(prefs, 'smoothScrollEnabled', true);
    }
    this.loading = false;
  }

  private save(): void {
    if (this.saving) {
      return;
    }
    this.saving = true;
    this.message = '';
    JellyfinNative.setPreference('gamepadEnabled', JSON.stringify(this.gamepad));
    JellyfinNative.setPreference('smoothScrollEnabled', JSON.stringify(this.smoothScroll));
    SessionStore.saveSession(JellyfinNative.getSession());
    this.saving = false;
    this.message = '\u8bbe\u7f6e\u5df2\u4fdd\u5b58';
    this.messageError = false;
  }

  build() {
    Column() {
      PageHeader({
        title: '\u64cd\u63a7',
        onBack: () => {
          router.back();
        }
      })

      if (this.loading) {
        LoadingProgress()
          .width(40)
          .height(40)
          .color(this.colors().brandPrimary)
          .margin({ top: 120 })
      } else {
        Scroll() {
          Column() {
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.gamecontroller'))
                  .fontSize(ThemeConstants.ICON_MEDIUM)
                  .fontColor([this.colors().brandPrimary])
                Text('\u64cd\u63a7')
                  .fontSize(ThemeConstants.TITLE_SMALL)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.colors().textPrimary)
              }
              .width('100%')
              .padding({ left: 16, right: 16, top: 12, bottom: 4 })

              ControlsSwitchRow({
                iconRes: $r('sys.symbol.gamecontroller'),
                title: '\u542f\u7528\u6e38\u620f\u624b\u67c4',
                subtitle: '\u76d1\u542c\u6765\u81ea\u4efb\u4f55\u8fde\u63a5\u7684\u63a7\u5236\u5668\u7684\u8f93\u5165\n\u6539\u52a8\u5c06\u5728\u624b\u52a8\u91cd\u542f\u5ba2\u6237\u7aef\u540e\u751f\u6548',
                isOn: this.gamepad,
                onChange: (v: boolean) => {
                  this.gamepad = v;
                }
              })
              Divider().color(this.colors().divider).strokeWidth(1)
              ControlsSwitchRow({
                iconRes: $r('sys.symbol.swipe'),
                title: '\u542f\u7528\u5e73\u6ed1\u6eda\u52a8',
                subtitle: '\u5728\u5a92\u4f53\u5217\u8868\u4e2d\u4f7f\u7528\u5e73\u6ed1\u6eda\u52a8\u6548\u679c',
                isOn: this.smoothScroll,
                onChange: (v: boolean) => {
                  this.smoothScroll = v;
                }
              })

              // 自定义子节点的 Button 在本平台进不了焦点树，主操作统一走 PrimaryButton
              PrimaryButton({
                label: this.saving ? '保存中...' : '保存',
                busy: this.saving,
                controlId: 'controls-save',
                onTap: () => {
                  this.save();
                }
              })
              .margin({ top: 12 })
              .padding({ left: 16, right: 16 })

              if (this.message.length > 0) {
                Text(this.message)
                  .fontSize(ThemeConstants.LABEL_SMALL)
                  .fontColor(this.messageError ? this.colors().error : this.colors().success)
                  .margin({ top: 12 })
              }
            }
            .width('100%')
            .padding({ bottom: 12 })
            .backgroundColor(this.colors().cardBackground)
            .borderRadius(12)
            .clip(true)
            .margin({ left: 16, right: 16, top: 8, bottom: 8 })
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .constraintSize({ maxWidth: ThemeConstants.SETTINGS_MAX_WIDTH })
          .padding({ bottom: 32 })
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.colors().pageBackground)
  }
}

/**
 * 开关行（图标 + 标题 + 副标题 + 尾部开关）。
 *
 * 必须是 `@Component` 而不是 `@Builder`：本平台 `@Builder` 的参数按值传入、只在首次
 * 构建时求值，父级改了 `gamepad`/`smoothScroll` 后开关图形不刷新 —— 实测连按两次
 * 确定键，状态改了两轮、开关仍停在初始图形。`@Prop` 随父级重渲染同步，`SettingCell`
 * 再按当前值重画开关。
 */
@Component
struct ControlsSwitchRow {
  iconRes: Resource = $r('sys.symbol.gamecontroller');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  onChange: (value: boolean) => void = () => {};

  build() {
    SettingCell({
      title: this.title,
      subtitle: this.subtitle,
      icon: this.iconRes,
      showIcon: true,
      showToggle: true,
      toggleOn: this.isOn,
      controlId: `controls-${this.title}`,
      onToggle: (value: boolean) => {
        this.onChange(value);
      }
    })
  }
}
