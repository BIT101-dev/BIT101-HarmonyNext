const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { createRequire } = require('node:module');
const devEco = process.argv[2] || 'D:/Huawei/DevEco Studio';
const requireTools = createRequire(path.join(devEco, 'tools/ohpm/package.json'));
const ts = requireTools('typescript');
const filename = path.join(__dirname, '../entry/src/main/ets/components/web/WebSessionModel.ts');
const source = ts.transpileModule(fs.readFileSync(filename, 'utf8'), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2020 }
}).outputText;
const moduleFixture = { exports: {} };
vm.runInNewContext(source, { exports: moduleFixture.exports, require: () => ({}) }, { filename });
const build = moduleFixture.exports.buildWebSessionInjectionScript;
const MARKER = 'bit101_native_session';
let count = 0;
function fixture(store = {}, previous = null, origin = 'https://bit101.cn') {
  const values = new Map([['store', JSON.stringify(store)]]);
  if (previous) values.set(MARKER, JSON.stringify(previous));
  const context = vm.createContext({ location: { origin }, window: {}, localStorage: {
    getItem: key => values.get(key) ?? null,
    setItem: (key, value) => values.set(key, value)
  } });
  return {
    values, context,
    run: (token, sid = 'a', loaded = true, revision = 1, url = 'https://bit101.cn/') =>
      vm.runInContext(build({ fakeCookie: token, username: sid, credentialState: 'unavailable' }, 'dark', url, loaded, revision), context),
    store: () => JSON.parse(values.get('store')),
    marker: () => JSON.parse(values.get(MARKER))
  };
}
function test(name, operation) { operation(); count++; console.log('PASS: ' + name); }
const old = { token: 'native-old', sid: 'a' };
test('first native session injects once; a repeated sync never reloads', () => {
  const f = fixture(); assert.equal(f.run('native-old'), 'reload');
  assert.equal(f.run('native-old'), 'none'); assert.equal(f.store().fake_cookie, 'native-old');
});
test('no native session preserves a web-only login before and after a marker exists', () => {
  const f = fixture({ fake_cookie: 'web-login' });
  assert.equal(f.run('', ''), 'none'); assert.equal(f.run('', ''), 'none');
  assert.equal(f.store().fake_cookie, 'web-login');
});
test('web login registration and password reset tokens survive unchanged native session', () => {
  for (const token of ['web-login', 'web-register', 'web-password-reset']) {
    const f = fixture({ fake_cookie: token, other: 42 }, old);
    assert.equal(f.run('native-old'), 'none'); assert.equal(f.store().fake_cookie, token);
    assert.equal(f.store().other, 42); assert.equal(f.store().theme_mode, 'dark');
  }
});
test('a web-rejected token stays absent even after subsequent full page loads', () => {
  const f = fixture({}, old); assert.equal(f.run('native-old'), 'none');
  assert.equal(f.run('native-old'), 'none'); assert.equal(f.store().fake_cookie, undefined);
});
test('same-account renewal defers token and marker updates until explicit refresh', () => {
  const f = fixture({ fake_cookie: 'web-login', draft: 'unsent' }, old);
  f.context.window.form = 'unsent';
  assert.equal(f.run('new-token', 'a', false, 2), 'refresh');
  assert.equal(f.store().fake_cookie, 'web-login'); assert.deepEqual(f.marker(), old);
  assert.equal(f.context.window.form, 'unsent');
  assert.equal(f.run('new-token', 'a', true, 2), 'reload');
  assert.equal(f.store().fake_cookie, 'new-token'); assert.equal(f.store().draft, 'unsent');
  assert.equal(f.run('new-token', 'a', true, 2), 'none');
});
test('same-account renewal applies on the next complete navigation', () => {
  const f = fixture({ fake_cookie: 'native-old' }, old);
  assert.equal(f.run('new-token', 'a', true, 2), 'reload');
  assert.equal(f.store().fake_cookie, 'new-token');
});
test('account replacement applies immediately even while the user has a form', () => {
  const f = fixture({ fake_cookie: 'web-login' }, old);
  assert.equal(f.run('account-b-token', 'b', false, 2), 'reload');
  assert.equal(f.store().fake_cookie, 'account-b-token'); assert.equal(f.marker().sid, 'b');
});
test('native token removal clears the previously owned web token immediately', () => {
  const f = fixture({ fake_cookie: 'web-login' }, old);
  assert.equal(f.run('', 'a', false, 2), 'reload'); assert.equal(f.store().fake_cookie, undefined);
});
test('an older queued injection cannot restore the previous account', () => {
  const f = fixture({ fake_cookie: 'native-old' }, old);
  f.run('new-token', 'b', true, 3);
  assert.equal(f.run('native-old', 'a', true, 2), 'none'); assert.equal(f.store().fake_cookie, 'new-token');
});
test('another tab updating shared storage does not swallow a pending page refresh', () => {
  const f = fixture({ fake_cookie: 'native-old' }, old);
  assert.equal(f.run('new-token', 'a', false, 2), 'refresh');
  f.values.set('store', JSON.stringify({ fake_cookie: 'new-token' }));
  f.values.set(MARKER, JSON.stringify({ token: 'new-token', sid: 'a' }));
  assert.equal(f.run('new-token', 'a', true, 2), 'reload');
});
test('exact origin check blocks late injection after navigation to another origin', () => {
  const f = fixture({ fake_cookie: 'web-login' }, old, 'https://evil.example');
  const before = [...f.values]; assert.equal(f.run('secret'), 'none'); assert.deepEqual([...f.values], before);
});
test('untrusted and lookalike origins never get a credential-bearing script', () => {
  for (const url of ['https://evil.example', 'http://bit101.cn', 'https://bit101.cn.evil.example']) {
    assert.ok(!build({ fakeCookie: 'secret', username: 'a' }, 'light', url).includes('secret'));
  }
});
test('bad storage and markers recover without script errors', () => {
  const f = fixture(); f.values.set('store', '{bad'); f.values.set(MARKER, '[]');
  assert.equal(f.run('new-token'), 'reload'); assert.equal(f.store().fake_cookie, 'new-token');
});
test('special characters are data and cannot execute as source code', () => {
  const f = fixture(); const token = '";window.compromised=true;\\\\\\n\u2028\u2029';
  f.run(token, 'sid"\u2028'); assert.equal(f.store().fake_cookie, token);
  assert.equal(f.context.window.compromised, undefined);
});
console.log('Web session scripts: ' + count + ' passed, 0 failed');
