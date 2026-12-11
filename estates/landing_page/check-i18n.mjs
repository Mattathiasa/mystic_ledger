// node check-i18n.mjs — the four things that have actually gone wrong here.
//
// Run it after touching i18n.js or either page. There is no test runner in
// this directory and this needs none: it reads the files and exits non-zero.
//
//   1. A key added to `en` and forgotten in `am`. The toggle then leaves that
//      one string in English with no sign anything is wrong.
//   2. A `data-i18n` on a page with no key behind it — same silent failure,
//      the other way round.
//   3. A character from the wrong script in the Amharic block. A paste once
//      put 브라우저 into two values and it survived review.
//   4. Inline <strong>/<em> that is unbalanced, or present in one language and
//      not the other. The toggle assigns innerHTML, so a stray tag reflows the
//      page and missing ones drop the emphasis on switching.

import { readFileSync } from 'node:fs';

const src = readFileSync(new URL('./i18n.js', import.meta.url), 'utf8');
const pages = ['index.html', 'demo.html'];
const problems = [];

function block(lang) {
  const m = new RegExp(`\\n  ${lang}: \\{(.*?)\\n  \\},?\\n`, 's').exec(src);
  if (!m) throw new Error(`No ${lang} block in i18n.js`);
  return m[1];
}

function keys(blk) {
  return [...blk.matchAll(/^ {4}(\w+):/gm)].map((m) => m[1]);
}

/// Values only — single-quoted, possibly wrapped onto the next line, which is
/// how the long ones are written.
function values(blk) {
  const out = {};
  for (const m of blk.matchAll(/^ {4}(\w+):\s*\n?\s*'((?:[^'\\]|\\.)*)',/gm)) out[m[1]] = m[2];
  return out;
}

const en = block('en');
const am = block('am');
const enKeys = new Set(keys(en));
const amKeys = new Set(keys(am));

// 1 · parity
for (const k of enKeys) if (!amKeys.has(k)) problems.push(`${k}: in en, missing from am`);
for (const k of amKeys) if (!enKeys.has(k)) problems.push(`${k}: in am, missing from en`);

// 2 · every data-i18n resolves
for (const page of pages) {
  const html = readFileSync(new URL(`./${page}`, import.meta.url), 'utf8');
  for (const m of html.matchAll(/data-i18n="(\w+)"/g)) {
    if (!enKeys.has(m[1])) problems.push(`${page}: data-i18n="${m[1]}" has no en key`);
    if (!amKeys.has(m[1])) problems.push(`${page}: data-i18n="${m[1]}" has no am key`);
  }
}

// 3 · the Amharic block is Ethiopic, ASCII and the punctuation it really uses
const allowed = new Set([...'·—–’‘“”→… %', ...'0123456789']);
for (const ch of new Set(am.replace(/[\x00-\x7f]/g, ''))) {
  const cp = ch.codePointAt(0);
  if (cp >= 0x1200 && cp <= 0x139f) continue; // Ethiopic + Ethiopic Supplement
  if (allowed.has(ch)) continue;
  problems.push(`am: unexpected character ${JSON.stringify(ch)} (U+${cp.toString(16).toUpperCase()})`);
}

// 4 · inline markup balanced, and the same in both languages
const enVals = values(en);
const amVals = values(am);
const tagsOf = (v) => [...v.matchAll(/<\/?(\w+)>/g)].map((m) => m[1]).sort().join(',');
for (const k of Object.keys(enVals)) {
  for (const [lang, v] of [['en', enVals[k]], ['am', amVals[k]]]) {
    if (v === undefined) continue; // parity is checked above; don't report twice
    for (const tag of ['strong', 'em', 'span']) {
      const open = (v.match(new RegExp(`<${tag}>`, 'g')) ?? []).length;
      const close = (v.match(new RegExp(`</${tag}>`, 'g')) ?? []).length;
      if (open !== close) problems.push(`${k}/${lang}: ${open} <${tag}> but ${close} </${tag}>`);
    }
  }
  if (amVals[k] !== undefined && tagsOf(enVals[k]) !== tagsOf(amVals[k])) {
    problems.push(`${k}: markup differs — en has [${tagsOf(enVals[k])}], am has [${tagsOf(amVals[k])}]`);
  }
}

if (problems.length > 0) {
  console.error(`${problems.length} problem(s):`);
  for (const p of problems) console.error(`  ${p}`);
  process.exit(1);
}
console.log(`ok — ${enKeys.size} keys in both languages, every data-i18n on ${pages.join(' and ')} resolves`);
