import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JsonUtil } from '../common/JsonUtil';
import { TvMode } from '../common/TvMode';

export type AdminConfigFieldType = 'text' | 'number' | 'toggle';
export type AdminConfigValue = string | number | boolean;

export class AdminConfigField {
  key: string = '';
  label: string = '';
  description: string = '';
  type: AdminConfigFieldType = 'text';

  constructor(key: string, label: string, type: AdminConfigFieldType,
    description: string = '') {
    this.key = key;
    this.label = label;
    this.type = type;
    this.description = description;
  }
}

/**
 * Generic editor for a small, explicitly allow-listed subset of server config.
 * The page owns the complete JSON draft; this component never renders unknown fields.
 */
@Component
export struct AdminConfigEditor {

  @State private focusedRing: boolean = false;
  @Prop draft: ESObject | null = null;
  @Prop fields: AdminConfigField[] = [];
  @Prop saving: boolean = false;
  @Prop message: string = '';
  @Prop messageError: boolean = false;
  onChange: (key: string, value: AdminConfigValue) => void = (_key: string, _value: AdminConfigValue) => {};
  onSave: () => void = () => {};

  private colors(): ThemeColors {
    return AppViewModel.getInstance().colors();
  }

  private textValue(key: string): string {
    return JsonUtil.getString(this.draft, key, '');
  }

  private numberValue(key: string): number {
    return JsonUtil.getNumber(this.draft, key, 0);
  }

  private booleanValue(key: string): boolean {
    return JsonUtil.getBoolean(this.draft, key, false);
  }

  @Builder
  FieldRow(field: AdminConfigField) {
    Column({ space: 6 }) {
      Row() {
        Column({ space: 2 }) {
          Text(field.label)
            .fontSize(ThemeConstants.BODY_MEDIUM)
            .fontColor(this.colors().textPrimary)
          if (field.description.length > 0) {
            Text(field.description)
              .fontSize(ThemeConstants.LABEL_SMALL)
              .fontColor(this.colors().textSecondary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (field.type === 'toggle') {
          Toggle({ type: ToggleType.Switch, isOn: this.booleanValue(field.key) })
            .selectedColor(this.colors().brandPrimary)
            .enabled(!this.saving)
            // 焦点由整行承担：Toggle 处理不了遥控器确定键
            .focusable(false)
            .onChange((value: boolean) => {
              this.onChange(field.key, value);
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .focusable(field.type === 'toggle' && !this.saving)
      .stateStyles({
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusedRing ? TvMode.focusRingWidth() : 0,
        color: this.focusedRing ? this.colors().brandPrimary : Color.Transparent,
        radius: 8
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
      .onKeyEvent((event: KeyEvent) => {
        if (field.type !== 'toggle') {
          return;
        }
        if (TvMode.handleConfirmKey(event, () => {
          if (!this.saving) {
            this.onChange(field.key, !this.booleanValue(field.key));
          }
        })) {
          event.stopPropagation();
        }
      })

      if (field.type === 'text') {
        TextInput({ text: this.textValue(field.key), placeholder: field.label })
          .width('100%')
          .enabled(!this.saving)
          .fontColor(this.colors().textPrimary)
          .backgroundColor(this.colors().surfacePressed)
          .onChange((value: string) => {
            this.onChange(field.key, value);
          })
      } else if (field.type === 'number') {
        TextInput({ text: `${this.numberValue(field.key)}`, placeholder: field.label })
          .width('100%')
          .enabled(!this.saving)
          .type(InputType.Number)
          .fontColor(this.colors().textPrimary)
          .backgroundColor(this.colors().surfacePressed)
          .onChange((value: string) => {
            const parsed: number = Number(value);
            if (!Number.isNaN(parsed)) {
              this.onChange(field.key, parsed);
            }
          })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  build() {
    Column({ space: 8 }) {
      Column() {
        ForEach(this.fields, (field: AdminConfigField) => {
          this.FieldRow(field)
        }, (field: AdminConfigField) => field.key)

        Button() {
          Row({ space: 8 }) {
            if (this.saving) {
              LoadingProgress()
                .width(18)
                .height(18)
                .color(this.colors().onBrand)
            }
            Text(this.saving ? '保存中...' : '保存')
              .fontSize(ThemeConstants.BODY_MEDIUM)
              .fontColor(this.colors().onBrand)
          }
        }
        .width('100%')
        .height(42)
        .margin({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(this.saving ? this.colors().textSecondary : this.colors().brandPrimary)
        .enabled(!this.saving)
        .focusable(true)
        .stateStyles({
          // 焦点环只在**真正聚焦**时画：无条件描边会让电视上每个控件都常挂一圈框
      })
      // 焦点环显式驱动（stateStyles.focused 本平台只加不清，脚本批量转换）
      .border({
        width: this.focusedRing ? TvMode.focusRingWidth() : 0,
        color: this.focusedRing ? this.colors().textPrimary : Color.Transparent,
        radius: 8
      })
      .onFocus(() => {
        this.focusedRing = true;
      })
      .onBlur(() => {
        this.focusedRing = false;
      })
        .onClick(() => {
          this.onSave();
        })
        .onKeyEvent((event: KeyEvent) => {
          if (TvMode.handleConfirmKey(event, () => {
            if (!this.saving) {
              this.onSave();
            }
          })) {
            event.stopPropagation();
          }
        })
      }
      .width('100%')
      .backgroundColor(this.colors().cardBackground)
      .borderRadius(12)
      .clip(true)

      if (this.message.length > 0) {
        Text(this.message)
          .fontSize(ThemeConstants.LABEL_SMALL)
          .fontColor(this.messageError ? this.colors().error : this.colors().success)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 8 })
      }
    }
    .width('100%')
  }
}
