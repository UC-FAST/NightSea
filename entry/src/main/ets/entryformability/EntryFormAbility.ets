import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { Logger } from '../common/Logger';
import { FormCardService } from '../service/FormCardService';

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const formId: string = this.readFormId(want);
    if (formId.length > 0) {
      FormCardService.addFormId(this.context, formId);
      const formName: string = this.readFormName(want);
      if (formName.length > 0) {
        FormCardService.recordFormType(this.context, formId, formName);
      }
      FormCardService.repairBackdrop(this.context, formId);
    }
    return FormCardService.createBinding(this.context);
  }

  onFormEvent(formId: string, message: string): void {
    Logger.info('Form', `event ${formId}: ${message}`);
  }

  onRemoveForm(formId: string): void {
    FormCardService.removeFormId(this.context, formId);
  }

  onAcquireFormState(want: Want): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  private readFormId(want: Want): string {
    const parameters: Record<string, Object> | undefined = want.parameters;
    if (parameters === undefined) {
      return '';
    }
    const raw: Object | undefined = parameters['ohos.extra.param.key.form_identity'];
    return typeof raw === 'string' ? raw : '';
  }

  private readFormName(want: Want): string {
    const parameters: Record<string, Object> | undefined = want.parameters;
    if (parameters === undefined) {
      return '';
    }
    const raw: Object | undefined = parameters['ohos.extra.param.key.form_name'];
    return typeof raw === 'string' ? raw : '';
  }
}
