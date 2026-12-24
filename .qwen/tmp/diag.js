const BASE = 'https://uewystgvlbwarqpswcwx.supabase.co';
const KEY = 'sb_publishable_vOdXaFJiFZU22Hst2sucew_ukaXL66b';
const email = 'e2e-diag-' + Date.now() + '@example.com';
console.log('EMAIL=' + email);
async function api(path, { method = 'GET', token, body, prefer, raw } = {}) {
  const headers = { apikey: KEY };
  if (!raw) headers['Content-Type'] = 'application/json';
  if (token) headers.Authorization = 'Bearer ' + token;
  if (prefer) headers.Prefer = prefer;
  const res = await fetch(BASE + path, { method, headers, body: raw ? body : (body ? JSON.stringify(body) : undefined) });
  return { status: res.status, text: await res.text() };
}
const run = async () => {
  const su = await api('/auth/v1/signup', { method: 'POST', body: { email, password: 'Test123456!', data: { display_name: 'E2E Diag' } } });
  const token = JSON.parse(su.text).access_token;
  const uid = JSON.parse(su.text).user.id;
  console.log('UID=' + uid);
  const del = await api('/rest/v1/rpc/delete_account', { method: 'POST', token, body: {} });
  console.log('delete_account:', del.status, del.text);
  const b = await api('/storage/v1/bucket/card-images', { token });
  console.log('bucket get:', b.status, b.text.slice(0, 300));
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
  const up = await api('/storage/v1/object/card-images/' + uid + '/test.png', { method: 'POST', token, body: png, raw: true });
  console.log('upload:', up.status, up.text.slice(0, 200));
  if (up.status === 200) {
    const rm = await api('/storage/v1/object/card-images/' + uid + '/test.png', { method: 'DELETE', token });
    console.log('remove:', rm.status, rm.text.slice(0, 120));
  }
};
run().catch(e => { console.error(e); process.exit(1); });
