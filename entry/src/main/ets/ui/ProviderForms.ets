import { FieldSchema } from '../data/ProviderTypes';
import { UnderlinedField, InkText } from './Components';
import { Theme, Typo } from './Theme';

/** 声明式表单状态：字段定义来自协议描述符，值为与字段顺序对齐的数组。 */
@ObservedV2
export class FormModel {
  readonly fields: FieldSchema[];
  @Trace values: string[] = [];

  constructor(fields: FieldSchema[]) {
    this.fields = fields;
    const initial: string[] = [];
    for (const field of fields) {
      initial.push(field.defaultValue);
    }
    this.values = initial;
  }

  value(key: string): string {
    for (let i = 0; i < this.fields.length; i++) {
      if (this.fields[i].key === key) {
        return i < this.values.length ? this.values[i] : '';
      }
    }
    return '';
  }

  set(key: string, value: string): void {
    for (let i = 0; i < this.fields.length; i++) {
      if (this.fields[i].key === key) {
        this.setAt(i, value);
        return;
      }
    }
  }

  setAt(index: number, value: string): void {
    if (index < 0 || index >= this.fields.length) {
      return;
    }
    const next = this.values.slice();
    while (next.length <= index) {
      next.push('');
    }
    next[index] = value;
    this.values = next;
  }

  /** 用已保存配置填充；未保存的字段回落到 Schema 默认值。 */
  loadFrom(saved: Map<string, string>): void {
    const next: string[] = [];
    for (const field of this.fields) {
      const value = saved.get(field.key);
      next.push(value !== undefined ? value : field.defaultValue);
    }
    this.values = next;
  }

  /** 返回第一个必填但为空的字段名；全部满足返回空串。 */
  missingLabel(): string {
    for (let i = 0; i < this.fields.length; i++) {
      if (this.fields[i].required && this.values[i].trim().length === 0) {
        return this.fields[i].label;
      }
    }
    return '';
  }

  reset(): void {
    this.values = this.fields.map((field: FieldSchema): string => field.defaultValue);
  }
}

/** 通用字段表单：只按 FieldSchema 渲染，不出现任何具体协议的布局分支。 */
@ComponentV2
export struct SchemaForm {
  @Param model: FormModel = new FormModel([]);
  @Event onSubmit: () => void = () => {
  };

  private valueAt(index?: number): string {
    const i = index !== undefined ? index : 0;
    return i < this.model.values.length ? this.model.values[i] : '';
  }

  private isLast(index?: number): boolean {
    const i = index !== undefined ? index : 0;
    return i >= this.model.fields.length - 1;
  }

  build() {
    Column({ space: 0 }) {
      ForEach(this.model.fields, (field: FieldSchema, index?: number) => {
        Column({ space: 0 }) {
          UnderlinedField({
            value: this.valueAt(index),
            onValueChange: (v: string): void => {
              this.model.setAt(index !== undefined ? index : 0, v);
            },
            label: field.label,
            placeholder: field.placeholder,
            isPassword: field.type === 'password',
            inputType: field.type === 'number' ? InputType.Number : InputType.Normal,
            enterKey: this.isLast(index) ? EnterKeyType.Done : EnterKeyType.Next,
            onImeAction: (): void => {
              if (this.isLast(index)) {
                this.onSubmit();
              }
            },
          })
          if (field.hint.length > 0) {
            Row().height(6)
            InkText({
              text: field.hint,
              style: Typo.bodySmall,
              color: Theme.ink.inkMuted,
            })
          }
          Row().height(18)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }, (field: FieldSchema) => field.key)
    }
    .width('100%')
  }
}
