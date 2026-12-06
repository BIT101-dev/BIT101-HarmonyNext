import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, it, expect } from '@ohos/hypium';
import fs from '@ohos.file.fs';
import { createTileCache } from '../../../main/ets/services/map/TileCachePlatform';
import { TileNetworkSource } from '../../../main/ets/services/map/TileCacheService';

export default function mapDiskTest() {
  describe('Map disk cache', () => {
    it('rebuilds a reclaimed cache directory and reopens its tile offline', 0, async () => {
      const root = abilityDelegatorRegistry.getAbilityDelegator().getAppContext().cacheDir + '/tile-test-' + Date.now();
      fs.mkdirSync(root);
      const directory = root + '/map_tiles_v1';
      const url = 'https://map.bit101.flwfdd.xyz/tile/1/0/0.png';
      let calls = 0;
      const source: TileNetworkSource = { fetch: async () => {
        calls++;
        return new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10, calls]).buffer;
      } };
      const offline: TileNetworkSource = { fetch: async () => { throw new Error('Unexpected network request'); } };
      try {
        const cache = createTileCache(root, source);
        await cache.get(url);
        fs.rmdirSync(directory);
        await cache.get(url);
        const recovered = await createTileCache(root, offline).get(url);
        expect(calls).assertEqual(2);
        expect(new Uint8Array(recovered)[8]).assertEqual(2);
      } finally {
        fs.rmdirSync(root);
      }
    });
  });
}
