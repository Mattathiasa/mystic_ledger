// Which language the visitor chose, remembered between pages.
//
// The toggle used to live entirely in app.js as `let lang = 'en'`, which meant
// switching to Amharic on the landing page and clicking through to /demo put
// you back in English. Both pages read and write this instead, so there is one
// answer to the question.
//
// localStorage throws in a few real situations — Safari's private mode, a
// browser with storage blocked — and a language preference is not worth taking
// the page down for, so both calls are guarded.

const KEY = 'clarion.lang';
// The key before the rename. Still read once when the new one is empty, so a
// visitor who already chose Amharic does not get put back in English.
const OLD_KEY = 'tewekay.lang';

/// 'am' only when that is actually what is stored; anything else is English.
export function savedLang() {
  try {
    const v = localStorage.getItem(KEY) ?? localStorage.getItem(OLD_KEY);
    return v === 'am' ? 'am' : 'en';
  } catch (_) {
    return 'en';
  }
}

export function saveLang(lang) {
  try {
    localStorage.setItem(KEY, lang === 'am' ? 'am' : 'en');
  } catch (_) {
    // Then it simply is not remembered. The page still works.
  }
}
