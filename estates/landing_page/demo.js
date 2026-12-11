// What the demo page needs — now including the Three.js tower and the GSAP
// choreography, which it deliberately did NOT carry at first.
//
// That earlier decision was to keep this page light for a stakeholder
// clicking straight through to "Open the Demo." Overridden on purpose: the
// ask was for the same award-winning feel as the landing page, not a lighter
// version of it. scene.js is what makes that affordable — the Three.js scene,
// the custom cursor and the generic section-reveal pattern are the one-third
// of app.js that never belonged to the landing page alone, pulled out so
// this page can share it without also loading the hero HUD, the pricing
// estimator or the onboarding timeline, none of which exist here.

import { TRANSLATIONS } from './i18n.js';
import { savedLang, saveLang } from './lang.js';
import { initBuildingScene, initCursorAndMagnets, revealSections } from './scene.js';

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

/// The tower's own four-stage scroll story — gentler than the landing
/// page's: this page is a walkthrough, not a hero sequence, so the camera
/// settles rather than swings.
function initTowerStory(sceneCtrl) {
  if (!sceneCtrl || typeof window.gsap === 'undefined' || !window.ScrollTrigger) return;
  const gsap = window.gsap;

  const tl = gsap.timeline({
    scrollTrigger: {
      trigger: 'main',
      start: 'top top',
      end: 'bottom bottom',
      scrub: 0.45,
    },
  });

  // Open it: the resting view the page loads on, easing gently as scrolling starts.
  tl.to(sceneCtrl.state, { scrollSpin: 0.9, duration: 1, ease: 'none' }, 0)
    .to(sceneCtrl.camera.position, { x: 7.4, y: 6.6, z: 12.4, duration: 1, ease: 'none' }, 0)

    // Who you are: a slow push in, floors easing apart — the role glow
    // below layers on top of this, not instead of it.
    .to(sceneCtrl.state, { scrollSpin: 2.1, spread: 0.26, duration: 1.3, ease: 'none' }, 1)
    .to(sceneCtrl.camera.position, { x: 5.0, y: 5.2, z: 10.6, duration: 1.3, ease: 'none' }, 1)

    // Start here / sample data: settle back to the resting view the page
    // opened on, floors closed up again.
    .to(sceneCtrl.state, { scrollSpin: 3.4, spread: 0, duration: 1.4, ease: 'none' }, 2.3)
    .to(sceneCtrl.camera.position, { x: 8.2, y: 6.2, z: 11.4, duration: 1.4, ease: 'none' }, 2.3);
}

/// Three role cards, three colours on the one tower everyone is looking at:
/// gold for "Owner", emerald for "Finance", dimmed for "Stakeholder" —
/// reinforcing on the model what the card beside it says in words.
///
/// .roles-grid is a fixed 3-column row above 960px and one column below it
/// (styles.css's own breakpoint) — so "which card is centred on screen"
/// means something different on each. Below 960px the cards are stacked and
/// scroll past one at a time, so a scroll trigger per card tells the story.
/// Above it all three sit in the same row at once, so scroll position can't
/// distinguish them — pointer hover can, and on a row of visible cards,
/// hovering "Finance" and watching the tower answer is the more natural
/// interaction anyway. Only one of the two ever runs.
function initRoleGlow(sceneCtrl) {
  if (!sceneCtrl) return;
  const cards = Array.from(document.querySelectorAll('#who .role-card'));
  if (cards.length !== 3) return; // owner, finance, stakeholder — in that order
  const roles = ['owner', 'finance', 'stakeholder'];

  let current = null;
  const setRole = (role) => {
    if (role === current) return;
    current = role;
    sceneCtrl.setGlow(role);
  };

  if (window.matchMedia('(hover: hover) and (pointer: fine)').matches) {
    cards.forEach((card, i) => {
      card.addEventListener('pointerenter', () => setRole(roles[i]));
      card.addEventListener('pointerleave', () => setRole(null));
    });
    return;
  }

  if (typeof window.gsap === 'undefined' || !window.ScrollTrigger) return;
  cards.forEach((card, i) => {
    window.ScrollTrigger.create({
      trigger: card,
      start: 'top center',
      end: 'bottom center',
      onEnter: () => setRole(roles[i]),
      onEnterBack: () => setRole(roles[i]),
    });
  });

  // Leaving the section either direction returns the tower to its own
  // colours rather than freezing on whichever role was last in view.
  window.ScrollTrigger.create({
    trigger: '#who',
    start: 'top bottom',
    end: 'bottom top',
    onLeave: () => setRole(null),
    onLeaveBack: () => setRole(null),
  });
}

function boot() {
  const sceneCtrl = initBuildingScene();
  initCursorAndMagnets();
  revealSections();
  initTowerStory(sceneCtrl);
  initRoleGlow(sceneCtrl);
}

if (document.readyState === 'loading') {
  window.addEventListener('DOMContentLoaded', boot);
} else {
  boot();
}
