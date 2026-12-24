const BASE = 'https://uewystgvlbwarqpswcwx.supabase.co';
const KEY = 'sb_publishable_vOdXaFJiFZU22Hst2sucew_ukaXL66b';
const run = async () => {
  const si = await fetch(BASE + '/auth/v1/token?grant_type=password', {
    method: 'POST', headers: { apikey: KEY, 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: 'e2e-diag-1798131162964@example.com', password: 'Test123456!' }),
  });
  const sj = await si.json();
  if (!sj.access_token) { console.log('signin failed', si.status, JSON.stringify(sj).slice(0, 200)); return; }
  const uid = sj.user.id;
  const png = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==', 'base64');
  const up = await fetch(BASE + '/storage/v1/object/card-images/' + uid + '/check.png', {
    method: 'POST', headers: { apikey: KEY, Authorization: 'Bearer ' + sj.access_token, 'Content-Type': 'image/png' }, body: png,
  });
  console.log('upload:', up.status);
  const rm = await fetch(BASE + '/storage/v1/object/card-images/' + uid + '/check.png', {
    method: 'DELETE', headers: { apikey: KEY, Authorization: 'Bearer ' + sj.access_token },
  });
  console.log('delete:', rm.status, (await rm.text()).slice(0, 150));
};
run().catch(e => console.error(e));
