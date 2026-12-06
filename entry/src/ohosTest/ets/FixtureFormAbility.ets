import fs from '@ohos.file.fs';
import EntryFormAbility from '../../main/ets/entryformability/EntryFormAbility';
import { Want } from '@kit.AbilityKit';
import { formBindingData } from '@kit.FormKit';

export default class FixtureFormAbility extends EntryFormAbility {
  onAddForm(want: Want): formBindingData.FormBindingData { return super.onAddForm(want); }
  async onUpdateForm(id: string): Promise<void> { await super.onUpdateForm(id); }
  protected scheduleFilesDir(): string {
    const directory = this.context.cacheDir + '/parity-widget';
    if (!fs.accessSync(directory)) fs.mkdirSync(directory);
    return directory;
  }
}
