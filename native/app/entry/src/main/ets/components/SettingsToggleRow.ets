import { SettingCell } from './SettingCell';

/**
 * 带开关的设置行：标题 + 说明 + 尾部开关。
 *
 * 为什么必须是 `@Component` 而不是各页面的 `@Builder` 包装：
 * 本平台 `@Builder` 的参数按值传入、只在首次构建时求值，父级改了状态后
 * `toggleOn` 不会重新传进 `SettingCell` —— 实测控制页连按两次确定键，
 * 状态改了两轮、开关图形仍停在初始值，且第二次按传的仍是旧值算出的同一结果。
 * `@Prop` 会随父级重渲染同步，`SettingCell` 再按当前值重画。
 *
 * 调用方在 `onChange` 里自己更新页面状态（以及脏标记），组件不猜业务。
 */
@Component
export struct SettingsToggleRow {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop controlId: string = '';
  onChange: (value: boolean) => void = () => {};

  build() {
    SettingCell({
      title: this.title,
      subtitle: this.subtitle,
      showToggle: true,
      toggleOn: this.isOn,
      controlId: this.controlId,
      onToggle: (value: boolean) => {
        this.onChange(value);
      }
    })
  }
}
