import fs from '@ohos.file.fs';
import util from '@ohos.util';

export interface ScheduleIdentity { owner: string | null; epoch: string; }
export interface ScheduleFileLease { close(): void; }

function root(filesDir: string): string {
  const parent = filesDir + '/bit101';
  if (!fs.accessSync(parent)) fs.mkdirSync(parent);
  const directory = parent + '/school_schedule';
  if (!fs.accessSync(directory)) fs.mkdirSync(directory);
  return directory;
}
export function acquireScheduleLease(filesDir: string): ScheduleFileLease {
  const file = fs.openSync(root(filesDir) + '/access.lock', fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE);
  try { file.tryLock(true); } catch (_) { fs.closeSync(file); throw new Error('课表或卡片正在更新，请稍后重试'); }
  let closed = false;
  return { close: (): void => {
    if (closed) return;
    closed = true;
    try { file.unlock(); } finally { fs.closeSync(file); }
  } };
}
export async function withScheduleLease<T>(filesDir: string, operation: () => Promise<T>): Promise<T> {
  const deadline = Date.now() + 5000;
  let lease: ScheduleFileLease;
  while (true) {
    try { lease = acquireScheduleLease(filesDir); break; }
    catch (error) {
      if (Date.now() >= deadline) throw error;
      await new Promise<void>(resolve => setTimeout(resolve, 30));
    }
  }
  try { return await operation(); } finally { lease.close(); }
}
export function replaceScheduleText(path: string, text: string): void {
  const bytes = new util.TextEncoder().encodeInto(text);
  const temporary = path + '.tmp';
  const file = fs.openSync(temporary, fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.READ_WRITE);
  try {
    if (fs.writeSync(file.fd, bytes.buffer) !== bytes.byteLength) throw new Error('课表写入不完整');
    fs.fsyncSync(file.fd);
  } finally { fs.closeSync(file); }
  fs.renameSync(temporary, path);
}
export function readScheduleIdentity(filesDir: string): ScheduleIdentity | null {
  const path = root(filesDir) + '/identity-v1.json';
  if (!fs.accessSync(path)) return null;
  const value = JSON.parse(fs.readTextSync(path)) as ScheduleIdentity;
  if (!value || (value.owner !== null && typeof value.owner !== 'string') || typeof value.epoch !== 'string') {
    throw new Error('课表账号记录损坏，请重新连接校园账号');
  }
  return value;
}
export function writeScheduleIdentity(filesDir: string, owner: string | null): void {
  const identity: ScheduleIdentity = { owner, epoch: String(Date.now()) + '-' + String(Math.random()) };
  replaceScheduleText(root(filesDir) + '/identity-v1.json', JSON.stringify(identity));
}
