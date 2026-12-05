import { abilityDelegatorRegistry } from '@kit.TestKit';
import { window } from '@kit.ArkUI';
import { describe, it, expect } from '@ohos/hypium';
import { DarkThemeMode } from '../../../main/ets/services/settings/ThemeSettingsModel';
import { getThemeSettingsController } from '../../../main/ets/services/settings/WindowThemeTarget';
import { createThemeSettingsStore } from '../../../main/ets/services/storage/ThemeSettingsStore';

export default function themeRuntimeTest() {
  describe('Actual application theme resources and window policy', () => {
    it('applies light dark and system modes plus orientation policy and preserves persisted values', 0, async () => {
      const ability = await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility();
      const context = ability.context;
      const main = await window.getLastWindow(context);
      const controller = getThemeSettingsController();
      const previous = controller.snapshot();
      const store = createThemeSettingsStore(context);
      try {
        for (const dark of [false, true]) {
          const mode = dark ? DarkThemeMode.Dark : DarkThemeMode.Light;
          await controller.save({ darkThemeMode: mode, autoRotate: dark });
          await new Promise<void>(resolve => setTimeout(resolve, 300));
          expect(main.getPreferredOrientation()).assertEqual(dark ?
            window.Orientation.AUTO_ROTATION_RESTRICTED : window.Orientation.PORTRAIT);
          expect((await store.load()).darkThemeMode).assertEqual(mode);
          expect((await store.load()).autoRotate).assertEqual(dark);
          const manager = main.getUIContext().getHostContext()!.resourceManager;
          const color = manager.getColorByNameSync('ddl_normal');
          expect((color >>> 0).toString(16).toUpperCase()).assertEqual(dark ? 'FF242428' : 'FFFFFFFF');
        }
        await controller.save({ darkThemeMode: DarkThemeMode.System, autoRotate: previous.autoRotate });
        expect((await store.load()).darkThemeMode).assertEqual(DarkThemeMode.System);
      } finally { await controller.save(previous); }
    });
  });
}
