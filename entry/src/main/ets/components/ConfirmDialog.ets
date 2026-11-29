/**
 * ConfirmDialog.ets - a reusable "are you sure?" alert, the port of
 * reference/upstream/src/components/AlertDialogModal.tsx (§4.5, §4.7):
 * Cancel (outline) on the left, the confirm action on the right, and the
 * confirm action in the destructive colour when `destructive` is set.
 *
 * The caller owns the text: the two deletes of the web app pass the copies
 * from §4.5.1 / §4.5.2 ("Delete \"{name}\"?" / "Delete {n} point(s)?" and
 * their descriptions).
 */
import { AppButton, ModalFrame } from './Ui';
import { t } from '../common/I18n';

@Component
export struct ConfirmDialog {
  @Prop visible: boolean = false;
  @Prop title: string = '';
  @Prop body: string = '';
  /** AlertDialogModal's default confirm label. */
  @Prop confirmLabel: string = 'Confirm';
  @Prop destructive: boolean = false;
  onConfirm: () => void = () => {};
  onCancel: () => void = () => {};

  build() {
    ModalFrame({
      visible: this.visible,
      title: this.title,
      description: this.body,
      maxWidth: 512,
      // Escape and a tap outside cancel, like the Radix AlertDialog's Escape
      onClose: () => {
        this.onCancel();
      },
    }) {
      Row({ space: 8 }) {
        AppButton({
          label: t('Cancel'),
          variant: 'outline',
          small: true,
          onTap: () => {
            this.onCancel();
          },
        })
        AppButton({
          label: this.confirmLabel,
          variant: this.destructive ? 'destructive' : 'default',
          small: true,
          onTap: () => {
            this.onConfirm();
          },
        })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
  }
}
