#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node <<'NODE'
const { createRequire } = require('node:module');
const { join } = require('node:path');

const runtime = join(process.env.HOME, '.local/share/omgithub-playwright');
const runtimeRequire = createRequire(join(runtime, 'package.json'));
const { chromium } = runtimeRequire('playwright');
const url = process.env.CAPTURE_URL;
const output = process.env.CAPTURE_DIR;
const origin = new URL(url).origin;
const elapsed = (label, start) => console.log(`real ${((Date.now() - start) / 1000).toFixed(2)} ${label}`);
const temporary = error => Object.assign(error, { exitCode: 75 });
const defect = message => Object.assign(new Error(message), { exitCode: 1 });

(async () => {
  let browser;
  try {
    const launchStart = Date.now();
    try {
      browser = await chromium.launch({
        executablePath: process.env.CHROMIUM_EXECUTABLE || '/usr/bin/chromium',
        headless: true,
        args: ['--no-sandbox', '--disable-dev-shm-usage']
      });
    } catch (error) {
      throw temporary(error);
    } finally { elapsed('browser-launch', launchStart); }

    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      const pageStart = Date.now();
      let page;
      try { page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 }); }
      catch (error) { throw temporary(error); }
      elapsed(`${name}-page`, pageStart);
      page.setDefaultTimeout(15000);
      const pageErrors = [];
      const badResponses = [];
      page.on('pageerror', error => pageErrors.push(error.message));
      page.on('response', response => {
        try { if (response.status() >= 400 && new URL(response.url()).origin === origin) badResponses.push(`${response.status()} ${response.url()}`); } catch {}
      });

      const navStart = Date.now();
      let response;
      try { response = await page.goto(url, { waitUntil: 'load', timeout: 45000 }); }
      catch (error) { throw temporary(error); }
      elapsed(`${name}-navigation`, navStart);
      if (!response) throw temporary(new Error(`No navigation response for ${url}`));
      if (!response.ok()) {
        const status = response.status();
        throw Object.assign(new Error(`Preview returned HTTP ${status} at ${url}`), { exitCode: [408, 429, 500, 502, 503, 504].includes(status) ? 75 : 1 });
      }

      const contentStart = Date.now();
      try {
        await page.locator('#start').waitFor({ state: 'visible', timeout: 15000 });
        await page.locator('#begin').click({ timeout: 5000 });
        await page.waitForFunction(() => {
          const canvas = document.querySelector('#game');
          if (!canvas || canvas.width < 2 || canvas.height < 2) return false;
          const ctx = canvas.getContext('2d');
          const data = ctx.getImageData(Math.floor(canvas.width / 2), Math.floor(canvas.height / 2), 1, 1).data;
          return data[3] > 0;
        }, { timeout: 10000 });
        await page.evaluate(() => document.fonts.ready);
        await page.waitForTimeout(700);
      } catch (error) {
        throw defect(`Rendered game check failed (${name}): ${error.message}`);
      }
      elapsed(`${name}-render-check`, contentStart);

      const shotStart = Date.now();
      try { await page.screenshot({ path: join(output, `final-${name}.png`), fullPage: false, timeout: 20000 }); }
      catch (error) { throw temporary(error); }
      elapsed(`${name}-screenshot`, shotStart);
      if (pageErrors.length || badResponses.length) {
        throw defect(`Game errors during ${name} capture: ${[...pageErrors, ...badResponses].join('; ')}`);
      }
      const closeStart = Date.now();
      await page.close();
      elapsed(`${name}-close`, closeStart);
    }
  } catch (error) {
    console.error(error);
    process.exitCode = error.exitCode || 1;
  } finally {
    if (browser) {
      const closeStart = Date.now();
      try { await browser.close(); } catch (error) { console.error(error); process.exitCode ||= 75; }
      elapsed('browser-close', closeStart);
    }
  }
})();
NODE
