#!/usr/bin/env bash
set -uo pipefail

PROJECT_DIR="${PROJECT_DIR:-$(cd "$(dirname "$0")" && pwd)}"
cd "$PROJECT_DIR"

if [[ -z "${CAPTURE_URL:-}" || -z "${CAPTURE_DIR:-}" ]]; then
  echo "Set CAPTURE_URL and CAPTURE_DIR." >&2
  exit 1
fi

RUNTIME_DIR="${RUNTIME_DIR:-/home/runner/work/_temp/omgithub-runtime}"
PLAYWRIGHT_HOME="$HOME/.local/share/omgithub-playwright"

/usr/bin/time -p mkdir -p "$CAPTURE_DIR" || exit 1

cat > "$RUNNER_TEMP/omgithub-capture-$$.mjs" <<'EOF'
import { createRequire } from 'node:module'
import { readFileSync, mkdirSync } from 'node:fs'
import { join } from 'node:path'

const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const require = createRequire(join(runtime, 'package.json'))
const { chromium } = require('playwright')
const config = JSON.parse(readFileSync(join(runtime, process.platform === 'darwin' ? 'metal.json' : 'linux.json'), 'utf8'))
if (process.platform === 'linux') process.env.DISPLAY ||= ':' + readFileSync(join(runtime, 'display'), 'utf8').trim()

const url = process.env.CAPTURE_URL
const output = process.env.CAPTURE_DIR
mkdirSync(output, { recursive: true })

let browser
try {
  browser = await chromium.launch({ ...config.browser.launchOptions, timeout: 30000 })
  for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
    const page = await browser.newPage({ viewport: { width, height }, isMobile: name === 'mobile' })
    page.setDefaultTimeout(30000)

    const defects = []
    page.on('pageerror', error => defects.push(`Page error: ${error.message}`))
    page.on('console', message => {
      if (message.type() === 'error') defects.push(`Console error: ${message.text()}`)
    })
    page.on('response', response => {
      if (response.status() >= 400) {
        try {
          if (new URL(response.url()).origin === new URL(url).origin) {
            defects.push(`HTTP ${response.status()}: ${response.url()}`)
          }
        } catch {}
      }
    })

    let response
    try {
      response = await page.goto(url, { waitUntil: 'networkidle', timeout: 45000 })
    } catch (error) {
      console.error(`Navigation failed: ${error.message}`)
      process.exitCode = 75
      await page.close()
      break
    }

    if (!response?.ok()) {
      const status = response?.status() || 0
      console.error(`Preview returned HTTP ${status}`)
      process.exitCode = ([408, 429, 500, 502, 503, 504].includes(status) || status === 0) ? 75 : 1
      await page.close()
      break
    }

    await page.locator('body').waitFor({ state: 'visible', timeout: 30000 })
    await page.waitForFunction(() => document.fonts.status === 'loaded', null, { timeout: 30000 })
    await page.waitForTimeout(1500)

    const canvasCount = await page.locator('canvas').count()
    const bodyText = (await page.locator('body').innerText()).trim()
    if (canvasCount === 0 && bodyText.length === 0) {
      defects.push('Rendered page has no visible content')
    }

    await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 })

    if (defects.length) {
      console.error(defects.join('\n'))
      process.exitCode = 1
    }
    await page.close()
  }
} catch (error) {
  console.error(error)
  const infrastructure = error.name === 'TimeoutError' || /browser|chromium|navigation|net::|ECONN|launch/i.test(error.message)
  process.exitCode = infrastructure ? 75 : 1
} finally {
  await browser?.close().catch(error => {
    console.error(`Browser close failed: ${error.message}`)
    process.exitCode ||= 75
  })
}
EOF

/usr/bin/time -p node "$RUNNER_TEMP/omgithub-capture-$$.mjs"
status=$?
/usr/bin/time -p rm -f "$RUNNER_TEMP/omgithub-capture-$$.mjs"
exit "$status"
