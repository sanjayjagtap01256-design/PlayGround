#!/usr/bin/env bash
set -euo pipefail

: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to an output directory}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const fs = require('node:fs');
const path = require('node:path');
const { createRequire } = require('node:module');
const runtime = path.join(process.env.HOME, '.local/share/omgithub-playwright');
const runtimeRequire = createRequire(path.join(runtime, 'package.json'));
const { chromium } = runtimeRequire('playwright');
const configPath = path.join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json');
const config = JSON.parse(fs.readFileSync(configPath, 'utf8'));
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + fs.readFileSync(path.join(runtime, 'display'), 'utf8').trim();
const url = process.argv[2];
const output = path.resolve(process.argv[3]);
const transientStatus = new Set([408, 429, 500, 502, 503, 504]);
const isTransientNavigation = error => /timeout|net::ERR_|ECONN|ENOTFOUND|EAI_AGAIN|browser.*(closed|disconnected)|target.*closed/i.test(String(error?.message || error));
let browser;
let exitCode = 0;
(async () => {
  try {
    try {
      browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 });
    } catch (error) {
      error.exitCode = 75;
      throw error;
    }
    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      let page;
      try {
        page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 });
      } catch (error) {
        error.exitCode = 75;
        throw error;
      }
      const pageErrors = [];
      const failedResponses = [];
      page.on('pageerror', error => pageErrors.push(error.message));
      page.on('response', response => {
        if (response.status() >= 400 && new URL(response.url()).origin === new URL(url).origin) {
          failedResponses.push(`HTTP ${response.status()} ${response.url()}`);
        }
      });
      let response;
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 });
      } catch (error) {
        error.exitCode = isTransientNavigation(error) ? 75 : 1;
        throw error;
      }
      if (!response || !response.ok()) {
        const status = response?.status();
        const error = new Error(`Preview navigation returned HTTP ${status ?? 'no response'} (${url})`);
        error.exitCode = !response || transientStatus.has(status) ? 75 : 1;
        throw error;
      }
      await page.locator('body').waitFor({ state: 'visible', timeout: 15000 });
      try {
        await page.waitForFunction(() => {
          const canvas = document.querySelector('canvas');
          return !!canvas && canvas.width > 0 && canvas.height > 0 && canvas.getBoundingClientRect().width > 0;
        }, { timeout: 30000 });
      } catch (error) {
        throw new Error(`Rendered game canvas did not appear in ${name} view: ${error.message}`);
      }
      await page.waitForTimeout(1800);
      const rendering = await page.evaluate(() => {
        const canvas = document.querySelector('canvas');
        return { width: canvas?.width || 0, height: canvas?.height || 0, text: document.body.innerText.trim() };
      });
      if (!rendering.width || !rendering.height) throw new Error(`Canvas is empty in ${name} view`);
      if (pageErrors.length) throw new Error(`Browser rendering error in ${name} view: ${pageErrors.join('; ')}`);
      if (failedResponses.length) throw new Error(`App resource failed in ${name} view: ${failedResponses.join('; ')}`);
      await page.screenshot({ path: path.join(output, `final-${name}.png`), timeout: 30000 });
      console.log(`Captured ${name}: ${rendering.width}x${rendering.height}${rendering.text ? `; visible text: ${rendering.text.slice(0, 100)}` : ''}`);
      await page.close();
    }
  } catch (error) {
    console.error(error);
    exitCode = error.exitCode || (isTransientNavigation(error) ? 75 : 1);
  } finally {
    if (browser) {
      try { await browser.close(); }
      catch (error) { console.error(`Could not close capture browser: ${error.message}`); if (!exitCode) exitCode = 75; }
    }
  }
})();
process.on('beforeExit', () => { process.exitCode = exitCode; });
NODE
