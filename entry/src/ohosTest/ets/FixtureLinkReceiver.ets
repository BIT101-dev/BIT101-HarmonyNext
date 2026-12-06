import { UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

export default class FixtureLinkReceiver extends UIAbility {
  onCreate(want: Want): void { AppStorage.setOrCreate('fixtureReceivedUri', want.uri ?? ''); }
  onNewWant(want: Want): void { this.onCreate(want); }
  onWindowStageCreate(stage: window.WindowStage): void { stage.loadContent('pages/FixtureReceipt'); }
}
