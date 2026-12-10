// Everything the demo page needs, which is very little.
//
// It deliberately does NOT load app.js: that file is 41KB, builds a Three.js
// scene bound to the landing page's #building-canvas, and drives the zone,
// preview and estimator widgets — none of which exist here. The landing page's
// GSAP reveals are all `gsap.from(...)`, so markup sits in its natural visible
// state without them, which is why this page renders correctly with no
// animation library and indeed with no JavaScript at all.

import { TRANSLATIONS } from './i18n.js';
import { savedLang, saveLang } from './lang.js';

const langBtn = document.getElementById('lang-toggle');

function applyLang(lang) {
  document.documentElement.lang = lang;
  if (langBtn) {
    langBtn.textContent = lang === 'en' ? 'EN · አማ' : 'አማ · EN';
    langBtn.setAttribute(
      'aria-label',
      lang === 'en' ? 'Switch language to Amharic' : 'Switch language to English',
    );
  }
  const strings = TRANSLATIONS[lang];
  if (!strings) return;
  document.querySelectorAll('[data-i18n]').forEach((el) => {
    const key = el.getAttribute('data-i18n');
    // innerHTML because several strings carry <strong> and <em>, exactly as
    // app.js does. The strings are ours, from i18n.js — never user input.
    if (key && strings[key]) el.innerHTML = strings[key];
  });
}

let lang = savedLang();
if (lang !== 'en') applyLang(lang);

if (langBtn) {
  langBtn.addEventListener('click', () => {
    lang = lang === 'en' ? 'am' : 'en';
    saveLang(lang);
    applyLang(lang);
  });
}
