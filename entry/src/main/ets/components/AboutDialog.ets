/**
 * AboutDialog.ets - "About Wi-Fi Heatmapper": what is running, where the data
 * lives, where to get help. Ported from
 * reference/upstream/src/components/layout/AboutDialog.tsx (§4.1 of the
 * spec): the same title, description, facts list and closing paragraph.
 *
 * The facts list keeps the web app's rows and order. Node, Docker and the
 * macOS "Wi-Fi helper" have no counterpart on a HarmonyOS device, so those
 * rows appear only when the fact exists (there is no invented copy here).
 */
import { common } from '@kit.AbilityKit';
import { openUrl } from '../common/Files';
import { AppStore } from '../store/AppStore';
import { AppStatus } from '../model/Types';
import { ModalFrame, TEXT_SM, TEXT_XS, palette } from './Ui';
import { fill, t } from '../common/I18n';

/** The site the guide and the FAQ live on (`AboutDialog.tsx:17`). */
const SITE: string = 'https://wifi-heatmapper.danielalder.cz';

/** A row of the `<dl>`: a muted term and its value. */
interface AboutFact {
  term: string;
  value: string;
}

/** The app's mock mode (the scanner reads it from AppStorage, too). */
function isMockMode(): boolean {
  return AppStorage.get<boolean>('mockMode') ?? AppStore.status.mockMode;
}

/**
 * The rows, in the upstream order: Version, Operating system, Node, iperf3,
 * Data folder, Docker, Measurements (and the macOS Wi-Fi helper, which never
 * applies here). Empty facts are left out instead of shown blank.
 */
function aboutFacts(): AboutFact[] {
  const status: AppStatus = AppStore.status;
  const facts: AboutFact[] = [];
  facts.push({ term: t('Version'), value: status.version });
  facts.push({ term: t('Operating system'), value: status.osName });
  if (status.nodeVersion !== '') {
    facts.push({ term: t('Node'), value: status.nodeVersion });
  }
  facts.push({
    term: 'iperf3',
    value: status.iperf3Version !== null ? status.iperf3Version : t('not installed'),
  });
  if (status.dataDir !== '') {
    facts.push({ term: t('Data folder'), value: status.dataDir });
  }
  if (status.docker || status.podman) {
    facts.push({ term: 'Docker', value: status.docker ? t('yes') : t('no') });
  }
  facts.push({
    term: t('Measurements'),
    value: isMockMode() ? t('mock (synthetic)') : t('real'),
  });
  return facts;
}

@Component
export struct AboutDialog {
  @Prop visible: boolean = false;
  onClose: () => void = () => {};
  /** "Report a problem" opens the report dialog (the parent owns it). */
  onReport: () => void = () => {};

  build() {
    ModalFrame({
      visible: this.visible,
      title: t('Wi-Fi Heatmapper'),
      description: t('Measures Wi-Fi signal strength, and optionally speed, where you stand, ') +
        t('and draws heat maps on your floor plan. Your surveys stay on this computer.'),
      maxWidth: 448,
      onClose: () => {
        this.onClose();
      },
    }) {
      Column({ space: 16 }) {
        this.factsList()
        Text(fill(t('HarmonyOS port of wifi-heatmapper {version}'), { 'version': AppStore.status.version }))
          .fontSize(TEXT_XS)
          .fontColor(palette().mutedForeground)
        this.closingParagraph()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  /** The `<dl class="grid grid-cols-[auto_1fr] gap-x-6 gap-y-1.5 text-sm">`. */
  @Builder
  private factsList() {
    Column({ space: 6 }) {
      ForEach(aboutFacts(), (fact: AboutFact) => {
        Row({ space: 24 }) {
          Text(fact.term)
            .fontSize(TEXT_SM)
            .fontColor(palette().mutedForeground)
            .width(132)
          Text(fact.value)
            .fontSize(TEXT_SM)
            .fontColor(palette().foreground)
            .layoutWeight(1)
            .wordBreak(WordBreak.BREAK_ALL)
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      }, (fact: AboutFact) => fact.term)
    }
    .width('100%')
  }

  /**
   * "Something not working? Report a problem: it fills in these details for
   * you. Read the user guide or the FAQ." - a wrapping row so the three links
   * stay tappable; every word and mark of the sentence is in order.
   */
  @Builder
  private closingParagraph() {
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
      Text(t('Something not working? '))
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
      Text(t('Report a problem'))
        .fontSize(TEXT_SM)
        .fontColor(palette().brand)
        .onClick(() => {
          // the web app wraps it in DialogClose, so it closes About as well
          this.onClose();
          this.onReport();
        })
      Text(t(': it fills in these details for you. Read the '))
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
      Text(t('user guide'))
        .fontSize(TEXT_SM)
        .fontColor(palette().brand)
        .onClick(() => {
          openUrl(getContext(this) as common.UIAbilityContext, `${SITE}/docs/using-the-app`);
        })
      Text(t(' or the '))
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
      Text(t('FAQ'))
        .fontSize(TEXT_SM)
        .fontColor(palette().brand)
        .onClick(() => {
          openUrl(getContext(this) as common.UIAbilityContext, `${SITE}/docs/faq`);
        })
      Text(t('.'))
        .fontSize(TEXT_SM)
        .fontColor(palette().mutedForeground)
    }
    .width('100%')
  }
}
