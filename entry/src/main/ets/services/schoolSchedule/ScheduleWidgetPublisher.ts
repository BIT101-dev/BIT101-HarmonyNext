import { formBindingData, formProvider } from '@kit.FormKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import fs from '@ohos.file.fs';
import { TokenStore } from '../storage/tokenStore';
import { authenticationSession } from '../auth/AuthenticationSession';
import { Logger } from '../../utils/Logger';
import { PeriodTimesStore } from '../jw/periodTimesStore';
import { ScheduleLocalStore } from './ScheduleLocalStore';
import { buildScheduleWidgetPayload, ScheduleWidgetPayload } from './ScheduleWidgetModel';

function registeredFormIds(filesDir: string): string[] {
  try {
    const value = JSON.parse(fs.readTextSync(filesDir + '/schedule_widget_ids.json')) as Object;
    return Array.isArray(value) ? value.filter((id: Object) => typeof id === 'string') as string[] : [];
  } catch (_) { return []; }
}

export function registerScheduleWidget(filesDir: string, formId: string, remove: boolean = false): void {
  const ids = registeredFormIds(filesDir).filter(id => id !== formId);
  if (!remove && formId.length > 0) ids.push(formId);
  const file = fs.openSync(filesDir + '/schedule_widget_ids.json', fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
  try { fs.writeSync(file.fd, JSON.stringify(ids)); } finally { fs.closeSync(file); }
}

export function loadScheduleWidgetPayload(filesDir: string, owner: string | null = null): ScheduleWidgetPayload {
  const store = new ScheduleLocalStore({ filesDir });
  const snapshot = store.loadOwnedSnapshot(owner);
  const info = snapshot.info;
  const times = new PeriodTimesStore({ filesDir }).load();
  return buildScheduleWidgetPayload(snapshot.courses, info && snapshot.coursesTerm === info.term ? info : null,
    times, new Date());
}

// Persist IDs so systems before API 20 can also update cards after a course sync.
export async function publishScheduleWidgets(filesDir: string, assertActive?: () => Promise<void>, onlyFormId?: string): Promise<void> {
  const logger = new Logger('EntryFormAbility');
  const revision = authenticationSession.current();
  const publish = async (): Promise<void> => {
    authenticationSession.assertCurrent(revision);
    const identity = new TokenStore();
    const owner = await identity.getUsername();
    const check = async (): Promise<void> => {
      authenticationSession.assertCurrent(revision);
      if (assertActive) await assertActive();
      if (await identity.getUsername() !== owner) throw new Error('卡片账号已改变');
      authenticationSession.assertCurrent(revision);
    };
    const ids = onlyFormId ? [onlyFormId] : registeredFormIds(filesDir);
    if (!onlyFormId && deviceInfo.sdkApiVersion >= 20) {
      const forms = await formProvider.getPublishedRunningFormInfos();
      for (const form of forms) {
        if (form.abilityName === 'EntryFormAbility' && ids.indexOf(form.formId) < 0) ids.push(form.formId);
      }
    }
    if (ids.length === 0) return;
    await check();
    const payload = loadScheduleWidgetPayload(filesDir, owner);
    const binding = formBindingData.createFormBindingData(payload);
    for (const formId of ids) {
      await check();
      try {
        await formProvider.updateForm(formId, binding);
        await check();
        try { await formProvider.setFormNextRefreshTime(formId, payload.refreshMinutes); }
        catch (error) { logger.warn('[FORM] using periodic refresh:', error); }
      } catch (error) {
        logger.warn('[FORM] skipped unavailable card:', error);
      }
    }
    logger.info('[FORM] published cached schedule, count=', ids.length);
  };
  try {
    // ScheduleSync already holds this lock; lifecycle/extension refreshes acquire it here.
    if (assertActive) await publish();
    else await authenticationSession.serialize(publish);
  } catch (error) {
    logger.warn('[FORM] publish deferred to scheduled refresh:', error);
  }
}
