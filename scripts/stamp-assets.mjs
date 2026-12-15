#!/usr/bin/env node
// Stamps every local asset reference with a hash of that file's own content.
//
// Bumping ?v= by hand has now cost us twice: an owner panel fix and a notice
// guard both sat behind a cached bundle while the live page pointed at an old
// version. This runs on every push instead, so nobody has to remember.
//
//   <script src="app.js?v=129">  ->  <script src="app.js?v=4be05bfa">
//
// The service worker's cache name is derived from the same hashes, so a new
// bundle always comes with a new cache.

import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const pages = ['index.html', 'owner.html', 'now.html', 'offline-test.html'];
const hash8 = (buf) => createHash('sha256').update(buf).digest('hex').slice(0, 8);

const stamps = new Set();
let changed = 0;

for (const page of pages) {
  const path = join(root, page);
  if (!existsSync(path)) continue;
  const before = readFileSync(path, 'utf8');
  // only local files: the character class excludes ":" so an absolute URL is
  // never touched, and the file has to exist on disk
  const after = before.replace(/((?:src|href)=")([^"?:]+\.(?:js|css))(?:\?v=[^"]*)?(")/g, (whole, pre, file, post) => {
    const target = join(root, file);
    if (!existsSync(target)) return whole;
    const v = hash8(readFileSync(target));
    stamps.add(`${file}:${v}`);
    return `${pre}${file}?v=${v}${post}`;
  });
  if (after !== before) {
    writeFileSync(path, after);
    changed += 1;
    console.log(`stamped ${page}`);
  }
}

const swPath = join(root, 'sw.js');
if (existsSync(swPath)) {
  const sw = readFileSync(swPath, 'utf8');
  const combined = hash8([...stamps].sort().join('|'));
  const next = sw.replace(/const VERSION = '[^']*';/, `const VERSION = 'v${combined}';`);
  if (next !== sw) {
    writeFileSync(swPath, next);
    console.log(`sw.js VERSION -> v${combined}`);
    changed += 1;
  }

  // index.html compares its own PAGE_BUILD with the worker's VERSION and drops
  // a stale cache when they differ. Hand-kept, they never match, so the page
  // would reset its cache on every visit. They are written from one value here.
  const indexPath = join(root, 'index.html');
  if (existsSync(indexPath)) {
    const html = readFileSync(indexPath, 'utf8');
    const patched = html.replace(/var PAGE_BUILD = '[^']*';/, `var PAGE_BUILD = 'v${combined}';`);
    if (patched !== html) {
      writeFileSync(indexPath, patched);
      console.log(`index.html PAGE_BUILD -> v${combined}`);
      changed += 1;
    }
  }
}

console.log(changed ? `stamp: ${changed} file(s) updated` : 'stamp: everything already matches its content');
