import { KeyboardAvoidMode } from '@kit.ArkUI';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import { defaultWebDavPort } from '../../../../common/WebDavPath';
import { WebDavConnection } from '../../../../model/WebDavConnection';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import { WebDavPasswordState } from '../../../../service/webdav/WebDavPasswordState';
import { webDavErrorText } from './WebDavUi';
import {
  SHEET_BUTTON_GAP,
  SHEET_BUTTON_HEIGHT,
  SHEET_FIELD_SIDE_PADDING,
  SHEET_INPUT_HEIGHT
} from '../../../../common/LayoutConstants';

const FIELD_GAP: number = 12;
const GROUP_ROW_HEIGHT: number = 52;
const GROUP_LABEL_WIDTH: number = 88;
const GROUP_SIDE_PADDING: number = 16;

@ComponentV2
export struct WebDavConnectionFormView {
  @Require @Param controller: WebDavImportController;
  @Require @Param connection: WebDavConnection;
  @Event onRootFormSaved: () => void = () => {};
  @Local private name: string = '';
  @Local private host: string = '';
  @Local private portText: string = '';
  @Local private rootPath: string = '/';
  @Local private username: string = '';
  @Local private password: string = '';
  @Local private useTls: boolean = false;
  @Local private allowSelfSigned: boolean = false;
  @Local private busy: boolean = false;
  @Local private testing: boolean = false;
  @Local private validationError: string = '';
  @Local private accountFieldFocused: boolean = false;
  private selfSignedConfirmed: boolean = false;
  private formScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.resetFromConnection();
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
    } catch (err) { // silent-ok: 由半模态自身处理键盘避让
    }
  }

  aboutToDisappear(): void {
    try {
      this.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.OFFSET);
    } catch (err) { // silent-ok: 页面退出时统一复位
    }
  }

  @Monitor('connection')
  onConnectionChanged(): void {
    this.resetFromConnection();
  }

  private scrollAccountFields(): void {
    this.formScroller.scrollEdge(Edge.Bottom);
  }

  private resetFromConnection(): void {
    this.name = this.connection.name;
    this.host = this.connection.host;
    // 默认端口不在输入框预填；仅自定义端口显示具体数字。
    const port: number = this.connection.port;
    const defaultPort: number = defaultWebDavPort(this.connection.useTls);
    const validPort: boolean = Number.isFinite(port) && port > 0 && port <= 65535;
    const resolvedPort: number = validPort ? Math.floor(port) : defaultPort;
    this.portText = resolvedPort === defaultPort ? '' : `${resolvedPort}`;
    this.rootPath = this.connection.rootPath;
    this.username = this.connection.username;
    this.password = '';
    this.useTls = this.connection.useTls;
    this.allowSelfSigned = this.connection.allowSelfSigned;
    this.validationError = '';
    this.busy = false;
    this.testing = false;
  }

  private isEditing(): boolean {
    return this.connection.id.length > 0;
  }

  /** 实际保存/预览端口：显式输入优先，空或非法时回退当前协议默认端口，避免出现 :0。 */
  private effectivePort(): number {
    const text: string = this.portText.trim();
    if (text.length > 0) {
      const parsed: number = Number(text);
      if (Number.isFinite(parsed) && parsed > 0 && parsed <= 65535) {
        return Math.floor(parsed);
      }
    }
    return defaultWebDavPort(this.useTls);
  }

  /** 密码输入框下方状态提示；UNKNOWN（查询中/失败）时不显示。 */
  private passwordStateHintText(): string {
    if (!this.isEditing()) {
      // 新连接尚未保存：未输入密码时按空密码提示，输入后隐藏。
      return this.password.length > 0 ? '' : I18n.t('webdav_password_empty_hint');
    }
    const state: WebDavPasswordState = this.controller.passwordStatusFor(this.connection.id);
    if (state === WebDavPasswordState.LOCAL) {
      return I18n.t('webdav_password_local_hint');
    }
    if (state === WebDavPasswordState.NOT_SYNCED) {
      return I18n.t('webdav_password_not_synced_hint');
    }
    if (state === WebDavPasswordState.EMPTY) {
      return I18n.t('webdav_password_empty_hint');
    }
    return '';
  }

  private previewUrl(): string {
    const scheme: string = this.useTls ? 'https' : 'http';
    const host: string = this.host.trim().length > 0 ? this.host.trim() : '[ip]';
    const port: string = `${this.effectivePort()}`;
    let path: string = this.rootPath.trim();
    if (path.length === 0) {
      path = '/';
    } else if (!path.startsWith('/')) {
      path = `/${path}`;
    }
    return `${scheme}://${host}:${port}${path}`;
  }

  private validate(): boolean {
    const host: string = this.host.trim();
    if (host.length === 0 || host.indexOf(' ') >= 0) {
      this.validationError = I18n.t('webdav_invalid_host');
      return false;
    }
    if (this.portText.trim().length > 0) {
      const port: number = Number(this.portText.trim());
      if (!Number.isFinite(port) || port <= 0 || port > 65535) {
        this.validationError = I18n.t('webdav_invalid_port');
        return false;
      }
    }
    this.validationError = '';
    return true;
  }

  private buildDraft(): WebDavConnection {
    const draft: WebDavConnection = new WebDavConnection();
    draft.id = this.connection.id;
    draft.name = this.name.trim();
    draft.protocol = this.connection.protocol;
    draft.host = this.host.trim();
    draft.port = this.effectivePort();
    draft.rootPath = this.rootPath.trim();
    draft.username = this.username.trim();
    draft.useTls = this.useTls;
    draft.allowSelfSigned = this.allowSelfSigned;
    draft.hasPassword = this.connection.hasPassword;
    draft.protocolConfig = this.connection.protocolConfig;
    return draft;
  }

  private async save(): Promise<void> {
    if (this.busy || this.testing || !this.validate()) {
      return;
    }
    const wasFormRoot: boolean = this.controller.isFormRoot();
    this.busy = true;
    let saved: boolean = false;
    try {
      saved = await this.controller.saveConnection(this.buildDraft(), this.password);
    } finally {
      this.busy = false;
    }
    if (saved && wasFormRoot) {
      this.onRootFormSaved();
    }
  }

  private async testConnection(): Promise<void> {
    if (this.busy || this.testing || !this.validate()) {
      return;
    }
    this.testing = true;
    try {
      await this.controller.testConnection(this.buildDraft(), this.password);
    } catch (err) { // silent-ok: 控制器已处理连接错误
    } finally {
      this.testing = false;
    }
  }

  @Builder
  GroupedField(label: Resource, value: string, placeholder: Resource,
    onChange: (value: string) => void, inputType: InputType, showDivider: boolean,
    scrollOnFocus: boolean) {
    Column() {
      Row({ space: 8 }) {
        Text(label)
          .width(GROUP_LABEL_WIDTH)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)

        TextInput({ text: value, placeholder: placeholder })
          .layoutWeight(1)
          .height(GROUP_ROW_HEIGHT)
          .padding(0)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)
          .placeholderColor(Theme.TEXT_3)
          .backgroundColor(Theme.TRANSPARENT)
          .borderRadius(0)
          .caretColor(Theme.ACCENT)
          .type(inputType)
          .accessibilityText(label)
          .onChange(onChange)
          .onFocus(() => {
            if (scrollOnFocus) {
              this.accountFieldFocused = true;
              this.scrollAccountFields();
            }
          })
          .onBlur(() => {
            if (scrollOnFocus) {
              this.accountFieldFocused = false;
            }
          })
      }
      .width('100%')
      .padding({ left: GROUP_SIDE_PADDING, right: GROUP_SIDE_PADDING })

      if (showDivider) {
        Divider()
          .strokeWidth(Theme.HAIRLINE_WIDTH)
          .color(Theme.STROKE)
          .margin({ left: GROUP_SIDE_PADDING, right: GROUP_SIDE_PADDING })
      }
    }
    .width('100%')
  }

  @Builder
  PasswordStateHint() {
    if (this.passwordStateHintText().length > 0) {
      Text(this.passwordStateHintText())
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .width('100%')
        .padding({ left: GROUP_SIDE_PADDING, right: GROUP_SIDE_PADDING, bottom: 12 })
    }
  }

  private cancelSelfSigned(): void {
    this.selfSignedConfirmed = false;
    this.allowSelfSigned = false;
  }

  private confirmEnableSelfSigned(): void {
    this.selfSignedConfirmed = false;
    this.getUIContext().showAlertDialog({
      title: $r('app.string.webdav_self_signed_title'),
      message: $r('app.string.webdav_self_signed_message'),
      autoCancel: true,
      onWillDismiss: (action: DismissDialogAction) => {
        if (!this.selfSignedConfirmed) {
          this.cancelSelfSigned();
        }
        this.selfSignedConfirmed = false;
        action.dismiss();
      },
      primaryButton: {
        value: I18n.t('webdav_cancel'),
        action: () => {
          this.cancelSelfSigned();
        }
      },
      secondaryButton: {
        value: I18n.t('webdav_self_signed_enable'),
        fontColor: Theme.DANGER,
        action: () => {
          this.selfSignedConfirmed = true;
          this.allowSelfSigned = true;
        }
      }
    });
  }

  @Builder
  HttpToggleRow() {
    Row() {
      Text($r('app.string.webdav_http'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: !this.useTls })
        .selectedColor(Theme.ACCENT)
        .onChange((value: boolean): void => {
          const previousDefault: number = defaultWebDavPort(this.useTls);
          const nextUseTls: boolean = !value;
          const current: string = this.portText.trim();
          const currentPort: number = current.length > 0 ? Number(current) : -1;
          // 空输入或旧默认端口继续表示使用当前协议默认端口；自定义端口保持不变且不写入默认数字。
          if (current.length === 0 || (Number.isFinite(currentPort) && Math.floor(currentPort) === previousDefault)) {
            this.portText = '';
          }
          this.useTls = nextUseTls;
          if (!this.useTls) {
            this.cancelSelfSigned();
          }
        })
    }
    .width('100%')
    .height(SHEET_INPUT_HEIGHT)
  }

  @Builder
  SelfSignedToggleRow() {
    Row() {
      Text($r('app.string.webdav_allow_self_signed'))
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.allowSelfSigned })
        .selectedColor(Theme.ACCENT)
        .onChange((value: boolean): void => {
          if (!value) {
            this.cancelSelfSigned();
            return;
          }
          this.allowSelfSigned = true;
          this.confirmEnableSelfSigned();
        })
    }
    .width('100%')
    .height(SHEET_INPUT_HEIGHT)
  }

  @Builder
  ErrorText() {
    if (this.validationError.length > 0) {
      Text(this.validationError)
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.DANGER)
        .width('100%')
    } else if (this.controller.errorKind !== undefined) {
      Column({ space: 4 }) {
        Text(webDavErrorText(this.controller.errorKind))
          .fontSize(Theme.F_AUX)
          .fontColor(Theme.DANGER)
          .width('100%')
        if (this.controller.errorDetail.length > 0) {
          Text(I18n.t('webdav_error_detail', this.controller.errorDetail))
            .fontSize(Theme.F_AUX)
            .fontColor(Theme.TEXT_3)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
    }
  }

  @Builder
  UrlPreview() {
    Column({ space: 6 }) {
      Text($r('app.string.webdav_url_preview'))
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_3)
        .width('100%')
      Text(this.previewUrl())
        .fontSize(Theme.F_AUX)
        .fontColor(Theme.TEXT_2)
        .width('100%')
        .padding({
          left: SHEET_FIELD_SIDE_PADDING,
          right: SHEET_FIELD_SIDE_PADDING,
          top: 12,
          bottom: 12
        })
        .backgroundColor(Theme.WHITE_05)
        .borderRadius(12)
        .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .padding({ top: 12 })
  }

  @Builder
  ButtonRow() {
    Row({ space: SHEET_BUTTON_GAP }) {
      Row() {
        if (this.testing) {
          LoadingProgress()
            .width(Theme.SPINNER_SIZE_SMALL)
            .height(Theme.SPINNER_SIZE_SMALL)
            .color(Theme.ACCENT)
        } else {
          Text($r('app.string.webdav_test_connection'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ACCENT)
        }
      }
      .layoutWeight(1)
      .height(SHEET_BUTTON_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .enabled(!this.busy && !this.testing)
      .onClick(() => {
        this.testConnection().catch(() => { // silent-ok: 测试失败已在表单内展示错误
        });
      })

      Row() {
        if (this.busy) {
          LoadingProgress()
            .width(Theme.SPINNER_SIZE_SMALL)
            .height(Theme.SPINNER_SIZE_SMALL)
            .color(Theme.ON_ACCENT)
        } else {
          Text($r('app.string.webdav_save'))
            .fontSize(Theme.F_SECONDARY)
            .fontWeight(FontWeight.Medium)
            .fontColor(Theme.ON_ACCENT)
        }
      }
      .layoutWeight(1)
      .height(SHEET_BUTTON_HEIGHT)
      .justifyContent(FlexAlign.Center)
      .borderRadius(Theme.R_FULL)
      .backgroundColor(Theme.ACCENT)
      .accessibilityRole(AccessibilityRoleType.BUTTON)
      .accessibilityLevel('yes')
      .enabled(!this.busy && !this.testing)
      .onClick(() => {
        this.save().catch(() => { // silent-ok: 保存失败已在表单内展示错误
        });
      })
    }
    .width('100%')
    .padding({ top: 12 })
  }

  build() {
    Column() {
      Scroll(this.formScroller) {
        Column({ space: FIELD_GAP }) {
          Column() {
            this.GroupedField($r('app.string.webdav_name'), this.name,
              $r('app.string.webdav_name_placeholder'), (value: string): void => {
                this.name = value;
              }, InputType.Normal, false, false)
          }
          .width('100%')
          .backgroundColor(Theme.WHITE_045)
          .borderRadius(Theme.R_CARD)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .clip(true)

          Column() {
            this.GroupedField($r('app.string.webdav_host'), this.host,
              $r('app.string.webdav_host_placeholder'), (value: string): void => {
                this.host = value;
              }, InputType.Normal, true, false)

            this.GroupedField($r('app.string.webdav_port'), this.portText,
              $r('app.string.webdav_port_placeholder'), (value: string): void => {
                this.portText = value;
              }, InputType.Number, true, false)

            this.GroupedField($r('app.string.webdav_path'), this.rootPath,
              $r('app.string.webdav_path_placeholder'), (value: string): void => {
                this.rootPath = value;
              }, InputType.Normal, false, false)
          }
          .width('100%')
          .backgroundColor(Theme.WHITE_045)
          .borderRadius(Theme.R_CARD)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .clip(true)

          Column() {
            this.GroupedField($r('app.string.webdav_username'), this.username,
              $r('app.string.webdav_username_placeholder'), (value: string): void => {
                this.username = value;
              }, InputType.Normal, true, true)

            this.GroupedField($r('app.string.webdav_password'), this.password,
              this.isEditing() ? $r('app.string.webdav_password_keep') : $r('app.string.webdav_password_placeholder'),
              (value: string): void => {
                this.password = value;
              }, InputType.Password, false, true)

            this.PasswordStateHint()
          }
          .width('100%')
          .backgroundColor(Theme.WHITE_045)
          .borderRadius(Theme.R_CARD)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .clip(true)

          this.HttpToggleRow()

          if (this.useTls) {
            this.SelfSignedToggleRow()
            if (this.allowSelfSigned) {
              Text($r('app.string.webdav_self_signed_warning'))
                .fontSize(Theme.F_AUX)
                .fontColor(Theme.TEXT_3)
                .width('100%')
            }
          } else {
            Text($r('app.string.webdav_http_insecure'))
              .fontSize(Theme.F_AUX)
              .fontColor(Theme.TEXT_3)
              .width('100%')
          }

          this.ErrorText()
        }
        .width('100%')
        .padding({ top: 12, bottom: 12 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
      .onAreaChange((): void => {
        if (this.accountFieldFocused) {
          this.scrollAccountFields();
        }
      })

      this.UrlPreview()
      this.ButtonRow()
    }
    .width('100%')
    .layoutWeight(1)
  }
}
