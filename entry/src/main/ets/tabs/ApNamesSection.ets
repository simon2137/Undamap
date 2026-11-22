/**
 * ApNamesSection.ets - Settings > Advanced > Access point names: give each
 * access point (BSSID) a name, so the survey shows the name instead of the
 * address. A MAC address ending in "*" names every address that starts with
 * it.
 *
 * Ported from src/components/ApMapping.tsx: rows are edited in place, a MAC
 * address is checked when the field loses focus, and nothing is saved until
 * every non-empty address is valid.
 */
import { ApMapping, SettingsPatch } from '../model/Types';
import { formatApPattern, isValidApPattern, normalizeMacAddress } from '../model/Format';
import { AppStore } from '../store/AppStore';
import { RADIUS_MD } from '../common/Theme';
import {
  AppButton,
  IconButton,
  palette,
  TEXT_BASE,
  TEXT_SM,
  TEXT_XS,
} from '../components/Ui';

const MONO_FONT: string = 'monospace';
const DESCRIPTION: string =
  'Optional. Name your access points by MAC address and the survey shows the name instead of the address.';
const MAC_ERROR: string =
  'A MAC address has 12 hex digits, e.g. 9E:05:D6:96:E8:30, or ends with *';
const HELPER: string =
  'End a MAC address with * to match every address that starts with it.';

@Component
export struct ApNamesSection {
  @StorageLink('rev') @Watch('onStoreChanged') rev: number = 0;

  /** the rows being edited, in the survey's order */
  @State private names: string[] = [];
  @State private macs: string[] = [];
  @State private errors: string[] = [];

  private signature: string = '';

  aboutToAppear(): void {
    this.syncFromDoc();
  }

  build() {
    Column({ space: 24 }) {
      Column({ space: 4 }) {
        Text('Access point names')
          .fontSize(TEXT_BASE)
          .fontWeight(FontWeight.Medium)
          .fontColor(palette().foreground)
        Text(DESCRIPTION)
          .fontSize(TEXT_SM)
          .fontColor(palette().mutedForeground)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)

      Column({ space: 8 }) {
        if (this.rev >= 0 && this.names.length === 0) {
          Text('No access points named yet.')
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
        }
        ForEach(this.macs, (mac: string, index: number) => {
          Column({ space: 4 }) {
            Row({ space: 8 }) {
              TextInput({ text: this.names[index], placeholder: 'Living room AP' })
                .height(36)
                .layoutWeight(1)
                .fontSize(TEXT_SM)
                .fontColor(palette().foreground)
                .placeholderColor(palette().mutedForeground)
                .backgroundColor(palette().surface)
                .borderRadius(RADIUS_MD)
                .borderWidth(1)
                .borderColor(palette().input)
                .padding({ left: 12, right: 12 })
                .onChange((value: string) => {
                  this.setName(index, value);
                })
                .onBlur(() => {
                  this.commit();
                })
              TextInput({ text: this.macs[index], placeholder: '9E:05:D6:96:E8:30' })
                .height(36)
                .layoutWeight(1)
                .fontSize(TEXT_XS)
                .fontFamily(MONO_FONT)
                .fontColor(palette().foreground)
                .placeholderColor(palette().mutedForeground)
                .backgroundColor(palette().surface)
                .borderRadius(RADIUS_MD)
                .borderWidth(1)
                .borderColor(this.errors[index] !== '' ? palette().destructive : palette().input)
                .padding({ left: 12, right: 12 })
                .onChange((value: string) => {
                  this.setMac(index, value);
                })
                .onBlur(() => {
                  this.commitBlurred(index);
                })
              IconButton({
                symbol: 'sys.symbol.trash',
                buttonSize: 36,
                iconSize: 16,
                color: palette().mutedForeground,
                onTap: () => {
                  this.remove(index);
                },
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            if (this.errors[index] !== '') {
              Text(this.errors[index])
                .fontSize(TEXT_XS)
                .fontColor(palette().destructive)
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }, (mac: string, index: number) => `${index}`)

        Text(HELPER)
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
          .margin({ top: 4 })

        AppButton({
          label: 'Add access point',
          variant: 'outline',
          small: true,
          iconSymbol: 'sys.symbol.plus',
          iconSize: 14,
          onTap: () => {
            this.add();
          },
        })
        .margin({ top: 4 })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding({ top: 24, bottom: 24 })
    .alignItems(HorizontalAlign.Start)
  }

  /* ---------- reading the survey ---------- */

  private syncFromDoc(): void {
    const doc = AppStore.doc;
    const mapping: ApMapping[] = doc !== null ? doc.apMapping : [];
    const names: string[] = [];
    const macs: string[] = [];
    const errors: string[] = [];
    for (const ap of mapping) {
      names.push(ap.apName);
      macs.push(isValidApPattern(ap.macAddress) ? formatApPattern(ap.macAddress) : ap.macAddress);
      errors.push('');
    }
    this.names = names;
    this.macs = macs;
    this.errors = errors;
    this.signature = JSON.stringify(mapping);
  }

  private onStoreChanged(propName: string): void {
    const doc = AppStore.doc;
    const mapping: ApMapping[] = doc !== null ? doc.apMapping : [];
    if (JSON.stringify(mapping) !== this.signature) {
      this.syncFromDoc();
    }
  }

  /* ---------- editing ---------- */

  private setName(index: number, value: string): void {
    const next: string[] = this.names.slice();
    next[index] = value;
    this.names = next;
  }

  private setMac(index: number, value: string): void {
    const next: string[] = this.macs.slice();
    next[index] = value;
    this.macs = next;
  }

  /** Leaving the address field: show the saved form of a valid address. */
  private commitBlurred(index: number): void {
    if (index < this.macs.length && isValidApPattern(this.macs[index])) {
      const next: string[] = this.macs.slice();
      next[index] = formatApPattern(this.macs[index]);
      this.macs = next;
    }
    this.commit();
  }

  private add(): void {
    const names: string[] = this.names.slice();
    const macs: string[] = this.macs.slice();
    const errors: string[] = this.errors.slice();
    names.push('');
    macs.push('');
    errors.push('');
    this.names = names;
    this.macs = macs;
    this.errors = errors;
  }

  private remove(index: number): void {
    const names: string[] = [];
    const macs: string[] = [];
    for (let i = 0; i < this.macs.length; i++) {
      if (i !== index) {
        names.push(this.names[i]);
        macs.push(this.macs[i]);
      }
    }
    this.names = names;
    this.macs = macs;
    this.commit();
  }

  /**
   * Check every address, then save the whole list. Nothing is saved while
   * one of them is wrong.
   */
  private commit(): void {
    const errors: string[] = [];
    let bad: boolean = false;
    for (let i = 0; i < this.macs.length; i++) {
      const mac: string = this.macs[i];
      const wrong: boolean = mac !== '' && !isValidApPattern(mac);
      errors.push(wrong ? MAC_ERROR : '');
      if (wrong) {
        bad = true;
      }
    }
    this.errors = errors;
    if (bad) {
      return;
    }
    const saved: ApMapping[] = [];
    for (let i = 0; i < this.macs.length; i++) {
      const mapping: ApMapping = {
        apName: this.names[i].trim(),
        macAddress: normalizeMacAddress(this.macs[i].trim()),
      };
      saved.push(mapping);
    }
    this.signature = JSON.stringify(saved);
    const patch: SettingsPatch = { apMapping: saved };
    AppStore.patchSettings(patch);
  }
}
