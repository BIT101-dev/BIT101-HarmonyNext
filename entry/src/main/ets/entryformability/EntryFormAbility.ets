import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';
import { Logger } from '../utils/Logger';
import { publishScheduleWidgets, registerScheduleWidget } from '../services/schoolSchedule/ScheduleWidgetPublisher';
import { buildScheduleWidgetPayload } from '../services/schoolSchedule/ScheduleWidgetModel';
import { TokenStore } from '../services/storage/tokenStore';

export default class EntryFormAbility extends FormExtensionAbility {
  private logger: Logger = new Logger('EntryFormAbility');

  protected scheduleFilesDir(): string { return this.context.filesDir; }

  onAddForm(want: Want): formBindingData.FormBindingData {
    // The synchronous preview cannot await persisted identity; show an empty deck until checked.
    const payload = buildScheduleWidgetPayload([], null, [], new Date());
    const formId = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] || '');
    if (formId) {
      this.onUpdateForm(formId);
    }
    this.logger.info('[FORM] added, cards=', payload.deck.cards.length, 'focus=', payload.deck.focusIndex);
    return formBindingData.createFormBindingData(payload);
  }

  async onUpdateForm(formId: string): Promise<void> {
    try {
      registerScheduleWidget(this.scheduleFilesDir(), formId);
      TokenStore.setAbilityContext(this.context);
      await publishScheduleWidgets(this.scheduleFilesDir(), undefined, formId);
    } catch (error) {
      this.logger.error('[FORM] update failed:', error);
      try { await formProvider.setFormNextRefreshTime(formId, 5); }
      catch (_) { /* The system periodic schedule remains available. */ }
    }
  }

  async onFormEvent(formId: string, _message: string): Promise<void> {
    await this.onUpdateForm(formId);
  }

  onAcquireFormState(): formInfo.FormState {
    return formInfo.FormState.READY;
  }

  onRemoveForm(formId: string): void {
    try { registerScheduleWidget(this.scheduleFilesDir(), formId, true); }
    catch (error) { this.logger.warn('[FORM] removal registration deferred', error); }
  }
}
