import fs from '@ohos.file.fs';
import { common } from '@kit.AbilityKit';
import { ScheduleLocalStore } from '../../../main/ets/services/schoolSchedule/ScheduleLocalStore';
import { CourseScheduleItem } from '../../../main/ets/services/schoolSchedule/ScheduleModels';
import { withScheduleLease, writeScheduleIdentity } from '../../../main/ets/services/schoolSchedule/ScheduleAccess';
import { publishScheduleWidgets, registerScheduleWidget } from '../../../main/ets/services/schoolSchedule/ScheduleWidgetPublisher';

@Entry
@Component
struct WidgetFixture {
  @State private status: string = '';
  private async widgetFixture(revoke: boolean): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const directory = ctx.cacheDir + '/parity-widget';
    if (!fs.accessSync(directory)) fs.mkdirSync(directory);
    const now = new Date();
    const first = new Date(now.getFullYear(), now.getMonth(), now.getDate() - ((now.getDay() + 6) % 7));
    const iso = first.getFullYear() + '-' + String(first.getMonth() + 1).padStart(2, '0') + '-' + String(first.getDate()).padStart(2, '0');
    const term = '2026-2027-1';
    const courses: CourseScheduleItem[] = [1, 3, 5].map((start: number, index: number): CourseScheduleItem => ({
      id: 'widget-fixture-' + index, term, weekday: now.getDay() || 7, weeks: '[1]',
      name: '合成课程' + (index + 1), teacher: 'fixture', classroom: '测试教室' + index, description: '',
      startSection: start, endSection: start + 1, campus: '', number: '', credit: 1.5, hour: 2, type: '', category: '', department: ''
    }));
    try {
      await withScheduleLease(directory, async () => {
        writeScheduleIdentity(directory, revoke ? null : 'widget-fixture');
      });
      if (!revoke) new ScheduleLocalStore({ filesDir: directory }).saveSnapshot({
        schema: 1, owner: 'widget-fixture', coursesTerm: term, info: { term, firstDayISO: iso }, courses, exams: []
      });
      await withScheduleLease(directory, async () => {
        await publishScheduleWidgets(directory, async () => {}, undefined, true);
      });
      this.status = revoke ? '测试卡片身份已撤销' : '测试卡片三课程已保存';
    } catch (error) { this.status = (error as Error).message; }
  }
  private async retryFixture(fail: boolean): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const directory = ctx.cacheDir + '/parity-widget';
    registerScheduleWidget(directory, '1', !fail);
    try {
      await publishScheduleWidgets(directory);
      this.status = '测试卡片重试成功';
    } catch (error) { this.status = (error as Error).message; }
  }
  private cleanupFixture(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const directory = ctx.cacheDir + '/parity-widget';
    for (const name of ['schedule_widget_ids.json', 'bit101/school_schedule/identity-v1.json',
      'bit101/school_schedule/snapshot-v1.json', 'bit101/school_schedule/snapshot-v1.backup.json',
      'bit101/school_schedule/access.lock']) {
      const path = directory + '/' + name;
      if (fs.accessSync(path)) fs.unlinkSync(path);
    }
    this.status = '测试卡片数据已清理';
  }
  build() {
    Column({ space: 15 }) {
      Text(this.status)
      Button('卡片课表').onClick(() => { this.widgetFixture(false); })
      Button('卡片退出').onClick(() => { this.widgetFixture(true); })
      Button('卡片失败').onClick(() => { this.retryFixture(true); })
      Button('卡片重试').onClick(() => { this.retryFixture(false); })
      Button('卡片清理').onClick(() => { this.cleanupFixture(); })
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
  }
}
