import { chromium } from 'playwright';
const BASE = process.env.BASE || 'http://localhost:8381';
const browser = await chromium.launch();
const page = await (await browser.newContext()).newPage();
await page.addInitScript(() => {
  try {
    const ch = new BroadcastChannel('drupal-cgi-worker');
    ch.addEventListener('message', e => {
      if (e.data && e.data.action === 'debug-log') {
        const cur = sessionStorage.getItem('ocdbg');
        sessionStorage.setItem('ocdbg', (cur ? cur + '||' : '') + String(e.data.data));
      }
    });
  } catch (e) { /* no-op */ }
});
await page.goto(BASE + '/drupal.html?profile=farm&install-type=preinstalled&artifact=/assets/farmos-preinstalled.zip', { waitUntil: 'domcontentloaded', timeout: 60000 });
for (let i = 0; i < 30; i++) { await page.waitForTimeout(3000); const u = await page.evaluate(() => location.href).catch(() => ''); if (/\/cgi\/drupal\/?$/.test(u) || u.includes('/user/login')) break; } console.log('[URL]', await page.evaluate(() => location.href).catch(() => '?')); console.log('[TXT]', (await page.evaluate(() => document.body ? document.body.innerText.slice(0, 120) : '').catch(() => '?')).replace(/\n/g, ' '));
for (const p of ['/cgi/drupal/', '/cgi/drupal/oc.php', '/cgi/drupal/user/login']) {
  const r = await page.evaluate(async (path) => { const r = await fetch(path, { credentials: 'include' }); const t = await r.text(); return r.status + ' :: ' + t.slice(0, 160); }, p).catch(e => 'EVAL ' + e);
  console.log('[SVC]', p, '->', String(r).slice(0, 220));
}
console.log('[OCDBG]', await page.evaluate(() => sessionStorage.getItem('ocdbg')).catch(() => 'eval fail'));
await browser.close();