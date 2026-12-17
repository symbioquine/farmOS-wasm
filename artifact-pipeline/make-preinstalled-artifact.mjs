// Generate a PREINSTALLED farmOS artifact: install the farm profile in a
// throwaway browser, then use the harness's own export action (export.phpcode
// zips /persist/<flavor>) to capture the installed site tree as a zip.
// That zip, served as the artifact with ?install-type=preinstalled, lets a
// fresh browser boot an existing site instead of running the installer.
import { chromium } from 'playwright';

const BASE = process.env.BASE || 'http://localhost:8380';
const OUT = process.env.OUT || '/tmp/preinstalled/farmos-preinstalled.zip';

const browser = await chromium.launch({ args: ['--disable-dev-shm-usage'] });
const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 }, acceptDownloads: true });
const page = await ctx.newPage();

const t0 = Date.now();
console.log('installing farm profile...');
await page.goto(BASE + '/drupal.html?profile=farm', { waitUntil: 'domcontentloaded', timeout: 60_000 });
let ready = false;
while (Date.now() - t0 < 10 * 60_000) {
  const url = await page.evaluate(() => location.href).catch(() => 'about:blank');
  if (url.includes('/cgi/')) { ready = true; break; }
  await page.waitForTimeout(2000);
}
if (!ready) { console.error('FAILED: no redirect'); process.exit(1); }
console.log(`installed in ${Math.round((Date.now() - t0) / 1000)}s; exporting...`);
// The control page (with the export button) is replaced by the site after
// install; go back to it — the existing /persist/<flavor> puts trial-manager
// into existing_session mode, which renders Resume/New/Download buttons.
await page.goto(BASE + '/drupal.html?profile=farm', { waitUntil: 'domcontentloaded', timeout: 60_000 });
await page.waitForSelector('#export', { timeout: 60_000 });

const [download] = await Promise.all([
  page.waitForEvent('download', { timeout: 300_000 }),
  page.click('#export'),
]);
await download.saveAs(OUT);
console.log('saved', OUT, 'suggested:', download.suggestedFilename());
await browser.close();