// Serves only synthetic data to the ohosTest module through HDC reverse forwarding.
const http = require('node:http');
const profile = { nickname: 'Fixture user', motto: 'Fixture motto', avatar_mid: 'initial' };
const observed = { commentPages: [], imageOnlyComments: 0, uploads: 0 };
const pages = {
  '/': '<h1>Fixture A</h1><a href="/second.html">Go to B</a>',
  '/second.html': '<h1>Fixture B</h1><input type="file" accept="text/plain" onchange="document.querySelector(&quot;output&quot;).textContent=this.files[0].name"><output></output><p><a href="/sample.txt" download>Download sample</a></p><a href="https://bit101-fixture.invalid/out">External link</a><div style="height:140vh"></div><h2>Scrolled anchor</h2><div style="height:90vh"></div>',
};
http.createServer(async (req, res) => {
  const url = new URL(req.url, 'http://127.0.0.1');
  function send(value, type = 'application/json', code = 200) {
    res.writeHead(code, { 'Content-Type': type + '; charset=utf-8' });
    res.end(type === 'application/json' ? JSON.stringify(value) : value);
  }
  const user = { id: 1, nickname: profile.nickname, motto: profile.motto, create_time: '',
    identity: { id: 0, text: '', color: '' }, avatar: { mid: profile.avatar_mid, url: '', low_url: '' } };
  if (req.method === 'GET' && Object.hasOwn(pages, url.pathname)) {
    return send('<meta name="viewport" content="width=device-width">' + pages[url.pathname], 'text/html');
  }
  if (req.method === 'GET' && url.pathname === '/sample.txt') return send('BIT101 fixture', 'text/plain');
  if (req.headers['fake-cookie'] !== 'fixture-only') return send({}, 'application/json', 403);
  if (url.pathname === '/assertions') return send(observed);
  if (url.pathname === '/posters') return send(Number(url.searchParams.get('page') || 0) > 0 ? [] : [42, 3].map(id => ({
    id, user: { ...user, id }, text: 'local-post-' + id, title: 'local-post-' + id,
    images: [], create_time: '', comment_num: 0, like_num: 0, anonymous: false, public: true,
  })));
  if (url.pathname === '/posters/1') return send({ id: 1, title: 'Local fixture post', text: '公开帖内容的本机测试替身',
    user, images: [], tags: [], create_time: '', comment_num: 4, like_num: 0, anonymous: false, public: true, own: false });
  if (url.pathname === '/reaction/comments') {
    const comment = (id, uid) => ({ id, user: { ...user, id: uid }, text: 'local-comment-' + id, sub: [], images: [],
      create_time: '', update_time: '', obj: 'poster1', own: false });
    if (req.method === 'POST') {
      let body = ''; for await (const part of req) body += part;
      const data = JSON.parse(body);
      if (data.text !== '' || JSON.stringify(data.image_mids) !== '["fixture-avatar"]') return send({}, 'application/json', 400);
      observed.imageOnlyComments++;
      return send({ ...comment(6, 1), text: '', images: [{ mid: 'fixture-avatar', url: '', w: 12, h: 12 }] });
    }
    const page = Number(url.searchParams.get('page') || 0);
    observed.commentPages.push(page);
    return send(page === 0 ? [comment(1, 42), comment(2, 3)] : page === 1 ? [comment(3, 4), comment(4, 5)] : []);
  }
  if (req.method === 'POST' && url.pathname === '/upload/image') {
    const parts = [];
    let size = 0;
    for await (const part of req) { size += part.length; if (size > 65536) return send({}, 'application/json', 413); parts.push(part); }
    const body = Buffer.concat(parts);
    if (!body.includes('name="file"') || !body.includes(Buffer.from([255, 216, 255]))) return send({}, 'application/json', 400);
    observed.uploads++;
    return send({ mid: 'fixture-avatar' });
  }
  if (req.method === 'GET' && url.pathname === '/user/info/0') {
    return send({ user, following_num: 3, follower_num: 7, following: false, follower: false, own: true });
  }
  if (req.method === 'PUT' && url.pathname === '/user/info') {
    let body = '';
    for await (const part of req) { body += part; if (body.length > 4096) return send({}, 'application/json', 413); }
    let data;
    try { data = JSON.parse(body); } catch { return send({}, 'application/json', 400); }
    if (!Object.keys(profile).every(k => typeof data?.[k] === 'string')) return send({}, 'application/json', 400);
    for (const k of Object.keys(profile)) profile[k] = data[k];
    return send({});
  }
  if (url.pathname === '/messages/unread_num') return send({ unread_num: 4 });
  if (url.pathname === '/messages/unread_nums') return send({ like: 1, comment: 1, follow: 1, system: 1 });
  if (url.pathname === '/messages') return send(url.searchParams.has('last_id') ? [] : [{ id: 1,
    from_user: user, obj: 'poster1', text: 'fixture-' + url.searchParams.get('type'), link_obj: 'poster2', update_time: '' }]);
  send({}, 'application/json', 404);
}).listen(19742, '127.0.0.1');
