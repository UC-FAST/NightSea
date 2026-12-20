import { KeyboardAvoidMode } from '@kit.ArkUI';
import { Theme } from '../../../../common/Theme';
import { I18n } from '../../../../common/I18n';
import {
  defaultWebDavPort,
  isValidWebDavPort,
  resolveWebDavPort,
  WebDavConnection
} from '../../../../model/WebDavConnection';
import { WebDavImportController } from '../../../../service/webdav/WebDavImportController';
import {
  buildDiscoveryPrefill,
  WebDavDiscoveryCandidate,
  WebDavDiscoveryPrefill
} from '../../../../service/webdav/WebDavDiscoveryRules';
import {
  buildDlnaDraftConnection,
  descriptionUrlForDlnaDraft,
  isDlnaConnection,
  isValidDlnaDescriptionUrl,
  parseDlnaConnectionConfig
} from '../../../../service/dlna/DlnaConnectionRules';
import { WebDavPasswordState } from '../../../../service/webdav/WebDavPasswordState';
import { webDavErrorMessage } from '../../../../service/webdav/WebDavErrorMapping';
import { showConfirmDialog } from '../../../../common/Dialog';
import {
  SHEET_BUTTON_GAP,
  SHEET_BUTTON_HEIGHT,
  SHEET_INPUT_HEIGHT
} from '../../../../common/LayoutConstants';

const FIELD_GAP: number = 12;
const GROUP_ROW_HEIGHT: number = 52;
const GROUP_LABEL_WIDTH: number = 88;
const GROUP_SIDE_PADDING: number = 16;

/** 表单输入行参数：单对象按引用传给 @Builder，状态变化时可刷新输入框显示。 */
interface WebDavFormFieldParams {
  label: Resource;
  value: string;
  placeholder: Resource;
  onChange: (value: string) => void;
  inputType: InputType;
  showDivider: boolean;
  scrollOnFocus: boolean;
}

@ComponentV2
export struct WebDavConnectionFormView {
  @Require @Param controller: WebDavImportController;
  @Require @Param connection: WebDavConnection;
  /** 悬浮页头高度：表单滚动内容顶部避让，0 表示普通页头布局。 */
  @Param topInset: number = 0;
  @Event onRootFormSaved: () => void = () => {};
  @Local private name: string = '';
  @Local private dlnaDescriptionUrl: string = '';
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
    const candidate: WebDavDiscoveryCandidate | undefined = this.controller.takePendingDiscoveryCandidate();
    if (candidate !== undefined) {
      this.applyDiscovered(candidate);
    }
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

  private isDlna(): boolean {
    return isDlnaConnection(this.connection);
  }

  private resetFromConnection(): void {
    this.name = this.connection.name;
    this.dlnaDescriptionUrl = this.isDlna()
      ? (this.connection.protocolConfig.length > 0
        ? parseDlnaConnectionConfig(this.connection.protocolConfig).descriptionUrl
        : descriptionUrlForDlnaDraft(this.connection))
      : '';
    this.host = this.connection.host;
    // 默认端口不在输入框预填；仅自定义端口显示具体数字。
    const defaultPort: number = defaultWebDavPort(this.connection.useTls);
    const resolvedPort: number = resolveWebDavPort(this.connection.port, this.connection.useTls);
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
      if (isValidWebDavPort(parsed)) {
        return Math.floor(parsed);
      }
    }
    return defaultWebDavPort(this.useTls);
  }

  /** 密码输入框下方状态提示；仅本机密码未同步时显示，其余状态不显示。 */
  private passwordStateHintText(): string {
    if (!this.isEditing()) {
      return '';
    }
    const state: WebDavPasswordState = this.controller.passwordStatusFor(this.connection.id);
    if (state === WebDavPasswordState.NOT_SYNCED) {
      return I18n.t('webdav_password_not_synced_hint');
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
    if (this.isDlna()) {
      if (!isValidDlnaDescriptionUrl(this.dlnaDescriptionUrl)) {
        this.validationError = I18n.t('dlna_invalid_description_url');
        return false;
      }
      this.validationError = '';
      return true;
    }
    const host: string = this.host.trim();
    if (host.length === 0 || host.indexOf(' ') >= 0) {
      this.validationError = I18n.t('webdav_invalid_host');
      return false;
    }
    if (this.portText.trim().length > 0) {
      const port: number = Number(this.portText.trim());
      if (!isValidWebDavPort(port)) {
        this.validationError = I18n.t('webdav_invalid_port');
        return false;
      }
    }
    this.validationError = '';
    return true;
  }

  private buildDraft(): WebDavConnection {
    if (this.isDlna()) {
      return buildDlnaDraftConnection(this.dlnaDescriptionUrl, this.name, this.connection.id);
    }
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

  private applyDiscovered(candidate: WebDavDiscoveryCandidate): void {
    const prefill: WebDavDiscoveryPrefill = buildDiscoveryPrefill(candidate, this.name, this.rootPath);
    this.name = prefill.name;
    this.host = prefill.host;
    this.useTls = prefill.useTls;
    this.portText = `${prefill.port}`;
    this.rootPath = prefill.rootPath;
    if (!prefill.useTls) {
      this.cancelSelfSigned();
    }
    this.validationError = '';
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
  GroupedField(params: WebDavFormFieldParams) {
    Column() {
      Row({ space: 8 }) {
        Text(params.label)
          .width(GROUP_LABEL_WIDTH)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)

        TextInput({ text: params.value, placeholder: params.placeholder })
          .layoutWeight(1)
          .height(GROUP_ROW_HEIGHT)
          .padding(0)
          .fontSize(Theme.F_SECONDARY)
          .fontColor(Theme.TEXT_1)
          .placeholderColor(Theme.TEXT_3)
          .backgroundColor(Theme.TRANSPARENT)
          .borderRadius(0)
          .caretColor(Theme.ACCENT)
          .type(params.inputType)
          .accessibilityText(params.label)
          .onChange(params.onChange)
          .onFocus(() => {
            if (params.scrollOnFocus) {
              this.accountFieldFocused = true;
              this.scrollAccountFields();
            }
          })
          .onBlur(() => {
            if (params.scrollOnFocus) {
              this.accountFieldFocused = false;
            }
          })
      }
      .width('100%')
      .padding({ left: GROUP_SIDE_PADDING, right: GROUP_SIDE_PADDING })

      if (params.showDivider) {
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
    showConfirmDialog(this.getUIContext(), {
      title: $r('app.string.webdav_self_signed_title'),
      message: $r('app.string.webdav_self_signed_message'),
      confirmLabel: I18n.t('webdav_self_signed_enable'),
      cancelLabel: I18n.t('webdav_cancel'),
      onCancel: () => {
        this.cancelSelfSigned();
      },
      onConfirm: () => {
        this.selfSignedConfirmed = true;
        this.allowSelfSigned = true;
      },
      onWillDismiss: (action: DismissDialogAction) => {
        if (!this.selfSignedConfirmed) {
          this.cancelSelfSigned();
        }
        this.selfSignedConfirmed = false;
        action.dismiss();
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
        Text(webDavErrorMessage(this.controller.errorKind, this.controller.errorConnectionName))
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
    Row({ space: 8 }) {
      Text($r('app.string.webdav_url_preview'))
        .width(GROUP_LABEL_WIDTH)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_1)

      Text(this.previewUrl())
        .layoutWeight(1)
        .fontSize(Theme.F_SECONDARY)
        .fontColor(Theme.TEXT_2)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .copyOption(CopyOptions.LocalDevice)
    }
    .width('100%')
    .constraintSize({ minHeight: GROUP_ROW_HEIGHT })
    .padding({
      left: GROUP_SIDE_PADDING,
      right: GROUP_SIDE_PADDING,
      top: 8,
      bottom: 8
    })
  }

  @Builder
  DlnaFields() {
    Column() {
      this.GroupedField({
        label: $r('app.string.dlna_name'),
        value: this.name,
        placeholder: $r('app.string.dlna_name_placeholder'),
        onChange: (value: string): void => {
          this.name = value;
        },
        inputType: InputType.Normal,
        showDivider: true,
        scrollOnFocus: true
      })
      this.GroupedField({
        label: $r('app.string.dlna_description_url'),
        value: this.dlnaDescriptionUrl,
        placeholder: $r('app.string.dlna_description_url_placeholder'),
        onChange: (value: string): void => {
          this.dlnaDescriptionUrl = value;
        },
        inputType: InputType.Normal,
        showDivider: false,
        scrollOnFocus: true
      })
    }
    .width('100%')
    .backgroundColor(Theme.WHITE_045)
    .borderRadius(Theme.R_CARD)
    .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
    .clip(true)
  }

  @Builder
  DlnaHint() {
    Text($r('app.string.dlna_form_hint'))
      .fontSize(Theme.F_AUX)
      .fontColor(Theme.TEXT_3)
      .width('100%')
  }

  @Builder
  ButtonRow() {
    Row({ space: SHEET_BUTTON_GAP }) {
      Button({ type: ButtonType.Capsule, stateEffect: true }) {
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
      .padding(0)
      .backgroundColor(Theme.ACCENT_LT_GLOW)
      .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE_ACCENT })
      .accessibilityLevel('yes')
      .enabled(!this.busy && !this.testing)
      .onClick(() => {
        this.testConnection().catch(() => { // silent-ok: 测试失败已在表单内展示错误
        });
      })

      Button({ type: ButtonType.Capsule, stateEffect: true }) {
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
      .padding(0)
      .backgroundColor(Theme.ACCENT)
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
          if (this.isDlna()) {
            this.DlnaFields()
            this.DlnaHint()
          } else {
          Column() {
            this.GroupedField({
              label: $r('app.string.webdav_name'),
              value: this.name,
              placeholder: $r('app.string.webdav_name_placeholder'),
              onChange: (value: string): void => {
                this.name = value;
              },
              inputType: InputType.Normal,
              showDivider: false,
              scrollOnFocus: false
            })
          }
          .width('100%')
          .backgroundColor(Theme.WHITE_045)
          .borderRadius(Theme.R_CARD)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .clip(true)

          Column() {
            this.GroupedField({
              label: $r('app.string.webdav_host'),
              value: this.host,
              placeholder: $r('app.string.webdav_host_placeholder'),
              onChange: (value: string): void => {
                this.host = value;
              },
              inputType: InputType.Normal,
              showDivider: true,
              scrollOnFocus: false
            })

            this.GroupedField({
              label: $r('app.string.webdav_port'),
              value: this.portText,
              placeholder: $r('app.string.webdav_port_placeholder'),
              onChange: (value: string): void => {
                this.portText = value;
              },
              inputType: InputType.Number,
              showDivider: true,
              scrollOnFocus: false
            })

            this.GroupedField({
              label: $r('app.string.webdav_path'),
              value: this.rootPath,
              placeholder: $r('app.string.webdav_path_placeholder'),
              onChange: (value: string): void => {
                this.rootPath = value;
              },
              inputType: InputType.Normal,
              showDivider: true,
              scrollOnFocus: false
            })

            this.UrlPreview()
          }
          .width('100%')
          .backgroundColor(Theme.WHITE_045)
          .borderRadius(Theme.R_CARD)
          .border({ width: Theme.HAIRLINE_WIDTH, color: Theme.STROKE })
          .clip(true)

          Column() {
            this.GroupedField({
              label: $r('app.string.webdav_username'),
              value: this.username,
              placeholder: $r('app.string.webdav_username_placeholder'),
              onChange: (value: string): void => {
                this.username = value;
              },
              inputType: InputType.Normal,
              showDivider: true,
              scrollOnFocus: true
            })

            this.GroupedField({
              label: $r('app.string.webdav_password'),
              value: this.password,
              placeholder: this.isEditing()
                ? $r('app.string.webdav_password_keep')
                : $r('app.string.webdav_password_placeholder'),
              onChange: (value: string): void => {
                this.password = value;
              },
              inputType: InputType.Password,
              showDivider: false,
              scrollOnFocus: true
            })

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
          }

          this.ErrorText()
        }
        .width('100%')
        .padding({ top: 12 + this.topInset, bottom: 12 })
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

      this.ButtonRow()
    }
    .width('100%')
    .layoutWeight(1)
  }
}
