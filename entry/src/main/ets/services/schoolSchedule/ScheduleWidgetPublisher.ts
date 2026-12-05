import { formBindingData, formProvider } from '@kit.FormKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import fs from '@ohos.file.fs';
import { readScheduleIdentity, replaceScheduleText, acquireScheduleLease, withScheduleLease } from './ScheduleAccess';
import { deliverScheduleWidgets } from './ScheduleWidgetDelivery';
import { authenticationSession } from '../auth/AuthenticationSession';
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
  const lease = acquireScheduleLease(filesDir);
  try {
    const ids = registeredFormIds(filesDir).filter(id => id !== formId);
    if (!remove && formId.length > 0) ids.push(formId);
    replaceScheduleText(filesDir + '/schedule_widget_ids.json', JSON.stringify(ids));
  } finally { lease.close(); }
}

export function loadScheduleWidgetPayload(filesDir: string, owner: string | null = null): ScheduleWidgetPayload {
  const store = new ScheduleLocalStore({ filesDir });
  const snapshot = store.loadOwnedSnapshot(owner);
  const info = snapshot.info;
  const times = new PeriodTimesStore({ filesDir }).load();
  return buildScheduleWidgetPayload(snapshot.courses, info && snapshot.coursesTerm === info.term ? info : null,
    times, new Date());
}

// The same file lease is used by schedule writes, identity changes and independent extension updates.
export async function publishScheduleWidgets(filesDir: string, assertActive?: () => Promise<void>,
  onlyFormId?: string, leaseAlreadyHeld: boolean = false): Promise<void> {
  const revision = authenticationSession.current();
  const publish = async (): Promise<void> => {
    const identity = readScheduleIdentity(filesDir);
    if (!identity) throw new Error('卡片账号尚未初始化，请打开应用后重试');
    const store = new ScheduleLocalStore({ filesDir });
    let unreadable = false;
    const check = async (): Promise<void> => {
      authenticationSession.assertCurrent(revision);
      if (assertActive) await assertActive();
      if (JSON.stringify(readScheduleIdentity(filesDir)) !== JSON.stringify(identity)) throw new Error('卡片账号已改变');
    };
    const result = await deliverScheduleWidgets({
      ids: async () => {
        const ids = onlyFormId ? [onlyFormId] : registeredFormIds(filesDir);
        if (!onlyFormId && deviceInfo.sdkApiVersion >= 20) {
          const forms = await formProvider.getPublishedRunningFormInfos();
          for (const form of forms) {
            if (form.abilityName === 'EntryFormAbility' && ids.indexOf(form.formId) < 0) ids.push(form.formId);
          }
        }
        return ids;
      },
      stamp: async () => {
        try {
          return JSON.stringify([readScheduleIdentity(filesDir), store.snapshotStamp(),
            fs.accessSync(filesDir + '/period_times.json') ? fs.readTextSync(filesDir + '/period_times.json') : '']);
        } catch (_) { return JSON.stringify([readScheduleIdentity(filesDir), 'unreadable']); }
      },
      payload: () => {
        try { return loadScheduleWidgetPayload(filesDir, identity.owner); }
        catch (_) {
          unreadable = true;
          return buildScheduleWidgetPayload([], null, [], new Date());
        }
      },
      update: async (id, payload) => { await formProvider.updateForm(id, formBindingData.createFormBindingData(payload)); },
      schedule: async (id, minutes) => { await formProvider.setFormNextRefreshTime(id, minutes); },
      assertActive: check,
    });
    if (result.failed.length) throw new Error('部分桌面卡片更新失败，请重试卡片');
    if (unreadable) throw new Error('课表不可读取，卡片已清空，请重新同步课表');
  };
  const locked = async (): Promise<void> => {
    if (leaseAlreadyHeld) await publish();
    else await withScheduleLease(filesDir, publish);
  };
  if (assertActive) await locked();
  else await authenticationSession.serialize(locked);
}
