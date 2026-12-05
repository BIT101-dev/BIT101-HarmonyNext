import { CredentialStore } from './LoginRefreshCoordinator';
import { md5HexLower } from './encryptPassword';

/** Call only after /user/login has confirmed this password. */
export async function applyCommunityCredentialChoice(store: CredentialStore, save: boolean,
  username: string, password: string): Promise<void> {
  if (save) await store.save({ username, password: md5HexLower(password) });
  else await store.clear();
}
