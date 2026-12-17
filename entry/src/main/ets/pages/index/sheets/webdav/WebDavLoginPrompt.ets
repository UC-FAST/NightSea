import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { WebDavAuthPromptController } from '../../../../service/webdav/WebDavAuthPromptController';

const CARD_MAX_WIDTH: number = 380;
const FIELD_GAP: number = 12;
const INPUT_HEIGHT: number = 48;
const ACTION_HEIGHT: number = 48;
const FIELD_LABEL_WIDTH: number = 48;
const KEYBOARD_SHIFT_MS: number = 220;

/** NAS 连接认证失败时就地登录；只更新保存的连接用户名与本地密码。 */
@ComponentV2
export struct WebDavLoginPrompt {
  @Require @Param controller: WebDavAuthPromptController;
  /** 键盘高度：登录卡片按高度上移，避免被键盘遮挡。 */
  @Param keyboardHeight: number = 0;
  @Local private username: string = '';
  @Local private password: string = '';
  @Local private validationError: string = '';
  /** 登录卡片的键盘避让位移；高度变化时显式动画，避免卡片瞬间跳动。 */
  @Local private keyboardOffset: number = 0;

  aboutToAppear(): void {
    this.username = this.controller.authPromptUsername;
    this.keyboardOffset = this.keyboardHeight > 0 ? -this.keyboardHeight / 2 : 0;
  }

  @Monitor('keyboardHeight')
  onKeyboardHeightChanged(): void {
    const target: number = this.keyboardHeight > 0 ? -this.keyboardHeight / 2 : 0;
    this.getUIContext().animateTo({
      duration: KEYBOARD_SHIFT_MS,
      curve: Theme.EASE
    }, () => {
      this.keyboardOffset = target;
    });
  }

  @Monitor('controller.authPromptVisible')
  onAuthPromptVisibleChanged(mon?: IMonitor): void {
    if (this.controller.authPromptVisible) {
      this.username = this.controller.authPromptUsername;
      this.password = '';
      this.validationError = '';
    }
  }

  private errorText(): string {
    return this.validationError.length > 0 ? this.validationError : this.controller.authPromptError;
  }

  private submit(): void {
    if (this.controller.authPromptBusy) {
      return;
    }
    if (this.username.trim().length === 0 || this.password.length === 0) {
      this.validationError = I18n.t('webdav_login_required');
      return;
    }
    this.validationError = '';
    this.controller.submitAuthPrompt(this.username, this.password).catch(() => { // silent-ok: 控制器已更新 authPromptError
    });
  }

  private cancel(): void {
    this.validationError = '';
    this.password = '';
    this.controller.cancelAuthPrompt();
  }

  @Builder
  ActionRow() {
    Row({ space: 12 }) {
      Row() {
        Text(I18n.t('webdav_cancel'))
          .fontSize(Theme.F_SECONDARY)
          .fontWeight(FontWeight.Medium)
          .fontColor(Theme.TEXT_1)
      }
      .layoutWeight(1)
      .height(ACTION_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.WHITE_05)
      .enabled(!this.controller.authPromptBusy)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .accessibilityText(I18n.t('webdav_cancel'))
      .onClick(() => {
        this.cancel();
      })

      Row() {
        if (this.controller.authPromptBusy) {
          LoadingProgress()
            .width(Theme.SPINNER_SIZE_SMALL)
            .height(Theme.SPINNER_SIZE_SMALL)
            .color(Theme.ON_ACCENT)
        } else {
          Text(I18n.t('webdav_login_action'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
        }
      }
      .layoutWeight(1)
      .height(ACTION_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT)
      .enabled(!this.controller.authPromptBusy)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .accessibilityText(I18n.t('webdav_login_action'))
      .onClick(() => {
        this.submit();
      })
    }
    .width('100%')
    .padding({ top: 4 })
  }

  @Builder
  HeaderRow() {
    Row() {
      Text(I18n.t('webdav_login_title'))
        .fontSize(Theme.F_LIST_TITLE)
        .fontWeight(FontWeight.Bold)
        .fontColor(Theme.TEXT_1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(this.controller.authPromptHost)
        .layoutWeight(1)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
        .margin({ left: 12 })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  UsernameField() {
    Row({ space: 10 }) {
      Text($r('app.string.webdav_username'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .width(FIELD_LABEL_WIDTH)
      TextInput({
        text: this.username,
        placeholder: $r('app.string.webdav_username_placeholder')
      })
        .layoutWeight(1)
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .placeholderColor(Theme.TEXT_3)
        .caretColor(Theme.ACCENT)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .accessibilityText($r('app.string.webdav_username'))
        .onChange((value: string): void => {
          this.username = value;
          this.validationError = '';
        })
        .onFocus(() => {
          this.controller.authPromptEditing = true;
        })
        .onBlur(() => {
          this.controller.authPromptEditing = false;
        })
    }
    .width('100%')
    .height(INPUT_HEIGHT)
    .padding({ left: 14, right: 14 })
    .backgroundColor(Theme.WHITE_05)
    .borderRadius(Theme.R_ROW)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  PasswordField() {
    Row({ space: 10 }) {
      Text($r('app.string.webdav_password'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .width(FIELD_LABEL_WIDTH)
      TextInput({
        text: this.password,
        placeholder: $r('app.string.webdav_password_placeholder')
      })
        .layoutWeight(1)
        .height('100%')
        .padding(0)
        .backgroundColor(Color.Transparent)
        .borderRadius(0)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .placeholderColor(Theme.TEXT_3)
        .caretColor(Theme.ACCENT)
        .type(InputType.Password)
        .focusable(true)
        .enableKeyboardOnFocus(true)
        .accessibilityText($r('app.string.webdav_password'))
        .onChange((value: string): void => {
          this.password = value;
          this.validationError = '';
        })
        .onSubmit((enterKey: EnterKeyType): void => {
          this.submit();
        })
        .onFocus(() => {
          this.controller.authPromptEditing = true;
        })
        .onBlur(() => {
          this.controller.authPromptEditing = false;
        })
    }
    .width('100%')
    .height(INPUT_HEIGHT)
    .padding({ left: 14, right: 14 })
    .backgroundColor(Theme.WHITE_05)
    .borderRadius(Theme.R_ROW)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(Theme.MASK_52)
        .hitTestBehavior(HitTestMode.Default)

      Column({ space: FIELD_GAP }) {
        this.HeaderRow()

        Text(I18n.t('webdav_login_message'))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.TEXT_3)
          .width('100%')

        this.UsernameField()

        this.PasswordField()

        if (this.errorText().length > 0) {
          Text(this.errorText())
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.DANGER)
            .width('100%')
        }

        this.ActionRow()
      }
      .width('86%')
      .constraintSize({ maxWidth: CARD_MAX_WIDTH })
      .padding(20)
      .backgroundColor(Theme.CARD_SOLID)
      .borderRadius(Theme.R_CARD)
      .shadow(ShadowStyle.OUTER_DEFAULT_MD)
      .translate({ y: this.keyboardOffset })
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Default)
  }
}
