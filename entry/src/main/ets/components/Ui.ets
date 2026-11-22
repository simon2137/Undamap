/**
 * Ui.ets - the shared building blocks of the interface: buttons, fields,
 * switches, sliders, section headers, help popovers, the modal frame, the
 * toast host and a few icons drawn as paths.
 *
 * The look follows the web app (shadcn/Radix over the tokens of
 * globals.css): 8px radii, a 1px border in --border, the brand violet for
 * the things you can act on, and the heat map gradient as the only loud
 * colour.
 */
import { Palette, paletteFor, RADIUS, RADIUS_MD, RADIUS_SM, withAlpha } from '../common/Theme';

/** The palette of the current theme. */
export function palette(): Palette {
  const dark: boolean = AppStorage.get<boolean>('dark') ?? false;
  return paletteFor(dark);
}

export function isDark(): boolean {
  return AppStorage.get<boolean>('dark') ?? false;
}

/** A typographic scale that matches the web app's 14px base. */
export const TEXT_XS: number = 12;
export const TEXT_SM: number = 14;
export const TEXT_BASE: number = 15;
export const TEXT_LG: number = 18;
export const TEXT_XL: number = 20;

@Component
export struct AppIcon {
  @Prop symbol: string = '';
  @Prop path: string = '';
  @Prop iconSize: number = 20;
  @Prop color: string = '#000000';
  @Prop strokeWidth: number = 2;

  build() {
    if (this.symbol !== '') {
      SymbolGlyph($r(this.symbol))
        .fontSize(this.iconSize)
        .fontColor([this.color])
    } else {
      Shape() {
        Path()
          .commands(this.path)
          .stroke(this.color)
          .strokeWidth(this.strokeWidth)
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
          .fill('#00000000')
      }
      .viewPort({ x: 0, y: 0, width: 24, height: 24 })
      .width(this.iconSize)
      .height(this.iconSize)
    }
  }
}

const GITHUB_PATH: string =
  'M15 22v-4a4.8 4.8 0 0 0-1-3.5c3 0 6-2 6-5.5.08-1.25-.27-2.48-1-3.5.28-1.15.28-2.35 0-3.5 0 0-1 0-3 1.5-2.64-.5-5.36-.5-8 0C6 2 5 2 5 2c-.3 1.15-.3 2.35 0 3.5A5.4 5.4 0 0 0 4 9c0 3.5 3 5.5 6 5.5-.39.49-.68 1.05-.85 1.65-.17.6-.22 1.23-.15 1.85v4 M9 18c-4.51 2-5-2-7-2';

/** The GitHub mark of the header (lucide 0.513's Github, filled outline). */
@Component
export struct GithubIcon {
  @Prop iconSize: number = 20;
  @Prop color: string = '#000000';

  build() {
    Shape() {
      Path()
        .commands(GITHUB_PATH)
        .stroke(this.color)
        .strokeWidth(2)
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .fill('#00000000')
    }
    .viewPort({ x: 0, y: 0, width: 24, height: 24 })
    .width(this.iconSize)
    .height(this.iconSize)
  }
}

/** The app's mark: a survey point under two signal arcs. */
@Component
export struct BrandMark {
  @Prop iconSize: number = 24;
  @Prop color: string = '#181C25';
  @Prop dotColor: string = '#6D54CF';

  build() {
    Shape() {
      Path()
        .commands('M4.5 12.5a9 9 0 0 1 15 0')
        .stroke(this.color)
        .strokeWidth(1.8)
        .strokeLineCap(LineCapStyle.Round)
        .fill('#00000000')
      Path()
        .commands('M8 16a4.5 4.5 0 0 1 8 0')
        .stroke(this.color)
        .strokeWidth(1.8)
        .strokeLineCap(LineCapStyle.Round)
        .fill('#00000000')
      Circle()
        .width(4)
        .height(4)
        .fill(this.dotColor)
        .position({ x: 8, y: 15.6 })
    }
    .viewPort({ x: 0, y: 0, width: 24, height: 24 })
    .width(this.iconSize)
    .height(this.iconSize)
  }
}

export type ButtonVariant = 'default' | 'outline' | 'ghost' | 'link' | 'destructive';

@Component
export struct AppButton {
  @Prop label: string = '';
  @Prop variant: string = 'default';
  @Prop small: boolean = false;
  @Prop fullWidth: boolean = false;
  @Prop iconSymbol: string = '';
  @Prop iconPath: string = '';
  @Prop iconSize: number = 16;
  @Prop disabled: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row({ space: 6 }) {
      if (this.iconSymbol !== '' || this.iconPath !== '') {
        AppIcon({
          symbol: this.iconSymbol,
          path: this.iconPath,
          iconSize: this.iconSize,
          color: this.labelColor(),
        })
      }
      if (this.label !== '') {
        Text(this.label)
          .fontSize(this.small ? TEXT_XS : TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.labelColor())
      }
    }
    .justifyContent(FlexAlign.Center)
    .height(this.small ? 32 : 36)
    .padding({ left: this.label === '' ? 8 : 12, right: this.label === '' ? 8 : 12 })
    .width(this.fullWidth ? '100%' : undefined)
    .backgroundColor(this.buttonBackground())
    .borderRadius(RADIUS_MD)
    .borderWidth(this.variant === 'outline' ? 1 : 0)
    .borderColor(palette().input)
    .opacity(this.disabled ? 0.5 : 1)
    .onClick(() => {
      if (!this.disabled) {
        this.onTap();
      }
    })
  }

  private labelColor(): string {
    const p = palette();
    if (this.variant === 'default') {
      return p.primaryForeground;
    }
    if (this.variant === 'destructive') {
      return p.destructiveForeground;
    }
    if (this.variant === 'link') {
      return p.brand;
    }
    return p.foreground;
  }

  private buttonBackground(): string {
    const p = palette();
    switch (this.variant) {
      case 'default':
        return p.primary;
      case 'outline':
        return p.surface;
      case 'destructive':
        return p.destructive;
      case 'ghost':
      case 'link':
        return '#00000000';
      default:
        return p.primary;
    }
  }
}

@Component
export struct IconButton {
  @Prop symbol: string = '';
  @Prop path: string = '';
  @Prop buttonSize: number = 36;
  @Prop iconSize: number = 18;
  @Prop color: string = '';
  @Prop bg: string = '#00000000';
  @Prop bordered: boolean = false;
  @Prop disabled: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row() {
      if (this.symbol !== '') {
        SymbolGlyph($r(this.symbol))
          .fontSize(this.iconSize)
          .fontColor([this.color === '' ? palette().foreground : this.color])
      } else {
        AppIcon({
          path: this.path,
          iconSize: this.iconSize,
          color: this.color === '' ? palette().foreground : this.color,
        })
      }
    }
    .width(this.buttonSize)
    .height(this.buttonSize)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.bg)
    .borderRadius(RADIUS_MD)
    .borderWidth(this.bordered ? 1 : 0)
    .borderColor(palette().border)
    .opacity(this.disabled ? 0.35 : 1)
    .onClick(() => {
      if (!this.disabled) {
        this.onTap();
      }
    })
  }
}

@Component
export struct AppSwitch {
  @Prop checked: boolean = false;
  @Prop disabled: boolean = false;
  onToggle: (value: boolean) => void = () => {};

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width(44)
        .height(24)
        .borderRadius(12)
        .backgroundColor(this.checked ? palette().brand : palette().input)
        .borderWidth(2)
        .borderColor('#00000000')
      Circle()
        .width(20)
        .height(20)
        .fill('#FFFFFF')
        .shadow({ radius: 2, color: '#26000000', offsetY: 1 })
        .margin({ left: this.checked ? 21 : 1 })
    }
    .width(44)
    .height(24)
    .opacity(this.disabled ? 0.5 : 1)
    .animation({ duration: 120, curve: Curve.EaseOut })
    .onClick(() => {
      if (!this.disabled) {
        this.onToggle(!this.checked);
      }
    })
  }
}

@Component
export struct AppCheckbox {
  @Prop checked: boolean = false;
  @Prop disabled: boolean = false;
  onToggle: (value: boolean) => void = () => {};

  build() {
    Stack() {
      if (this.checked) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(12)
          .fontColor([palette().brandForeground])
      }
    }
    .width(16)
    .height(16)
    .borderRadius(RADIUS_SM)
    .backgroundColor(this.checked ? palette().brand : palette().surface)
    .borderWidth(1)
    .borderColor(this.checked ? palette().brand : palette().input)
    .opacity(this.disabled ? 0.5 : 1)
    .onClick(() => {
      if (!this.disabled) {
        this.onToggle(!this.checked);
      }
    })
  }
}

/** A checkbox with its label, the row shape the Heat maps sidebar uses. */
@Component
export struct CheckboxRow {
  @Prop label: string = '';
  @Prop note: string = '';
  @Prop checked: boolean = false;
  @Prop disabled: boolean = false;
  onToggle: (value: boolean) => void = () => {};

  build() {
    Row({ space: 10 }) {
      AppCheckbox({ checked: this.checked, disabled: this.disabled, onToggle: this.onToggle })
      Text(this.label)
        .fontSize(TEXT_SM)
        .fontColor(this.disabled ? palette().mutedForeground : palette().foreground)
        .layoutWeight(1)
      if (this.note !== '') {
        Text(this.note)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
    .onClick(() => {
      if (!this.disabled) {
        this.onToggle(!this.checked);
      }
    })
  }
}

@Component
export struct AppInput {
  @Prop text: string = '';
  @Prop placeholder: string = '';
  @Prop inputType: InputType = InputType.Normal;
  @Prop editable: boolean = true;
  @Prop monospace: boolean = false;
  onChanged: (value: string) => void = () => {};
  onSubmit: (value: string) => void = () => {};

  @State private draft: string = '';
  private initialised: boolean = false;

  aboutToAppear(): void {
    this.draft = this.text;
    this.initialised = true;
  }

  build() {
    TextInput({ text: this.draft, placeholder: this.placeholder })
      .height(36)
      .width('100%')
      .fontSize(TEXT_SM)
      .fontColor(palette().foreground)
      .placeholderColor(palette().mutedForeground)
      .backgroundColor(palette().surface)
      .borderRadius(RADIUS_MD)
      .borderWidth(1)
      .borderColor(palette().input)
      .padding({ left: 12, right: 12 })
      .type(this.inputType)
      .enabled(this.editable)
      .onChange((value: string) => {
        this.draft = value;
        this.onChanged(value);
      })
      .onSubmit(() => {
        this.onSubmit(this.draft);
      })
      .onBlur(() => {
        if (this.draft !== this.text) {
          this.draft = this.text;
        }
      })
  }
}

/** A labelled switch row, as the Settings tab uses. */
@Component
export struct SwitchRow {
  @Prop label: string = '';
  @Prop help: string = '';
  @Prop checked: boolean = false;
  @Prop disabled: boolean = false;
  @Prop hint: string = '';
  onToggle: (value: boolean) => void = () => {};

  @State private showHelp: boolean = false;

  build() {
    Column({ space: 2 }) {
      Row({ space: 8 }) {
        Text(this.label)
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
          .layoutWeight(1)
        if (this.help !== '') {
          AppIcon({ symbol: 'sys.symbol.info_circle', iconSize: 14, color: palette().mutedForeground })
            .bindPopup(this.showHelp, {
              builder: () => {
                Text(this.help)
                  .fontSize(TEXT_XS)
                  .fontColor(palette().popoverForeground)
                  .padding(12)
                  .width(288)
              },
              placement: Placement.Top,
              onStateChange: (e) => {
                if (!e.isVisible) {
                  this.showHelp = false;
                }
              },
              popupColor: palette().popover,
            })
            .onClick(() => {
              this.showHelp = true;
            })
        }
        AppSwitch({ checked: this.checked, disabled: this.disabled, onToggle: this.onToggle })
      }
      .width('100%')
      if (this.hint !== '') {
        Text(this.hint)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
    }
    .width('100%')
    .padding({ top: 6, bottom: 6 })
  }
}

/** A titled section of a tab ("Show", "Speed detail", …). */
@Component
export struct SectionTitle {
  @Prop title: string = '';
  @Prop level: number = 2;

  build() {
    Text(this.title)
      .fontSize(this.level === 2 ? TEXT_SM : TEXT_XS)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.level === 2 ? palette().foreground : palette().mutedForeground)
      .margin({ top: this.level === 2 ? 0 : 12, bottom: 6 })
  }
}

/** A #rrggbb colour parsed to RGBA, for the canvas and the chips. */
export function hexToRgba(hex: string, alpha: number): string {
  const r: number = parseInt(hex.substring(1, 3), 16);
  const g: number = parseInt(hex.substring(3, 5), 16);
  const b: number = parseInt(hex.substring(5, 7), 16);
  return `rgba(${r}, ${g}, ${b}, ${alpha})`;
}

/** A modal dialog frame: a dimmed page and a card in the middle. */
@Component
export struct ModalFrame {
  @Prop visible: boolean = false;
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop maxWidth: number = 576;
  @Prop dismissable: boolean = true;
  @BuilderParam content: () => void;
  onClose: () => void = () => {};

  build() {
    if (this.visible) {
      Stack() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#66000000')
          .onClick(() => {
            if (this.dismissable) {
              this.onClose();
            }
          })
        Column() {
          Row() {
            Column({ space: 6 }) {
              Text(this.title)
                .fontSize(TEXT_LG)
                .fontWeight(FontWeight.Medium)
                .fontColor(palette().foreground)
              if (this.description !== '') {
                Text(this.description)
                  .fontSize(TEXT_SM)
                  .fontColor(palette().mutedForeground)
              }
            }
            .alignItems(HorizontalAlign.Start)
            .layoutWeight(1)
            IconButton({
              symbol: 'sys.symbol.xmark',
              buttonSize: 32,
              iconSize: 16,
              color: palette().mutedForeground,
              onTap: () => {
                this.onClose();
              },
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
          .margin({ bottom: 16 })
          this.content()
        }
        .width(this.maxWidth)
        .constraintSize({ maxWidth: '92%', maxHeight: '88%' })
        .padding(24)
        .backgroundColor(palette().popover)
        .borderRadius(12)
        .borderWidth(1)
        .borderColor(palette().border)
        .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
      }
      .width('100%')
      .height('100%')
    }
  }
}

/** A small "i" with a popover: the web app's PopoverHelper. */
@Component
export struct HelpDot {
  @Prop help: string = '';
  @State private show: boolean = false;

  build() {
    Stack() {
      AppIcon({ symbol: 'sys.symbol.info_circle', iconSize: 14, color: palette().mutedForeground })
    }
    .width(20)
    .height(20)
    .borderRadius(10)
    .onClick(() => {
      this.show = true;
    })
    .bindPopup(this.show, {
      builder: () => {
        Text(this.help)
          .fontSize(TEXT_XS)
          .fontColor(palette().popoverForeground)
          .padding(12)
          .width(288)
      },
      placement: Placement.Top,
      onStateChange: (e) => {
        if (!e.isVisible) {
          this.show = false;
        }
      },
      popupColor: palette().popover,
    })
  }
}

/** A form row: label above the control, optional help popover. */
@Component
export struct FormRow {
  @Prop label: string = '';
  @Prop help: string = '';
  @BuilderParam content: () => void;

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(this.label)
          .fontSize(TEXT_SM)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        if (this.help !== '') {
          HelpDot({ help: this.help })
        }
      }
      this.content()
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
  }
}

/** A thin horizontal rule, the shadcn Separator. */
@Component
export struct AppDivider {
  @Prop vertical: boolean = false;

  build() {
    Column()
      .width(this.vertical ? 1 : '100%')
      .height(this.vertical ? '100%' : 1)
      .backgroundColor(palette().border)
  }
}

/** A numeric field: keeps the typed text, commits finite in-range values. */
@Component
export struct NumberField {
  @Prop value: number = 0;
  @Prop min: number = 0;
  @Prop max: number = 100;
  @Prop step: number = 1;
  @Prop placeholder: string = '';
  onCommit: (value: number) => void = () => {};

  @State private draft: string = '';

  aboutToAppear(): void {
    this.draft = formatDraft(this.value);
  }

  build() {
    TextInput({ text: this.draft, placeholder: this.placeholder })
      .height(32)
      .width('100%')
      .fontSize(TEXT_SM)
      .fontColor(palette().foreground)
      .backgroundColor(palette().surface)
      .borderRadius(RADIUS_MD)
      .borderWidth(1)
      .borderColor(palette().input)
      .padding({ left: 8, right: 8 })
      .type(InputType.NUMBER_DECIMAL)
      .onChange((text: string) => {
        this.draft = text;
        const parsed: number = Number(text);
        if (text.trim() !== '' && Number.isFinite(parsed) && parsed >= this.min && parsed <= this.max) {
          this.onCommit(parsed);
        }
      })
      .onBlur(() => {
        this.draft = formatDraft(this.value);
      })
  }
}

function formatDraft(value: number): string {
  if (!Number.isFinite(value)) {
    return '';
  }
  return String(value);
}

/** A labelled slider with a value read-out, as the label settings use. */
@Component
export struct SliderRow {
  @Prop label: string = '';
  @Prop readout: string = '';
  @Prop value: number = 0;
  @Prop min: number = 0;
  @Prop max: number = 1;
  @Prop step: number = 0.05;
  onChange: (value: number) => void = () => {};

  build() {
    Column({ space: 4 }) {
      Row() {
        Text(this.label)
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
        Blank()
        Text(this.readout)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')

      Slider({
        value: this.value,
        min: this.min,
        max: this.max,
        step: this.step,
        style: SliderStyle.OutSet,
      })
        .width('100%')
        .trackThickness(6)
        .trackColor(palette().secondary)
        .selectedColor(palette().brand)
        .blockColor('#FFFFFF')
        .blockBorderColor(palette().brand)
        .blockBorderWidth(2)
        .blockSize({ width: 16, height: 16 })
        .onChange((value: number) => {
          this.onChange(value);
        })
    }
    .width('100%')
  }
}