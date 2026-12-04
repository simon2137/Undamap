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
import { CHECK, GITHUB, INFO_CIRCLE, X } from '../common/Icons';
import { display } from '@kit.ArkUI';

/**
 * vp -> px ratio for the current screen.
 *
 * ArkUI's Path draws its commands at 1 unit = 1 px and ignores the Shape
 * viewPort, so a lucide path written on a 24-unit grid comes out 24 px wide
 * whatever box it sits in. The icons are therefore drawn on that 24 px grid
 * and scaled by `ratio * iconSize / 24` to reach the requested vp size.
 *
 * The ratio comes from the display, not vp2px(): inside a component build()
 * vp2px() already returns the converted pixel value, so dividing it by 24
 * again cancelled the scale out and the icons stayed at 24 px.
 */
export function vpRatio(): number {
  try {
    return display.getDefaultDisplaySync().densityPixels;
  } catch (e) {
    return 1;
  }
}

/**
 * The strokeWidth to hand to a Path so the stroke keeps its designed weight.
 *
 * The stroke goes through three conversions before it reaches the screen:
 *
 *  1. `strokeWidth` is a Length in **vp**, so ArkUI multiplies it by the
 *     density to get the px it strokes the path with.
 *  2. The Path's commands are drawn at 1 unit = 1 px (a lucide path is on a
 *     24-unit grid, so it lands 24 px wide whatever box it sits in).
 *  3. The whole Shape is then scaled by `vpRatio() * iconSize / 24` to reach
 *     the requested vp size.
 *
 * So a raw lucide weight of 2 came out `2 * density^2 * iconSize / 24` px —
 * on this device (density 2.15) a 12vp check drew a 4.6px stroke where 2.15px
 * was meant, and every mark looked heavy. Measured on a real device.
 *
 * What we want is the weight expressed on the 24-unit grid at the size the
 * icon really occupies: `weight * iconSize * density / 24` px. Equating the
 * two and cancelling leaves just `weight / density` — the iconSize cancels
 * out, because the scale already carries it.
 */
export function iconStroke(weight: number): number {
  return weight / vpRatio();
}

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
      // ArkUI draws Path commands at 1 unit = 1 px and ignores the Shape
      // viewPort, so a 24-unit lucide path renders 24 px whatever box it is
      // in. Draw on the 24 px grid and scale to the requested vp size.
      Shape() {
        Path()
          .commands(this.path)
          .stroke(this.color)
          .strokeWidth(iconStroke(this.strokeWidth))
          .strokeLineCap(LineCapStyle.Round)
          .strokeLineJoin(LineJoinStyle.Round)
          .fill(Color.Transparent)
      }
      .width(this.iconSize)
      .height(this.iconSize)
      .scale({ x: vpRatio() * this.iconSize / 24, y: vpRatio() * this.iconSize / 24 })
    }
  }
}


/** The GitHub mark of the header (lucide 0.513's Github, filled outline). */
@Component
export struct GithubIcon {
  @Prop iconSize: number = 20;
  @Prop color: string = '#000000';

  build() {
    Shape() {
      Path()
        .commands(GITHUB)
        .stroke(this.color)
        .strokeWidth(iconStroke(2))
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .fill(Color.Transparent)
    }
    .width(this.iconSize)
    .height(this.iconSize)
    .scale({ x: vpRatio() * this.iconSize / 24, y: vpRatio() * this.iconSize / 24 })
  }
}

/**
 * The app's mark: a house outline with the survey's heat arcs inside it, the
 * same idea as the launcher icon (AppScope/.../foreground.png) drawn on the
 * same 24-unit grid so the window header and the home screen agree.
 *
 * The arcs are three quarter circles from twelve o'clock to three o'clock,
 * centred on the floor of the house; they are clipped by nothing because their
 * radii are chosen to stay under the roof and inside the walls.
 */
@Component
export struct BrandMark {
  @Prop iconSize: number = 24;
  @Prop color: string = '#181C25';
  /** Kept for call-site compatibility; the mark no longer carries a dot. */
  @Prop dotColor: string = '#6D54CF';

  build() {
    // Everything is a Path inside one Shape. The strokes must be fill-free: a
    // '#00000000' string or fillOpacity(0) still lets ArkUI fill the path, so
    // use Color.Transparent. House: apex 12,4.4; eaves at y 10.6; walls at
    // x 3.6 and 20.4; floor at y 20.
    Shape() {
      Path()
        .commands('M3.6 20 L3.6 10.6 L12 4.4 L20.4 10.6 L20.4 20 Z')
        .stroke(this.color)
        .strokeWidth(iconStroke(1.5))
        .strokeLineCap(LineCapStyle.Round)
        .strokeLineJoin(LineJoinStyle.Round)
        .fill(Color.Transparent)
      // strong, near the floor
      Path()
        .commands('M6.8 14.8 A3.6 3.6 0 0 1 10.4 18.4')
        .stroke('#22C55E')
        .strokeWidth(iconStroke(1.4))
        .strokeLineCap(LineCapStyle.Round)
        .fill(Color.Transparent)
      Path()
        .commands('M6.8 12.5 A5.9 5.9 0 0 1 12.7 18.4')
        .stroke('#F7BE2F')
        .strokeWidth(iconStroke(1.4))
        .strokeLineCap(LineCapStyle.Round)
        .fill(Color.Transparent)
      // weak, at the rim
      Path()
        .commands('M6.8 10.2 A8.2 8.2 0 0 1 15.0 18.4')
        .stroke('#F04440')
        .strokeWidth(iconStroke(1.4))
        .strokeLineCap(LineCapStyle.Round)
        .fill(Color.Transparent)
    }
    .width(this.iconSize)
    .height(this.iconSize)
    // ArkUI draws the Path commands at 1 unit = 1 px and ignores the Shape's
    // viewPort, so a 24-unit path renders 24 px whatever box it sits in; the
    // scale below turns that into the requested vp size. It must scale about
    // the TOP-LEFT corner, not the default centre: the mark only spans x 3.6
    // to 20.4 of the 24-unit grid, so a centre-anchored scale pushed the
    // glyph out of its box (measured at vp 15..32.5 instead of 28.5..43.5).
    // The sibling icons can keep the default centre because their artwork
    // fills the whole 24-unit box.
    .scale({ x: vpRatio() * this.iconSize / 24, y: vpRatio() * this.iconSize / 24, centerX: 0, centerY: 0 })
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
  /** the gap between the icon and the label; the web's buttons use `gap-2` (8) */
  @Prop gap: number = 6;
  @Prop disabled: boolean = false;
  /**
   * The sentence the web shows in the button's `title`, i.e. its hover tooltip.
   * Empty means no tooltip, which is the case for most buttons.
   */
  @Prop hint: string = '';
  onTap: () => void = () => {};

  @State private hintShown: boolean = false;

  /**
   * The tooltip body. A `bindPopup` builder must be a @Builder method: the
   * component chain inside a plain arrow function is not transformed by the
   * ArkTS compiler (see SwitchRow.helpPopup).
   */
  @Builder
  hintPopup() {
    Text(this.hint)
      .fontSize(TEXT_XS)
      .lineHeight(16)
      .fontColor(palette().popoverForeground)
      .padding(8)
      .constraintSize({ maxWidth: 288 })
  }

  build() {
    Row({ space: this.gap }) {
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
    // The web puts the sentence in the button's `title`, which the browser
    // draws as a native tooltip on hover.
    //
    // `showInSubWindow` is what makes it usable inside a ModalFrame: that
    // dialog renders on a window-level `bindContentCover` (§32), and a popup
    // built in the dialog's own layer is clipped and buried by it - measured
    // on the 2in1 emulator, the popup existed in the layout dump but never
    // painted. A sub-window popup gets its own layer above the cover.
    .onHover((isHover: boolean) => {
      if (this.hint === '') {
        return;
      }
      this.hintShown = isHover;
    })
    .bindPopup(this.hintShown, {
      builder: () => {
        this.hintPopup();
      },
      placement: Placement.Top,
      showInSubWindow: true,
      // A popup is `focusable: true` and `autoCancel: true` by default, which
      // together mean it also owns the "tap anywhere dismisses me" gesture -
      // and that tap is swallowed instead of reaching the control underneath.
      // On hover that is fatal: the tooltip is already up when the user
      // clicks, so the first click only closed it and the button needed a
      // second one. Turning both off lets the click through; the tooltip is
      // driven by `onHover`, so it still disappears when the pointer leaves.
      focusable: false,
      autoCancel: false,
      onStateChange: (e) => {
        if (!e.isVisible) {
          this.hintShown = false;
        }
      },
      popupColor: palette().popover,
      // The default COMPONENT_ULTRA_THICK blur washes the popover colour out
      // to a light grey, so dark-theme text ended up white on near-white.
      backgroundBlurStyle: BlurStyle.NONE,
      radius: RADIUS_SM,
    })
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

/**
 * The options every hover tooltip uses (§42).
 *
 * The web app puts these sentences in the element's `title`, which the browser
 * shows after roughly 400 ms. `bindTips`' own default is 1.5 s, which feels
 * broken with a mouse, so the delay is cut to the browser's. The arrow and the
 * anchor-above-control placement are what `title` looks like on a desktop
 * browser outside macOS.
 */
export const HOVER_TIPS: TipsOptions = {
  appearingTime: 400,
  disappearingTime: 100,
  enableArrow: true,
  showAtAnchor: TipsAnchorType.TARGET,
};

@Component
export struct IconButton {
  @Prop symbol: string = '';
  @Prop path: string = '';
  @Prop buttonSize: number = 36;
  /** 0 means "square": the height follows `buttonSize`. */
  @Prop buttonHeight: number = 0;
  @Prop iconSize: number = 18;
  @Prop color: string = '';
  @Prop bg: string = '#00000000';
  @Prop bordered: boolean = false;
  @Prop disabled: boolean = false;
  /**
   * The sentence the web shows in the button's `title`, i.e. its hover
   * tooltip. Empty means no tooltip.
   */
  @Prop hint: string = '';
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
    .height(this.buttonHeight > 0 ? this.buttonHeight : this.buttonSize)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.bg)
    .borderRadius(RADIUS_MD)
    .borderWidth(this.bordered ? 1 : 0)
    .borderColor(palette().border)
    .opacity(this.disabled ? 0.35 : 1)
    // Same `title`-as-tooltip contract as AppButton (§40), but with
    // `bindTips` rather than a popup.
    //
    // A popup costs a click here, twice over: with `showInSubWindow` the first
    // click after the tooltip appears is spent re-activating the main window
    // (a sub-window is a separate window), and without it the popup still
    // owns a "tap dismisses me" gesture. Both were measured on the 2in1
    // emulator - a single click on a glyph left the selection where it was,
    // and only the second click moved it. `bindTips` is the platform's own
    // hover tooltip: it never takes the pointer, so the click always lands.
    .bindTips(this.hint, HOVER_TIPS)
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
        // The web switch is `h-6 w-11` with `border-2 border-transparent`
        // (box-sizing: border-box), so the 20px thumb travels inside a 40px
        // box: 2px of track visible at either end.
        .margin({ left: this.checked ? 22 : 2 })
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
        AppIcon({ path: CHECK, iconSize: 12, color: palette().brandForeground })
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
        // The web label is `text-sm` (14px) with Tailwind's 20px line box,
        // inside `py-1`, so the row measures 28px. ArkUI's default line box
        // for 14px is ~16.5, which made every row 24.5 and drifted the whole
        // sidebar upward by 3.5px per row.
        .lineHeight(20)
        .fontColor(this.disabled ? palette().mutedForeground : palette().foreground)
        .layoutWeight(1)
      if (this.note !== '') {
        Text(this.note)
          .fontSize(TEXT_XS)
          .lineHeight(20)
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

  /**
   * The popover's body. A `bindPopup` builder must be a @Builder method: the
   * component chain inside a plain arrow function is not transformed by the
   * ArkTS compiler, so `Text(...)` returns undefined and `.fontSize` on it
   * killed the process (jscrash, "Cannot read property fontSize of undefined").
   */
  @Builder
  helpPopup() {
    Text(this.help)
      .fontSize(TEXT_XS)
      .fontColor(palette().popoverForeground)
      .padding(12)
      .width(288)
  }

  build() {
    Column({ space: 2 }) {
      Row({ space: 8 }) {
        Text(this.label)
          .fontSize(TEXT_SM)
          .fontColor(palette().foreground)
          .layoutWeight(1)
        if (this.help !== '') {
          AppIcon({ path: INFO_CIRCLE, iconSize: 14, color: palette().mutedForeground })
            .bindPopup(this.showHelp, {
              builder: () => {
                this.helpPopup();
              },
              placement: Placement.Top,
              onStateChange: (e) => {
                if (!e.isVisible) {
                  this.showHelp = false;
                }
              },
              popupColor: palette().popover,
              // The default COMPONENT_ULTRA_THICK blur washes the popover
              // colour out to a light grey, so dark-theme text ended up
              // white on near-white.
              backgroundBlurStyle: BlurStyle.NONE,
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
      // The web headings are `text-sm` / `text-xs`, whose Tailwind line boxes
      // are 20px and 16px; ArkUI's default boxes are shorter, which shortened
      // every section heading and pulled the sections above it.
      .lineHeight(this.level === 2 ? 20 : 16)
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

/**
 * A modal dialog frame: a dimmed page and a card in the middle.
 *
 * The overlay is lifted out with `bindContentCover` rather than drawn as a
 * `Stack` in place. Every caller puts this inside a tab, and the tabs sit in
 * the page's `Scroll`, so an in-place `Stack` was sized to the tab's box - on
 * the heat map tab about 396 vp of a 990 vp window - and both the mask and the
 * card were clipped to it, cutting a tall dialog's last rows off with no way to
 * scroll to them (§32). `bindContentCover` renders on the window's own layer,
 * which is also what the enlarged-heatmap preview already does.
 */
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
    // the 1x1 anchor the cover hangs off; it takes no space in the caller
    Stack()
      .width(1)
      .height(1)
      .bindContentCover(this.visible, this.dialogLayer(), {
        modalTransition: ModalTransition.DEFAULT,
        onDisappear: () => {
          if (this.dismissable) {
            this.onClose();
          }
        },
      })
  }

  @Builder
  private dialogLayer() {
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
            path: X,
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

        // the web's `max-h-[85vh] overflow-y-auto`: the body scrolls, the
        // header stays put. No `layoutWeight(1)` here - a weighted child makes
        // the card fill its whole `maxHeight` even when the content is short,
        // and the About box came out as a tall empty sheet. Without it the
        // card hugs its content, and the card's own `maxHeight` is what caps
        // the body, so a long dialog still scrolls inside it.
        Scroll() {
          Column() {
            this.content()
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.None)
      }
      .width(this.maxWidth)
      .constraintSize({ maxWidth: '92%', maxHeight: '85%' })
      .padding(24)
      .backgroundColor(palette().popover)
      .borderRadius(12)
      .borderWidth(1)
      .borderColor(palette().border)
      .shadow({ radius: 24, color: '#33000000', offsetY: 8 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#00000000')
  }
}

/** A small "i" with a popover: the web app's PopoverHelper. */
@Component
export struct HelpDot {
  @Prop help: string = '';
  @State private show: boolean = false;

  /** The popover's body; see SwitchRow.helpPopup for why this is a @Builder. */
  @Builder
  helpPopup() {
    Text(this.help)
      .fontSize(TEXT_XS)
      .fontColor(palette().popoverForeground)
      .padding(12)
      .width(288)
  }

  build() {
    Stack() {
      AppIcon({ path: INFO_CIRCLE, iconSize: 14, color: palette().mutedForeground })
    }
    .width(20)
    .height(20)
    .borderRadius(10)
    .onClick(() => {
      this.show = true;
    })
    .bindPopup(this.show, {
      builder: () => {
        this.helpPopup();
      },
      placement: Placement.Top,
      onStateChange: (e) => {
        if (!e.isVisible) {
          this.show = false;
        }
      },
      popupColor: palette().popover,
      // The default COMPONENT_ULTRA_THICK blur washes the popover colour
      // out to a light grey, so dark-theme text ended up white on
      // near-white.
      backgroundBlurStyle: BlurStyle.NONE,
    })
  }
}

/**
 * A group of related settings: heading and description in a fixed left
 * column, the rows in the right one. Sections are separated by rules
 * rather than boxed in cards. The web app lays this out as
 * md:grid-cols-[minmax(0,17rem)_minmax(0,1fr)] with gap-10, py-8 and a
 * bottom border.
 *
 * `md:` is a 768px media query, and media queries resolve against the
 * window: below it the two columns become one, the heading above its rows.
 */
@Component
export struct FormSection {
  @Prop title: string = '';
  @Prop description: string = '';
  @Prop first: boolean = false;
  @Prop last: boolean = false;
  @BuilderParam content: () => void;

  @StorageLink('windowWidth') windowWidth: number = 1440;

  /** Tailwind's md breakpoint: 768px, measured on the window. */
  private twoColumns(): boolean {
    return this.windowWidth >= 768;
  }

  @Builder
  heading() {
    Column({ space: 4 }) {
      Text(this.title)
        .fontSize(TEXT_LG)
        .fontWeight(600)
        .fontColor(palette().foreground)
      if (this.description !== '') {
        Text(this.description)
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
          .constraintSize({ maxWidth: 288 })
      }
    }
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  rows() {
    Column({ space: 20 }) {
      this.content()
    }
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Column() {
      if (this.twoColumns()) {
        Row({ space: 40 }) {
          Column() {
            this.heading()
          }
          .width(272)
          .alignItems(HorizontalAlign.Start)

          Column() {
            this.rows()
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        // one column: the heading, then the rows (grid-cols-1 with gap-6)
        Column({ space: 24 }) {
          this.heading()
          this.rows()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .padding({ top: this.first ? 0 : 32, bottom: 32 })
    .border({ width: { bottom: this.last ? 0 : 1 }, color: palette().border })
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

/**
 * The up/down arrows of a number field.
 *
 * The web app leaves these to the browser: its fields are plain
 * `<input type="number">`, and the browser paints a spinner in the right-hand
 * lane of the box - two small triangles stacked in a ~22px column, shown when
 * the field is hovered or focused. ArkUI's TextInput has no such affordance,
 * so the port draws it: same lane, same two triangles, same visibility rule.
 *
 * `onStep` receives the new value already clamped to [min, max] and rounded to
 * the precision of `step` - a 0.1 step must not drift to 0.30000000000000004.
 */
@Component
export struct NumberSpinner {
  @Prop min: number = 0;
  @Prop max: number = 100;
  @Prop step: number = 1;
  @Prop value: number = 0;
  /** Shown only while the field is hovered or focused, as the browser does. */
  @Prop visible: boolean = false;
  onStep: (value: number) => void = () => {};

  @State private hovered: boolean = false;

  /**
   * The value one step away, in `direction` (+1 up, -1 down).
   *
   * One click always moves by exactly `step`. It deliberately does *not*
   * snap to a multiple of the step first: a box holding a hand-typed 0.25
   * with step 0.1 must reach 0.35, and snapping would land it on 0.3 - a
   * visible half-step, which reads as "the arrows are not 0.1".
   */
  private steppedValue(direction: number): number {
    const next: number = this.value + direction * this.step;
    // Six places only strips float noise (0.7 + 0.1 = 0.7999999999999999);
    // it is not a rounding of the step, so 0.25 + 0.1 still gives 0.35.
    const rounded: number = Number(next.toFixed(6));
    return Math.min(this.max, Math.max(this.min, rounded));
  }

  build() {
    Column() {
      this.arrow(true)
      this.arrow(false)
    }
    .width(16)
    .height(28)
    .justifyContent(FlexAlign.Center)
    .opacity(this.visible || this.hovered ? 1 : 0)
    .onHover((isHover: boolean) => {
      this.hovered = isHover;
    })
  }

  @Builder
  private arrow(up: boolean) {
    Stack() {
      Polygon()
        .points(up ? [[5, 0], [10, 6], [0, 6]] : [[0, 0], [10, 0], [5, 6]])
        .fill(palette().mutedForeground)
        .width(10)
        .height(6)
    }
    .width(16)
    .height(14)
    .borderRadius(2)
    .backgroundColor(this.hovered ? palette().muted : Color.Transparent)
    .onClick(() => {
      this.onStep(this.steppedValue(up ? 1 : -1));
    })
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
  /** The arrows appear on hover or focus, as the browser's spinner does. */
  @State private live: boolean = false;

  aboutToAppear(): void {
    this.draft = formatDraft(this.value);
  }

  /**
   * What the box is showing, not what the store holds.
   *
   * The arrows must step from the number the user is looking at: a typed 0.25
   * has to reach 0.35 even when `value` still carries the old 0.7 (the store
   * only sees a commit, and a value the caller rejects never arrives).
   */
  private currentValue(): number {
    const parsed: number = Number(this.draft);
    if (this.draft.trim() === '' || !Number.isFinite(parsed)) {
      return this.value;
    }
    return parsed;
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      TextInput({ text: this.draft, placeholder: this.placeholder })
        .height(36)
        .width('100%')
        .fontSize(TEXT_SM)
        .fontColor(palette().foreground)
        .backgroundColor(palette().surface)
        .borderRadius(RADIUS_MD)
        .borderWidth(1)
        .borderColor(palette().input)
        // The spinner needs its own lane on the right; the caret is kept out
        // of it with the right padding (see the note in `NumberSpinner`).
        .padding({ left: 12, right: 24 })
        .type(InputType.NUMBER_DECIMAL)
        .onChange((text: string) => {
          this.draft = text;
          const parsed: number = Number(text);
          if (text.trim() !== '' && Number.isFinite(parsed) && parsed >= this.min && parsed <= this.max) {
            this.onCommit(parsed);
          }
        })
        .onFocus(() => {
          this.live = true;
        })
        .onBlur(() => {
          this.live = false;
          this.draft = formatDraft(this.value);
        })

      NumberSpinner({
        min: this.min,
        max: this.max,
        step: this.step,
        value: this.currentValue(),
        visible: this.live,
        onStep: (value: number) => {
          this.draft = formatDraft(value);
          this.onCommit(value);
        },
      })
        .margin({ right: 2 })
    }
    .width('100%')
    .onHover((isHover: boolean) => {
      this.live = isHover;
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
  /**
   * The drag mode is passed on, because a slider that re-renders a map on
   * every pixel of a drag is unusable: the caller can do the cheap part
   * (the read-out) while `Moving` and the expensive part on `End`.
   */
  onChange: (value: number, mode: SliderChangeMode) => void = () => {};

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
        .onChange((value: number, mode: SliderChangeMode) => {
          this.onChange(value, mode);
        })
    }
    .width('100%')
  }
}