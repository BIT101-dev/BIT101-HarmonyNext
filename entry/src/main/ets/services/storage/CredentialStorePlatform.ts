import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { CredentialBackend, CredentialCodec, SecureCredentialStore } from './SecureCredentialStore';
import { HuksCredentialCipher } from './HuksCredentialCipher';

class Utf8CredentialCodec implements CredentialCodec {
  encode(value: string): Uint8Array { return new util.TextEncoder().encodeInto(value); }
  decode(value: Uint8Array): string { return util.TextDecoder.create('utf-8').decodeToString(value); }
}
/** Cache directory is excluded from application backup; eviction requires a new login. */
class LocalCredentialBackend implements CredentialBackend {
  private path: string;
  constructor(context: common.Context, filename: string = 'secure-credentials-v1.json') {
    this.path = context.cacheDir + '/' + filename;
  }
  async read(): Promise<string> {
    if (!fileIo.accessSync(this.path)) return '';
    return fileIo.readTextSync(this.path);
  }
  async write(encrypted: string): Promise<void> {
    const temporary = this.path + '.tmp';
    const file = fileIo.openSync(temporary, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
    try {
      const bytes = new util.TextEncoder().encodeInto(encrypted);
      if (fileIo.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) throw new Error('安全凭据写入不完整');
      fileIo.fsyncSync(file.fd);
    } finally { fileIo.closeSync(file); }
    fileIo.renameSync(temporary, this.path);
  }
  async remove(): Promise<void> {
    if (fileIo.accessSync(this.path)) fileIo.unlinkSync(this.path);
    if (fileIo.accessSync(this.path + '.tmp')) fileIo.unlinkSync(this.path + '.tmp');
  }
}
let sharedStore: SecureCredentialStore | null = null;
let communityStore: SecureCredentialStore | null = null;
export function initializeCredentialStore(context: common.Context): void {
  createSecureCredentialStore(context);
  createCommunityCredentialStore(context);
}
export async function clearSavedCredentials(): Promise<void> {
  let failed = false;
  try { if (sharedStore) await sharedStore.clear(); } catch (_) { failed = true; }
  try { if (communityStore) await communityStore.clear(); } catch (_) { failed = true; }
  if (failed) throw new Error('部分安全凭据清理失败');
}

/** Stores only a verified community password digest; never the school password. */
export function createCommunityCredentialStore(context: common.Context): SecureCredentialStore {
  if (!communityStore) communityStore = new SecureCredentialStore(
    new LocalCredentialBackend(context, 'secure-community-digest-v1.json'),
    new HuksCredentialCipher(), new Utf8CredentialCodec());
  return communityStore;
}
export function createSecureCredentialStore(context: common.Context): SecureCredentialStore {
  if (!sharedStore) sharedStore = new SecureCredentialStore(new LocalCredentialBackend(context), new HuksCredentialCipher(), new Utf8CredentialCodec());
  return sharedStore;
}
