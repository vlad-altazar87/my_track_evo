const BASE = 'https://uewystgvlbwarqpswcwx.supabase.co';
const KEY = 'sb_publishable_vOdXaFJiFZU22Hst2sucew_ukaXL66b';
const email = 'e2e-test-' + Date.now() + '@example.com';
const password = 'Test123456!';
let failures = 0;
function check(name, cond, extra) {
  console.log((cond ? 'PASS' : 'FAIL') + ' | ' + name + (extra ? ' | ' + extra : ''));
  if (!cond) failures++;
}
async function api(path, { method = 'GET', token, body, prefer } = {}) {
  const headers = { apikey: KEY, 'Content-Type': 'application/json' };
  if (token) headers.Authorization = 'Bearer ' + token;
  if (prefer) headers.Prefer = prefer;
  const res = await fetch(BASE + path, { method, headers, body: body ? JSON.stringify(body) : undefined });
  const text = await res.text();
  let json = null; try { json = JSON.parse(text); } catch {}
  return { status: res.status, json, text };
}
const run = async () => {
  // 1. Регистрация
  const su = await api('/auth/v1/signup', { method: 'POST', body: { email, password, data: { display_name: 'E2E Test' } } });
  check('signup', su.status === 200 && !!su.json?.access_token, 'status=' + su.status);
  const token = su.json?.access_token; const uid = su.json?.user?.id;
  if (!token) { console.log('NO TOKEN, abort'); process.exit(1); }
  // 2. Профиль создан триггером
  const prof = await api('/rest/v1/profiles?id=eq.' + uid + '&select=*', { token });
  check('profile trigger', prof.status === 200 && prof.json?.[0]?.display_name === 'E2E Test', JSON.stringify(prof.json));
  // 3. Раздел
  const sec = await api('/rest/v1/sections', { method: 'POST', token, body: { user_id: uid, name: 'Тестовый раздел', position: 0 }, prefer: 'return=representation' });
  check('create section', sec.status === 201 && !!sec.json?.[0]?.id, 'status=' + sec.status);
  const sid = sec.json?.[0]?.id;
  // 4. Карточка в todo
  const card = await api('/rest/v1/cards', { method: 'POST', token, body: { section_id: sid, user_id: uid, title: 'Тестовая карточка', description: 'e2e проверка', status: 'todo', color: 'grey', position: 0 }, prefer: 'return=representation' });
  check('create card + created_at', card.status === 201 && !!card.json?.[0]?.created_at, 'status=' + card.status);
  const cid = card.json?.[0]?.id;
  // 5. Перемещение в done -> done_at
  const done = await api('/rest/v1/cards?id=eq.' + cid, { method: 'PATCH', token, body: { status: 'done', done_at: new Date().toISOString() }, prefer: 'return=representation' });
  check('move to done + done_at', done.status === 200 && !!done.json?.[0]?.done_at);
  // 6. Архив -> archived_at
  const arch = await api('/rest/v1/cards?id=eq.' + cid, { method: 'PATCH', token, body: { archived_at: new Date().toISOString() }, prefer: 'return=representation' });
  check('archive + archived_at', arch.status === 200 && !!arch.json?.[0]?.archived_at);
  // 7. Поиск
  const search = await api('/rest/v1/cards?title=ilike.*Тестовая*&select=id', { token });
  check('search ilike', search.status === 200 && search.json?.length === 1);
  // 8. RLS: без токена чужие данные не видны
  const anon = await api('/rest/v1/cards?select=id');
  check('RLS anon sees nothing', anon.status === 200 && Array.isArray(anon.json) && anon.json.length === 0);
  // 9. Бакет картинок существует
  const bucket = await api('/storage/v1/bucket/card-images', { token });
  check('storage bucket', bucket.status === 200 && bucket.json?.id === 'card-images', 'status=' + bucket.status);
  // 10. Удаление аккаунта через RPC
  const del = await api('/rest/v1/rpc/delete_account', { method: 'POST', token, body: {} });
  check('delete_account RPC', del.status === 200 || del.status === 204, 'status=' + del.status + ' ' + del.text.slice(0, 120));
  // 11. Вход удалённого аккаунта невозможен
  const si = await api('/auth/v1/token?grant_type=password', { method: 'POST', body: { email, password } });
  check('deleted account cannot login', si.status === 400, 'status=' + si.status);
  console.log(failures === 0 ? 'ALL E2E CHECKS PASSED' : failures + ' CHECKS FAILED');
  process.exit(failures === 0 ? 0 : 1);
};
run().catch(e => { console.error('E2E ERROR', e); process.exit(1); });
