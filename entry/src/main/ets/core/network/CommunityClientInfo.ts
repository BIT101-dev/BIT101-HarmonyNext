import { bundleManager } from '@kit.AbilityKit';
import { isCommunityRequestUrl } from './AuthRetryHook';

let installedVersion = '';
async function readVersion(): Promise<string> {
  if (!installedVersion) {
    installedVersion = (await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)).versionName;
  }
  return installedVersion;
}

export async function communityClientHeaders(url: string, headers: Record<string, string>,
  version: () => Promise<string> = readVersion): Promise<Record<string, string>> {
  const result: Record<string, string> = {};
  for (const key of Object.keys(headers)) {
    if (!['x-bit101-platform', 'x-bit101-version'].includes(key.toLowerCase())) result[key] = headers[key];
  }
  if (isCommunityRequestUrl(url)) {
    result['X-BIT101-Platform'] = 'harmonyos';
    result['X-BIT101-Version'] = await version();
  }
  return result;
}
