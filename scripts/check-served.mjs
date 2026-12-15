#!/usr/bin/env node
// Fails if what the site serves disagrees with the files it serves.
//
// For each page: read the live HTML, take every local asset it points at with a
// ?v=, fetch that asset from the same place, hash it, and compare. A stale
// ?v=, an asset that 404s, or a version that does not match the file all fail.
//
// GitHub Pages edge-caches for a few minutes, so it retries before giving up.

const BASE = process.env.HUSH_BASE || 'https://mxdall.github.io/hush/';
const PAGES = ['index.html', 'owner.html'];
const ATTEMPTS = Number(process.env.HUSH_ATTEMPTS || 20);
const WAIT_MS = Number(process.env.HUSH_WAIT_MS || 30000);

const hash8 = async (buf) => {
  const { createHash } = await import('node:crypto');
  return createHash('sha256').update(buf).digest('hex').slice(0, 8);
};

async function fetchNoCache(url) {
  const res = await fetch(url, { cache: 'no-store', headers: { 'cache-control': 'no-cache', pragma: 'no-cache' } });
  if (!res.ok) throw new Error(`${url} -> http ${res.status}`);
  return new Uint8Array(await res.arrayBuffer());
}

async function checkOnce() {
  const problems = [];
  let checked = 0;
  for (const page of PAGES) {
    const url = new URL(page, BASE).href;
    let html;
    try {
      html = new TextDecoder().decode(await fetchNoCache(url));
    } catch (e) {
      problems.push(String(e.message));
      continue;
    }
    const refs = [...html.matchAll(/(?:src|href)="([^"?:]+\.(?:js|css))(?:\?v=([^"]*))?"/g)];
    for (const [, file, version] of refs) {
      const assetUrl = new URL(file, url).href;
      let bytes;
      try {
        bytes = await fetchNoCache(assetUrl);
      } catch (e) {
        problems.push(`${page} points at ${file}, which does not load: ${e.message}`);
        continue;
      }
      const actual = await hash8(bytes);
      checked += 1;
      if (!version) {
        problems.push(`${page} points at ${file} with no ?v=, so a cached copy can stick`);
      } else if (version !== actual) {
        problems.push(`${page} points at ${file}?v=${version} but the served file hashes to ${actual}`);
      }
    }
  }
  // the page drops its cache when its own build id differs from the worker's
  // version, so those two have to be written from the same value
  try {
    const indexHtml = new TextDecoder().decode(await fetchNoCache(new URL('index.html', BASE).href));
    const swJs = new TextDecoder().decode(await fetchNoCache(new URL('sw.js', BASE).href));
    const pageBuild = (indexHtml.match(/var PAGE_BUILD = '([^']*)'/) || [])[1];
    const workerVersion = (swJs.match(/const VERSION = '([^']*)'/) || [])[1];
    checked += 1;
    if (!pageBuild || !workerVersion) {
      problems.push(`could not read PAGE_BUILD (${pageBuild}) or the worker VERSION (${workerVersion})`);
    } else if (pageBuild !== workerVersion) {
      problems.push(`index.html says PAGE_BUILD ${pageBuild} but the worker is ${workerVersion}, so the page would drop its cache on every visit`);
    }
  } catch (e) {
    problems.push(`could not compare the page build with the worker: ${e.message}`);
  }

  return { problems, checked };
}

for (let attempt = 1; attempt <= ATTEMPTS; attempt += 1) {
  const { problems, checked } = await checkOnce();
  if (!problems.length) {
    console.log(`served check: ${checked} asset reference(s) match their own content`);
    process.exit(0);
  }
  console.log(`attempt ${attempt}/${ATTEMPTS}: ${problems.length} problem(s)`);
  problems.forEach((p) => console.log(`  ${p}`));
  if (attempt === ATTEMPTS) {
    console.error('served check: FAILED, the live page does not match the files it serves');
    process.exit(1);
  }
  await new Promise((r) => setTimeout(r, WAIT_MS));
}
