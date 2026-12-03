import { ThemeColors, ThemeConstants } from '../common/ThemeConstants';
import { AppViewModel } from '../viewmodel/AppViewModel';
import { JsonUtil } from '../common/JsonUtil';
import { SettingCell } from './SettingCell';
import { PrimaryButton } from './PrimaryButton';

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
    if (field.type === 'toggle') {
      // 行容器本平台不进焦点树，开关行交给 SettingCell（内部是透明标签按钮焦点层）
      SettingCell({
        title: field.label,
        subtitle: field.description,
        showToggle: true,
        toggleOn: this.booleanValue(field.key),
        controlId: `admin-cfg-${field.key}`,
        onToggle: (value: boolean) => {
          if (!this.saving) {
            this.onChange(field.key, value);
          }
        }
      })
    } else {
      Column({ space: 6 }) {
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

        if (field.type === 'text') {
          TextInput({ text: this.textValue(field.key), placeholder: field.label })
            .width('100%')
            .enabled(!this.saving)
            .fontColor(this.colors().textPrimary)
            .backgroundColor(this.colors().surfacePressed)
            .onChange((value: string) => {
              this.onChange(field.key, value);
            })
        } else {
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
  }

  build() {
    Column({ space: 8 }) {
      Column() {
        ForEach(this.fields, (field: AdminConfigField) => {
          this.FieldRow(field)
        }, (field: AdminConfigField) => field.key)

        // 自定义子节点的 Button 在本平台进不了焦点树，主操作统一走 PrimaryButton
        PrimaryButton({
          label: this.saving ? '保存中...' : '保存',
          fullWidth: false,
          busy: this.saving,
          controlId: 'admin-cfg-save',
          onTap: () => {
            this.onSave();
          }
        })
        .width('100%')
        .margin({ left: 16, right: 16, top: 8, bottom: 8 })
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
