// Timing probe: how fast does the preinstalled artifact boot in a fresh
// browser, and how fast are warm repeat requests? Reports wall-clock ms.
import { chromium } from 'playwright';

const BASE = process.env.BASE || 'http://localhost:8380';
const URL = BASE + '/drupal.html?profile=farm&install-type=preinstalled&artifact=/assets/farmos-preinstalled.zip';

const browser = await chromium.launch({ args: ['--disable-dev-shm-usage'] });
const ctx = await browser.newContext({ viewport: { width: 1280, height: 900 } });
const page = await ctx.newPage();

const t0 = Date.now();
await page.goto(URL, { waitUntil: 'domcontentloaded', timeout: 60_000 });
let first = null;
while (Date.now() - t0 < 10 * 60_000) {
  const url = await page.evaluate(() => location.href).catch(() => 'about:blank');
  if (url.includes('/cgi/')) { first = Date.now(); break; }
  await page.waitForTimeout(250);
}
console.log(`first load (download+extract+boot+login): ${((first || Date.now()) - t0) / 1000}s`);
await page.waitForTimeout(2000);

for (const [label, path] of [['home', ''], ['home#2', ''], ['admin', 'admin'], ['admin#2', 'admin'], ['admin#3', 'admin']]) {
  const t = Date.now();
  await page.goto(BASE + '/cgi/drupal' + (path ? '/' + path : ''), { waitUntil: 'domcontentloaded', timeout: 180_000 });
  await page.waitForTimeout(300);
  console.log(`${label}: ${Date.now() - t}ms`);
}
await browser.close();