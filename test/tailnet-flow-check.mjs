import { chromium } from 'playwright';
const BASE = 'https://pi0.tailcac4b0.ts.net';
const browser = await chromium.launch();
const ctx = await browser.newContext();
const page = await ctx.newPage();
const t0 = Date.now();
const say = m => console.log(`[${((Date.now()-t0)/1000).toFixed(1)}s]`, m);

// 1) direct /cgi/drupal on a virgin profile
await page.goto(BASE + '/cgi/drupal', { waitUntil: 'domcontentloaded', timeout: 60000 });
say('direct /cgi/drupal -> ' + (await page.evaluate(() => document.body.innerText.slice(0, 80))).replace(/\n/g, ' '));

// 2) proper entry point
await page.goto(BASE + '/drupal.html?profile=farm&install-type=preinstalled&artifact=/assets/farmos-preinstalled.zip', { waitUntil: 'domcontentloaded', timeout: 60000 });
let stage = '';
for (let i = 0; i < 45; i++) {
  await page.waitForTimeout(3000);
  let info = null;
  try { info = await page.evaluate(() => ({ url: location.href, hasLogin: !!document.querySelector('input[name=name]'), body: (document.body?.innerText || '').replace(/\s+/g, ' ').slice(0, 70) })); } catch (e) { continue; }
  const key = info.url + '|' + info.body.slice(0, 40);
  if (key !== stage) { say('STATE ' + info.url + ' :: ' + info.body); stage = key; }
  if (info.hasLogin) break;
}
try {
  await page.fill('input[name=name]', 'admin');
  await page.fill('input[name=pass]', 'admin');
  await page.keyboard.press('Enter');
  await page.waitForTimeout(4000);
  say('after login -> ' + page.url());
  say('body head: ' + (await page.evaluate(() => document.body.innerText.slice(0, 120))).replace(/\n/g, ' '));
} catch (e) { say('login step failed: ' + String(e).slice(0, 100)); }
await page.screenshot({ path: 'tailnet-flow-final.png' });
await browser.close();
