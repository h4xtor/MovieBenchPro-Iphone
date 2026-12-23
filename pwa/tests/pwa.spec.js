import { test, expect } from '@playwright/test';
import fs from 'node:fs';
import path from 'node:path';

const FIXTURES = process.env.MBP_FIXTURES_DIR
  ? path.resolve(process.env.MBP_FIXTURES_DIR)
  : path.resolve('..', 'fixtures');

const HIGH_1252 = [
  0x20ac, 0xfffd, 0x201a, 0x0192, 0x201e, 0x2026, 0x2020, 0x2021,
  0x02c6, 0x2030, 0x0160, 0x2039, 0x0152, 0xfffd, 0x017d, 0xfffd,
  0xfffd, 0x2018, 0x2019, 0x201c, 0x201d, 0x2022, 0x2013, 0x2014,
  0x02dc, 0x2122, 0x0161, 0x203a, 0x0153, 0xfffd, 0x017e, 0x0178,
];

function origin() {
  return new URL(String(test.info().project.use.baseURL)).origin;
}

function fixtureUrl(name) {
  return `${origin()}/fixtures/${name}`;
}

function fixtureFile(name) {
  return path.join(FIXTURES, name);
}

function decodeFixture(name) {
  const bytes = fs.readFileSync(fixtureFile(name));
  if (name.includes('utf16')) return bytes.toString('utf16le').replace(/^\uFEFF/, '');
  if (name.includes('1252')) {
    let out = '';
    for (const byte of bytes) {
      out += String.fromCharCode(byte < 0x80 || byte > 0x9f ? byte : HIGH_1252[byte - 0x80]);
    }
    return out.replace(/^\uFEFF/, '');
  }
  return bytes.toString('utf8').replace(/^\uFEFF/, '');
}

function firstCue(name) {
  const text = decodeFixture(name)
    .replace(/\r\n?/g, '\n')
    .replace(/^\uFEFF/, '');
  for (const block of text.split(/\n[ \t]*\n(?:[ \t]*\n)*/)) {
    const lines = block.split('\n').map((line) => line.trim());
    const index = lines.findIndex((line) => line.includes('-->'));
    if (index < 0) continue;
    const stamp = /(\d+):(\d{2}):(\d{2})[.,](\d{1,3})/.exec(lines[index]);
    if (!stamp) continue;
    const startMs = (Number(stamp[1]) * 60 + Number(stamp[2])) * 60000
      + Number(stamp[3]) * 1000 + Number(stamp[4].padEnd(3, '0'));
    const cueText = lines.slice(index + 1).join('\n').trim();
    if (cueText) return { startMs, text: cueText };
  }
  throw new Error(`No cue in ${name}`);
}

async function openPlayerWithClip(page) {
  await page.goto('/pwa/');
  await page.getByTestId('bibliotek.linkfelt').fill(fixtureUrl('ur.mp4'));
  await page.getByTestId('bibliotek.importlink').click();
  await expect(page.getByTestId('skaerm.spiller')).toBeVisible();
  await page.waitForFunction(() => document.getElementById('video').readyState >= 1, null, {
    timeout: 20000,
  });
}

async function loadSubtitles(page, name) {
  await page.getByTestId('tekst.import').click();
  await page.locator('#tekst-fil').setInputFiles(fixtureFile(name));
  await expect(page.getByTestId('tekst.besked')).toContainText('Tekst indlæst');
}

async function seekTo(page, ms) {
  await page.evaluate((value) => {
    const video = document.getElementById('video');
    video.currentTime = value / 1000;
    video.dispatchEvent(new Event('timeupdate'));
  }, ms);
}

test('forsiden indlæser med dansk tom-tilstand', async ({ page }) => {
  await page.goto('/pwa/');
  await expect(page.getByTestId('skaerm.bibliotek')).toBeVisible();
  await expect(page.getByTestId('bibliotek.tom')).toBeVisible();
  await expect(page.getByTestId('bibliotek.tom')).toContainText('Ingen film endnu');
  await expect(page.getByTestId('bibliotek.importvideo')).toBeVisible();
  await expect(page.getByTestId('bibliotek.importlink')).toBeVisible();
  await expect(page.locator('[data-testid="spiller.airplay"]')).toBeHidden();
  await expect(page.locator('text=Chromecast')).toHaveCount(0);
});

test('manifestet indlæses med display standalone', async ({ page, request }) => {
  await page.goto('/pwa/');
  const response = await request.get('/pwa/manifest.webmanifest');
  expect(response.ok()).toBeTruthy();
  const manifest = await response.json();
  expect(manifest.display).toBe('standalone');
  expect(manifest.background_color).toBe('#08090F');
  expect(manifest.theme_color).toBe('#08090F');
  expect(Array.isArray(manifest.icons)).toBeTruthy();
  expect(manifest.icons.length).toBeGreaterThanOrEqual(3);
});

test('service worker registreres og cacher app-skallet', async ({ page }) => {
  await page.goto('/pwa/');
  const registered = await page.evaluate(async () => {
    const registration = await navigator.serviceWorker.register('./sw.js');
    await navigator.serviceWorker.ready;
    return Boolean(registration.active);
  });
  expect(registered).toBe(true);
  await page.reload();
  await expect.poll(() => page.evaluate(() => Boolean(navigator.serviceWorker?.controller)), {
    timeout: 20000,
  }).toBe(true);
  const name = await page.evaluate(() => navigator.serviceWorker.controller?.scriptURL || '');
  expect(name).toContain('sw.js');
});

test('et videolink åbner afspilleren', async ({ page }) => {
  await openPlayerWithClip(page);
  await expect(page.getByTestId('spiller.status')).toHaveText(/Pause|Forbinder|Indlæser/);
  await expect(page.getByTestId('film-navn')).toContainText('ur.mp4');
});

test('SRT med æ, ø og å vises korrekt', async ({ page }) => {
  await openPlayerWithClip(page);
  const cue = firstCue('tekst.srt');
  await loadSubtitles(page, 'tekst.srt');
  await seekTo(page, cue.startMs + 50);
  await expect(page.getByTestId('spiller.tekst')).toHaveText(cue.text);
});

test('UTF-16LE VTT afkodes korrekt', async ({ page }) => {
  await openPlayerWithClip(page);
  const cue = firstCue('tekst-utf16.vtt');
  await loadSubtitles(page, 'tekst-utf16.vtt');
  await seekTo(page, cue.startMs + 50);
  await expect(page.getByTestId('spiller.tekst')).toHaveText(cue.text);
});

test('Windows-1252 SRT afkodes korrekt med æ, ø og å', async ({ page }) => {
  await openPlayerWithClip(page);
  await loadSubtitles(page, 'tekst-1252.srt');
  await seekTo(page, 1200);
  const text = await page.getByTestId('spiller.tekst').textContent();
  expect(text).toContain('Øjnene');
  expect(text).toContain('åbner');
  expect(text).toMatch(/[æøå]/i);
});

test('forskydning, størrelse og til/fra virker', async ({ page }) => {
  await openPlayerWithClip(page);
  const cue = firstCue('tekst.srt');
  await loadSubtitles(page, 'tekst.srt');
  await seekTo(page, cue.startMs + 50);
  await expect(page.getByTestId('spiller.tekst')).toHaveText(cue.text);

  // Shift forward by +0.3 s so a cue starting at 0 ms no longer covers 50 ms.
  for (let i = 0; i < 3; i += 1) await page.getByTestId('tekst.frem').click();
  await expect(page.getByTestId('tekst.forskydning')).toHaveText('+0,3 s');
  await expect(page.getByTestId('spiller.tekst')).toHaveText('');

  for (let i = 0; i < 3; i += 1) await page.getByTestId('tekst.tilbage').click();
  await expect(page.getByTestId('tekst.forskydning')).toHaveText('+0,0 s');
  await expect(page.getByTestId('spiller.tekst')).toHaveText(cue.text);

  const before = await page.getByTestId('spiller.tekst').evaluate((element) =>
    parseFloat(getComputedStyle(element).fontSize)
  );
  await page.getByTestId('tekst.stoerre').click();
  await expect.poll(async () => page.getByTestId('spiller.tekst').evaluate((element) =>
    parseFloat(getComputedStyle(element).fontSize)
  ), { timeout: 5000 }).toBeGreaterThan(before);

  await page.getByTestId('tekst.til').click();
  await expect(page.getByTestId('spiller.tekst')).toHaveText('');
  await page.getByTestId('tekst.til').click();
  await expect(page.getByTestId('spiller.tekst')).toHaveText(cue.text);
});

test('play og pause skifter tilstanden', async ({ page }) => {
  await openPlayerWithClip(page);
  await page.getByTestId('spiller.afspil').click();
  await expect(page.getByTestId('spiller.status')).toHaveText('Afspiller');
  await expect(page.getByTestId('spiller.afspil')).toHaveText('Pause');
  await page.getByTestId('spiller.afspil').click();
  await expect(page.getByTestId('spiller.status')).toHaveText('Pause');
  await expect(page.getByTestId('spiller.afspil')).toHaveText('Afspil');
});

test('ugyldig kilde giver dansk fejlbesked', async ({ page }) => {
  await page.goto('/pwa/');
  await page.getByTestId('bibliotek.linkfelt').fill(fixtureUrl('filen-findes-ikke.mp4'));
  await page.getByTestId('bibliotek.importlink').click();
  await expect(page.getByTestId('skaerm.spiller')).toBeVisible();
  await expect(page.getByTestId('spiller.fejl')).toBeVisible();
  await expect(page.getByTestId('spiller.fejl')).toContainText(
    /Serveren svarede med en fejl|Kunne ikke hente videoen|Formatet kan ikke afspilles/
  );
  await expect(page.getByTestId('spiller.status')).toHaveText('Fejl');
});

test('katalog viser sektioner, søger med live filter og bruger senest brugte', async ({ page }) => {
  await page.goto('/pwa/');
  await page.getByTestId('nav.katalog').click();
  await expect(page.getByTestId('skaerm.katalog')).toBeVisible();
  await expect(page.getByTestId('katalog.liste')).toContainText('Movy');
  await expect(page.getByTestId('katalog.liste')).toContainText('DAGLIGE DRIVERE');

  await page.getByTestId('katalog.soeg').fill('movy');
  await expect(page.getByTestId('katalog.liste')).toContainText('Movy');
  await expect(page.getByTestId('katalog.liste')).not.toContainText('Cinejoy');
  await page.getByTestId('katalog.soeg').fill('');

  // Mirrors: clicking a site with mirrors shows the mirror panel.
  await page.getByTestId('katalog.liste').getByText('7Movies', { exact: true }).click();
  await expect(page.locator('.katalog-spejl-panel')).toBeVisible();
  await expect(page.locator('.katalog-spejl-panel')).toContainText('7movies.ws');

  // The note about same-origin limits is shown honestly.
  await expect(page.getByTestId('skaerm.katalog')).toContainText('Same-Origin Policy');
  await expect(page.getByTestId('katalog.tillink')).toBeVisible();
});

test('lokal fil via Åbn video åbner afspilleren uden fejl', async ({ page }) => {
  await page.goto('/pwa/');
  await page.locator('#video-fil').setInputFiles(fixtureFile('ur.mp4'));
  await expect(page.getByTestId('skaerm.spiller')).toBeVisible();
  await expect(page.getByTestId('film-navn')).toContainText('ur.mp4');

  // Always checked, in every WebKit build: the source must be the blob: URL
  // the file picker created AND that blob must still be alive. The old
  // revoke-too-early bug killed the URL before player.load(); a revoked
  // blob: URL can no longer be fetched (TypeError: Load failed), so this
  // catches the regression instead of silently skipping the test.
  const sizeOnDisk = fs.statSync(fixtureFile('ur.mp4')).size;
  const state = await page.evaluate(async () => {
    const video = document.getElementById('video');
    const out = { src: video.src || '', blobBytes: null, fetchError: null };
    try {
      const response = await fetch(video.src);
      out.blobBytes = (await response.blob()).size;
    } catch (error) {
      out.fetchError = String(error);
    }
    return out;
  });
  expect(state.src.startsWith('blob:')).toBe(true);
  expect(state.fetchError).toBeNull();
  expect(state.blobBytes).toBe(sizeOnDisk);

  // Playwright's WebKit build rejects blob: media sources (error code 4,
  // NETWORK_NO_SOURCE) even for a plain <video> + createObjectURL, while
  // real browsers play them. Only the readiness check is skipped there; when
  // the video does load, the error banner must stay hidden.
  const loaded = await page.waitForFunction(
    () => document.getElementById('video').readyState >= 1,
    null,
    { timeout: 8000 },
  ).then(() => true).catch(() => false);
  test.skip(!loaded, 'Playwright WebKit understøtter ikke blob-afspilning her (NETWORK_NO_SOURCE), men blob-URL er verificeret levende');
  await expect(page.getByTestId('spiller.fejl')).toBeHidden();
  const errorCode = await page.evaluate(() => (document.getElementById('video').error?.code ?? null));
  expect(errorCode).toBeNull();
});

test('tom og ugyldig undertekstfil giver tydelig dansk fejlbesked', async ({ page }) => {
  await openPlayerWithClip(page);

  await page.locator('#tekst-fil').setInputFiles(fixtureFile('tekst-tom.srt'));
  await expect(page.getByTestId('tekst.besked')).toContainText(
    /Der var ingen tekstlinjer i filen|Tekstfilen kunne ikke læses/
  );
  await expect(page.getByTestId('spiller.tekst')).toHaveText('');

  await page.locator('#tekst-fil').setInputFiles(fixtureFile('tekst-affald.srt'));
  await expect(page.getByTestId('tekst.besked')).toContainText(
    /Der var ingen tekstlinjer i filen|Tekstfilen kunne ikke læses/
  );
  await expect(page.getByTestId('spiller.tekst')).toHaveText('');
});

test('subtitles.js håndterer NOTEBOOK, STYLE, CRLF og fjerner tags', async ({ page }) => {
  await page.goto('/pwa/');
  const result = await page.evaluate(async () => {
    const mod = await import('./js/subtitles.js');
    const vtt = [
      'WEBVTT',
      '',
      'STYLE',
      '::cue { color: yellow; }',
      '',
      'NOTE denne blok skal springes over',
      '00:00:00.000 --> 00:00:01.000',
      'Skal ikke vises',
      '',
      'NOTEBOOK',
      '00:00:01.000 --> 00:00:02.000',
      '{\\an8}<i>Hej</i> <b>med</b> <u>dig</u> <font color="#fff">dansk</font>',
      '',
      '   ',
      '',
      'NOTE\tkommentar med tab',
      '00:00:02.000 --> 00:00:03.000',
      'Heller ikke denne',
      '',
    ].join('\r\n');
    return mod.parse(vtt);
  });

  expect(result).toHaveLength(1);
  expect(result[0].startMs).toBe(1000);
  expect(result[0].endMs).toBe(2000);
  expect(result[0].text).toBe('Hej med dig dansk');
});

test('favorit og genoptagelsesposition overlever page.reload()', async ({ page }) => {
  await openPlayerWithClip(page);

  await page.getByTestId('spiller.favorit').click();
  await expect(page.getByTestId('spiller.favorit')).toHaveText('★');

  await seekTo(page, 4000);
  await expect.poll(() => page.evaluate(() => new Promise((resolve) => {
    const req = indexedDB.open('moviebenchpro', 1);
    req.onsuccess = () => {
      const tx = req.result.transaction('resume', 'readonly');
      const getAll = tx.objectStore('resume').getAll();
      getAll.onsuccess = () => resolve(getAll.result?.[0]?.positionMs ?? 0);
      getAll.onerror = () => resolve(0);
    };
    req.onerror = () => resolve(0);
  })), { timeout: 10000 }).toBeGreaterThanOrEqual(3500);

  await page.reload();
  await expect(page.getByTestId('bibliotek.favoritter')).toContainText('ur.mp4');
  await expect(page.getByTestId('bibliotek.historik')).toContainText('ur.mp4');

  const resumeAfterReload = await page.evaluate(() => new Promise((resolve) => {
    const req = indexedDB.open('moviebenchpro', 1);
    req.onsuccess = () => {
      const tx = req.result.transaction('resume', 'readonly');
      const getAll = tx.objectStore('resume').getAll();
      getAll.onsuccess = () => resolve(getAll.result?.[0]?.positionMs ?? 0);
      getAll.onerror = () => resolve(0);
    };
    req.onerror = () => resolve(0);
  }));
  expect(resumeAfterReload).toBeGreaterThanOrEqual(3500);

  await page.getByTestId('bibliotek.favoritter').getByTestId('bibliotek.film').first().click();
  await expect(page.getByTestId('skaerm.spiller')).toBeVisible();
  await expect(page.getByTestId('spiller.favorit')).toHaveText('★');
  await page.waitForFunction(() => document.getElementById('video').readyState >= 1, null, { timeout: 15000 });
  const resumeAfterOpen = await page.evaluate(() => new Promise((resolve) => {
    const req = indexedDB.open('moviebenchpro', 1);
    req.onsuccess = () => {
      const tx = req.result.transaction('resume', 'readonly');
      const getAll = tx.objectStore('resume').getAll();
      getAll.onsuccess = () => resolve(getAll.result?.[0]?.positionMs ?? 0);
      getAll.onerror = () => resolve(0);
    };
    req.onerror = () => resolve(0);
  }));
  expect(resumeAfterOpen).toBeGreaterThanOrEqual(3500);
});

test('to hurtige openLink-kald krydser ikke hinanden (uiLoadId)', async ({ page }) => {
  await page.goto('/pwa/');
  const firstUrl = fixtureUrl('fil-1.mp4');
  const secondUrl = fixtureUrl('ur.mp4');

  await page.evaluate(({ urlA, urlB }) => {
    const input = document.getElementById('link-input');
    const form = document.getElementById('link-form');
    input.value = urlA;
    form.dispatchEvent(new Event('submit', { cancelable: true }));
    input.value = urlB;
    form.dispatchEvent(new Event('submit', { cancelable: true }));
  }, { urlA: firstUrl, urlB: secondUrl });

  await expect(page.getByTestId('skaerm.spiller')).toBeVisible();
  await expect(page.getByTestId('film-navn')).toHaveText('ur.mp4');
  await page.waitForFunction(() => document.getElementById('video').src.endsWith('/fixtures/ur.mp4'), null, {
    timeout: 15000,
  });
  await expect(page.getByTestId('spiller.fejl')).toBeHidden();
});

test('skærmbilleder af alle skærme i stående og liggende', async ({ page }) => {
  const sizes = [
    { name: 'portraet', width: 390, height: 844 },
    { name: 'liggende', width: 844, height: 390 },
  ];

  for (const size of sizes) {
    await page.setViewportSize({ width: size.width, height: size.height });

    await page.goto('/pwa/');
    await expect(page.getByTestId('skaerm.bibliotek')).toBeVisible();
    await page.screenshot({
      path: `test-results/screenshots/bibliotek-${size.name}.png`,
      fullPage: false,
    });

    await openPlayerWithClip(page);
    await page.screenshot({
      path: `test-results/screenshots/spiller-${size.name}.png`,
      fullPage: false,
    });

    await page.getByTestId('nav.indstillinger').click();
    await expect(page.getByTestId('skaerm.indstillinger')).toBeVisible();
    await page.screenshot({
      path: `test-results/screenshots/indstillinger-${size.name}.png`,
      fullPage: false,
    });
  }
});
