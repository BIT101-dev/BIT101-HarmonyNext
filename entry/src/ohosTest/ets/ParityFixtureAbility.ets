import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { initTokenStore } from '../../main/ets/services/storage/tokenStore';
import { initializeGallerySettings } from '../../main/ets/services/storage/GallerySettingsStore';
import { initSystemCalendarService } from '../../main/ets/services/systemCalendar/SystemCalendarService';
import { Logger } from '../../main/ets/utils/Logger';

export default class ParityFixtureAbility extends UIAbility {
  async onWindowStageCreate(stage: window.WindowStage): Promise<void> {
    initTokenStore(this.context);
    Logger.configure(true);
    initSystemCalendarService(this.context);
    await initializeGallerySettings(this.context);
    stage.loadContent('pages/ParityFixture');
  }
}
