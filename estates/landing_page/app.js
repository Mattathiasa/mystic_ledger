import * as THREE from 'three';
import { TRANSLATIONS } from './i18n.js';
import { savedLang, saveLang } from './lang.js';

/* ============================================================================
 * 1. Responsive Navbar (ResizeObserver + Popover sync)
 * ========================================================================== */
function initNavbar() {
  const header = document.getElementById('site-header');
  const inner = header?.querySelector('.header-inner');
  const menu = document.getElementById('site-menu');
  if (!header || !inner || !menu) return;

  let lastMeasuredWidth = 0;

  const syncLayout = () => {
    const wasWide = header.classList.contains('is-wide');
    const currentWidth = header.getBoundingClientRect().width;
    if (!wasWide && currentWidth <= lastMeasuredWidth) return;

    const wasOpen = !wasWide && menu.matches(':popover-open');
    header.classList.add('is-measuring', 'is-wide');
    const fits = inner.scrollWidth <= inner.clientWidth + 1;

    if (fits) {
      menu.removeAttribute('popover');
    } else {
      header.classList.remove('is-wide');
      menu.setAttribute('popover', 'auto');
      if (wasOpen && typeof menu.showPopover === 'function') {
        menu.showPopover();
      }
    }
    lastMeasuredWidth = currentWidth;
    requestAnimationFrame(() => header.classList.remove('is-measuring'));
  };

  const observer = new ResizeObserver(syncLayout);
  observer.observe(header);
  observer.observe(menu);
  syncLayout();

  menu.querySelectorAll('a').forEach((link) => {
    link.addEventListener('click', () => {
      if (!header.classList.contains('is-wide') && menu.matches(':popover-open')) {
        menu.hidePopover();
      }
    });
  });

  // Transparent -> frosted obsidian transition on scroll
  const onScrollHeader = () => {
    header.classList.toggle('is-scrolled', window.scrollY > 36);
  };
  window.addEventListener('scroll', onScrollHeader, { passive: true });
  onScrollHeader();

  // Scrollspy for active nav section
  const navLinks = Array.from(menu.querySelectorAll('a[href^="#"]'));
  const sections = navLinks
    .map((a) => document.querySelector(a.getAttribute('href')))
    .filter(Boolean);

  if (sections.length) {
    const spy = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            const id = `#${entry.target.id}`;
            navLinks.forEach((a) => {
              if (a.getAttribute('href') === id) a.setAttribute('aria-current', 'location');
              else a.removeAttribute('aria-current');
            });
          }
        });
      },
      { rootMargin: '-40% 0px -50% 0px' }
    );
    sections.forEach((sec) => spy.observe(sec));
  }
}

/* ============================================================================
 * 2. Three.js Architectural Glass-and-Brass 10-Floor Tower
 * ========================================================================== */
function initBuildingScene() {
  const canvas = document.getElementById('building-canvas');
  if (!canvas) return null;

  const prefersReduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  let renderer;
  try {
    renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: true });
  } catch {
    return null;
  }

  renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
  renderer.setSize(window.innerWidth, window.innerHeight);

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(38, window.innerWidth / window.innerHeight, 0.1, 100);
  camera.position.set(8.2, 6.2, 11.4);

  const ambient = new THREE.AmbientLight(0xf7f6f2, 1.0);
  scene.add(ambient);

  const goldLight = new THREE.PointLight(0xe3c888, 18, 26);
  goldLight.position.set(6, 5, 7);
  scene.add(goldLight);

  const emeraldLight = new THREE.PointLight(0x4a9d7c, 12, 24);
  emeraldLight.position.set(-6, 8, -5);
  scene.add(emeraldLight);

  const grid = new THREE.GridHelper(28, 28, 0xc9a962, 0x26292e);
  grid.position.y = -2.2;
  if (Array.isArray(grid.material)) {
    grid.material.forEach((m) => {
      m.transparent = true;
      m.opacity = 0.25;
    });
  } else {
    grid.material.transparent = true;
    grid.material.opacity = 0.25;
  }
  scene.add(grid);

  const towerGroup = new THREE.Group();
  towerGroup.position.set(2.5, -1.7, 0);
  scene.add(towerGroup);

  const floors = [];
  const commercialColor = new THREE.Color(0xc9a962);
  const residentialColor = new THREE.Color(0x4a9d7c);

  for (let i = 0; i < 10; i++) {
    const isCommercial = i < 4;
    const floorGroup = new THREE.Group();
    const baseY = i * 0.58;
    floorGroup.position.y = baseY;
    floorGroup.userData = { index: i, baseY, isCommercial };

    const width = isCommercial ? 3.6 : 3.1;
    const depth = isCommercial ? 3.6 : 3.1;
    const height = 0.44;

    // Architectural smoked glass core
    const glassGeo = new THREE.BoxGeometry(width, height, depth);
    const glassMat = new THREE.MeshPhysicalMaterial({
      color: 0x181b1e,
      emissive: isCommercial ? 0x2b210e : 0x10241c,
      emissiveIntensity: 0.35,
      roughness: 0.22,
      metalness: 0.6,
      transparent: true,
      opacity: 0.9,
    });
    floorGroup.add(new THREE.Mesh(glassGeo, glassMat));

    // Brushed brass / sage floor-plate trim band
    const trimGeo = new THREE.BoxGeometry(width + 0.1, 0.055, depth + 0.1);
    const trimMat = new THREE.MeshStandardMaterial({
      color: isCommercial ? commercialColor : residentialColor,
      emissive: isCommercial ? 0xc9a962 : 0x4a9d7c,
      emissiveIntensity: 0.55,
      roughness: 0.28,
      metalness: 0.65,
      transparent: true,
      opacity: 0.95,
    });
    const trimMesh = new THREE.Mesh(trimGeo, trimMat);
    trimMesh.position.y = height * 0.44;
    floorGroup.add(trimMesh);

    // Crisp wireframe mullions
    const edges = new THREE.EdgesGeometry(glassGeo);
    const lineMat = new THREE.LineBasicMaterial({
      color: isCommercial ? 0xe3c888 : 0x4a9d7c,
      transparent: true,
      opacity: 0.42,
    });
    floorGroup.add(new THREE.LineSegments(edges, lineMat));

    towerGroup.add(floorGroup);
    floors.push({ group: floorGroup, glassMat, trimMat, lineMat, isCommercial, baseY });
  }

  // Orbiting gold telemetry ring
  const crownGeo = new THREE.TorusGeometry(2.55, 0.032, 16, 80);
  const crownMat = new THREE.MeshBasicMaterial({
    color: 0xffe088,
    transparent: true,
    opacity: 0.72,
  });
  const crown = new THREE.Mesh(crownGeo, crownMat);
  crown.rotation.x = Math.PI / 2;
  crown.position.y = 6.2;
  towerGroup.add(crown);

  // Luminous golden particles
  const particleCount = 90;
  const particlePositions = new Float32Array(particleCount * 3);
  for (let i = 0; i < particleCount; i++) {
    const angle = Math.random() * Math.PI * 2;
    const radius = 2.5 + Math.random() * 4.5;
    particlePositions[i * 3] = Math.cos(angle) * radius;
    particlePositions[i * 3 + 1] = Math.random() * 9 - 0.8;
    particlePositions[i * 3 + 2] = Math.sin(angle) * radius;
  }
  const particleGeo = new THREE.BufferGeometry();
  particleGeo.setAttribute('position', new THREE.BufferAttribute(particlePositions, 3));
  const particleMat = new THREE.PointsMaterial({
    color: 0xffe088,
    size: 0.085,
    transparent: true,
    opacity: 0.65,
  });
  const particles = new THREE.Points(particleGeo, particleMat);
  towerGroup.add(particles);

  const state = {
    spread: 0,
    crownScale: 1,
    scrollSpin: 0,
    activeFloor: -1,
    pointerX: 0,
    pointerY: 0,
    paused: false,
    filter: 'all',
  };

  window.addEventListener('pointermove', (e) => {
    if (state.paused) return;
    state.pointerX = (e.clientX / window.innerWidth - 0.5) * 0.5;
    state.pointerY = (e.clientY / window.innerHeight - 0.5) * 0.25;
  });

  const applyFilter = (filter) => {
    state.filter = filter;
    floors.forEach((f) => {
      const active =
        filter === 'all' ||
        (filter === 'commercial' && f.isCommercial) ||
        (filter === 'residential' && !f.isCommercial);
      f.glassMat.opacity = active ? 0.9 : 0.14;
      f.trimMat.opacity = active ? 0.98 : 0.16;
      f.lineMat.opacity = active ? 0.58 : 0.1;
    });
  };

  let rafId = 0;
  let elapsed = 0;
  const clock = new THREE.Clock();

  const renderFrame = () => {
    const dt = clock.getDelta();
    if (!state.paused) {
      elapsed += dt;
      particles.rotation.y -= dt * 0.09;
    }
    const baseSpin = state.paused ? 0 : elapsed * 0.16;
    towerGroup.rotation.y = baseSpin + state.scrollSpin;

    floors.forEach((f, idx) => {
      const breathe = state.paused ? 0 : Math.sin(elapsed * 1.7 + idx * 0.45) * 0.022;
      f.group.position.y = f.baseY + idx * state.spread + breathe;
      if (state.filter === 'all') {
        const isHot = Math.round(state.activeFloor) === idx;
        f.trimMat.emissiveIntensity = isHot ? 1.8 : 0.75;
      }
    });
    crown.position.y = 6.2 + 9 * state.spread;
    crown.scale.setScalar(state.crownScale);
    towerGroup.rotation.x = THREE.MathUtils.lerp(towerGroup.rotation.x, state.pointerY * 0.3, 0.06);
    camera.lookAt(state.pointerX * 0.7, 1.9 + state.spread * 3.5, 0);
    renderer.render(scene, camera);
    rafId = requestAnimationFrame(renderFrame);
  };

  renderFrame();

  const onResize = () => {
    camera.aspect = window.innerWidth / window.innerHeight;
    camera.updateProjectionMatrix();
    renderer.setSize(window.innerWidth, window.innerHeight);
    towerGroup.position.x = window.innerWidth < 960 ? 0 : 2.5;
  };
  window.addEventListener('resize', onResize);
  onResize();

  return {
    state,
    towerGroup,
    camera,
    applyFilter,
    setPaused(paused) {
      state.paused = paused;
    },
    destroy() {
      cancelAnimationFrame(rafId);
      window.removeEventListener('resize', onResize);
    },
  };
}

/* ============================================================================
 * 3. Award-Winning GSAP + ScrollTrigger Choreography
 * ========================================================================== */
function initAnimations(sceneCtrl) {
  if (typeof window.gsap === 'undefined') return;

  const gsap = window.gsap;
  if (window.ScrollTrigger) {
    gsap.registerPlugin(window.ScrollTrigger);
  }

  // Hero masked line reveal + staggered copy
  gsap.from('.line-inner', {
    yPercent: 110,
    duration: 0.9,
    stagger: 0.12,
    ease: 'power4.out',
    clearProps: 'transform',
  });

  gsap.from('.eyebrow-pill, .hero-lead, .hero-actions, .hero-metrics', {
    y: 24,
    opacity: 0,
    duration: 0.8,
    stagger: 0.1,
    delay: 0.25,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
  });

  gsap.from('.hero-hud', {
    y: 40,
    scale: 0.94,
    opacity: 0,
    duration: 0.9,
    delay: 0.3,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
  });

  // Animated tabular number counters
  document.querySelectorAll('.count-up').forEach((el) => {
    const target = parseFloat(el.dataset.target || '0');
    const decimals = parseInt(el.dataset.decimals || '0', 10);
    const obj = { val: 0 };
    gsap.to(obj, {
      val: target,
      duration: 1.6,
      delay: 0.35,
      ease: 'power2.out',
      onUpdate: () => {
        el.textContent = obj.val.toFixed(decimals);
      },
    });
  });

  if (!window.ScrollTrigger) return;

  // Top scroll progress bar + Altitude Floor Rail (10F -> 01F)
  const progressBar = document.getElementById('scroll-progress');
  const altitudeFill = document.getElementById('altitude-fill');
  const altitudeFloor = document.getElementById('altitude-floor');
  if (progressBar) {
    gsap.to(progressBar, {
      scaleX: 1,
      ease: 'none',
      scrollTrigger: {
        trigger: document.body,
        start: 'top top',
        end: 'bottom bottom',
        scrub: 0.12,
        onUpdate: (self) => {
          const p = self.progress;
          if (altitudeFill) altitudeFill.style.transform = `scaleY(${Math.max(0.08, p)})`;
          if (altitudeFloor) {
            const floor = Math.max(1, Math.min(10, Math.round(10 - p * 9)));
            altitudeFloor.textContent = `${String(floor).padStart(2, '0')}F`;
          }
        },
      },
    });
  }

  // Unmistakable scrubbed depth & parallax across every section
  gsap.utils.toArray('.section-pad').forEach((sec) => {
    const head = sec.querySelector('.section-head');
    if (head) {
      gsap.fromTo(
        head,
        { y: 40, opacity: 0.25 },
        {
          y: 0,
          opacity: 1,
          ease: 'none',
          scrollTrigger: {
            trigger: sec,
            start: 'top 92%',
            end: 'top 45%',
            scrub: 0.4,
          },
        }
      );
    }
  });

  // Refresh ScrollTrigger once fonts finish loading
  if (document.fonts && document.fonts.ready) {
    document.fonts.ready.then(() => window.ScrollTrigger?.refresh());
  }

  // Hero HUD scroll parallax
  gsap.to('.hero-hud', {
    y: -48,
    ease: 'none',
    scrollTrigger: {
      trigger: '#top',
      start: 'top top',
      end: 'bottom top',
      scrub: 0.5,
    },
  });

  // Section titles reveal
  gsap.utils.toArray('.section-head').forEach((head) => {
    gsap.from(head.children, {
      y: 32,
      opacity: 0,
      duration: 0.7,
      stagger: 0.09,
      ease: 'power3.out',
      clearProps: 'transform,opacity',
      scrollTrigger: {
        trigger: head,
        start: 'top 85%',
        toggleActions: 'play none none reverse',
      },
    });
  });

  // Clarity section: tilted opaque card vs crisp Tewekay card
  gsap.from('#clarity .card-oxblood', {
    x: -56,
    rotation: -2.5,
    opacity: 0,
    duration: 0.8,
    ease: 'power3.out',
    clearProps: 'opacity',
    scrollTrigger: {
      trigger: '#clarity .compare-grid',
      start: 'top 84%',
      toggleActions: 'play none none reverse',
    },
  });

  gsap.from('#clarity .card-emerald', {
    x: 56,
    rotation: 2.5,
    opacity: 0,
    duration: 0.8,
    delay: 0.1,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
    scrollTrigger: {
      trigger: '#clarity .compare-grid',
      start: 'top 84%',
      toggleActions: 'play none none reverse',
    },
  });

  // Sticky 10-Floor Stack: highlight floors progressively as feature slips scroll
  const floorBars = gsap.utils.toArray('.floor-bar');
  gsap.utils.toArray('#architecture .feature-slip').forEach((slip, i) => {
    gsap.from(slip, {
      x: 36,
      opacity: 0,
      duration: 0.65,
      ease: 'power3.out',
      clearProps: 'transform,opacity',
      scrollTrigger: {
        trigger: slip,
        start: 'top 84%',
        toggleActions: 'play none none reverse',
        onEnter: () => {
          floorBars.forEach((b) => b.classList.remove('is-highlighted'));
          const idx = Math.min(floorBars.length - 1, i * 2);
          floorBars[idx]?.classList.add('is-highlighted');
          floorBars[idx + 1]?.classList.add('is-highlighted');
        },
        onEnterBack: () => {
          floorBars.forEach((b) => b.classList.remove('is-highlighted'));
          const idx = Math.min(floorBars.length - 1, i * 2);
          floorBars[idx]?.classList.add('is-highlighted');
          floorBars[idx + 1]?.classList.add('is-highlighted');
        },
      },
    });
  });

  // Roles stagger
  gsap.from('#roles .role-card', {
    y: 44,
    scale: 0.94,
    opacity: 0,
    duration: 0.75,
    stagger: 0.12,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
    scrollTrigger: {
      trigger: '#roles .roles-grid',
      start: 'top 84%',
      toggleActions: 'play none none reverse',
    },
  });

  // 48-Hour Onboarding Timeline stagger
  gsap.from('#onboarding .timeline-step', {
    y: 38,
    opacity: 0,
    duration: 0.7,
    stagger: 0.12,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
    scrollTrigger: {
      trigger: '#onboarding .timeline-grid',
      start: 'top 84%',
      toggleActions: 'play none none reverse',
    },
  });

  // Pricing cards + featured elevation
  gsap.from('#pricing .price-card', {
    y: 44,
    opacity: 0,
    duration: 0.75,
    stagger: 0.12,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
    scrollTrigger: {
      trigger: '#pricing .pricing-grid',
      start: 'top 84%',
      toggleActions: 'play none none reverse',
    },
  });

  gsap.to('#pricing .price-featured', {
    y: -16,
    ease: 'none',
    scrollTrigger: {
      trigger: '#pricing',
      start: 'top bottom',
      end: 'bottom top',
      scrub: 0.6,
    },
  });

  // CTA banner
  gsap.from('.cta-banner', {
    scale: 0.95,
    y: 28,
    opacity: 0,
    duration: 0.75,
    ease: 'power3.out',
    clearProps: 'transform,opacity',
    scrollTrigger: {
      trigger: '.cta-section',
      start: 'top 86%',
      toggleActions: 'play none none reverse',
    },
  });

  // Unified 3D Building Scroll Timeline (zero tween conflicts when scrolling up & down)
  if (sceneCtrl) {
    const tl = gsap.timeline({
      scrollTrigger: {
        trigger: 'main',
        start: 'top top',
        end: 'bottom bottom',
        scrub: 0.45,
      },
    });

    // Stage 1: Hero -> Clarity (swing to front architectural elevation + light floor sweep)
    tl.to(sceneCtrl.state, { scrollSpin: 1.4, activeFloor: 3, duration: 1, ease: 'none' }, 0)
      .to(sceneCtrl.camera.position, { x: 4.5, y: 5.0, z: 12.8, duration: 1, ease: 'none' }, 0)

      // Stage 2: Clarity -> 10-Floor Engine (explode floors apart + dramatic low-angle look-up)
      .to(sceneCtrl.state, { scrollSpin: 3.0, spread: 0.44, activeFloor: 6, duration: 1.2, ease: 'none' }, 1)
      .to(sceneCtrl.camera.position, { x: -4.2, y: 3.6, z: 11.2, duration: 1.2, ease: 'none' }, 1)

      // Stage 3: Roles (high isometric orbit + crown ring pulse)
      .to(sceneCtrl.state, { scrollSpin: 4.6, spread: 0.22, crownScale: 1.28, activeFloor: 9, duration: 1, ease: 'none' }, 2.2)
      .to(sceneCtrl.camera.position, { x: -6.2, y: 8.6, z: 10.6, duration: 1, ease: 'none' }, 2.2)

      // Stage 4: Pricing -> CTA (lock floors cleanly back together)
      .to(sceneCtrl.state, { scrollSpin: 6.28, spread: 0, crownScale: 1.0, activeFloor: -1, duration: 1.2, ease: 'none' }, 3.2)
      .to(sceneCtrl.camera.position, { x: 8.2, y: 6.2, z: 11.4, duration: 1.2, ease: 'none' }, 3.2);
  }

  // Live Scroll-Triggered Pop-Up Notifications per section
  const popup = document.getElementById('scroll-popup');
  const popupTitle = document.getElementById('popup-title');
  const popupSub = document.getElementById('popup-sub');
  if (popup && popupTitle && popupSub) {
    const milestones = {
      en: [
        { sel: '#clarity', title: 'Audit-Locked Ledger', sub: 'Dual-owner approvals replace Peachtree guesswork' },
        { sel: '#architecture', title: '10-Floor Tax Split', sub: 'Offices (1–4) 15% VAT · Apartments (5–10) Exempt' },
        { sel: '#roles', title: '3 Roles Synchronized', sub: 'Owners · Finance Staff · Silent Stakeholders' },
        { sel: '#pricing', title: 'Dynamic Building Quote', sub: 'Adjust floors, space & use to see live ETB pricing' },
      ],
      am: [
        { sel: '#clarity', title: 'በኦዲት የተጠበቀ መዝገብ', sub: 'የሁለት ባለቤቶች ማጽደቂያ ፒችትሪን ይተካል' },
        { sel: '#architecture', title: 'የ10 ፎቅ የታክስ ክፍፍል', sub: 'ቢሮዎች (1–4) 15% ቫት · መኖሪያ (5–10) ከቫት ነፃ' },
        { sel: '#roles', title: '3 ሚናዎች ተቀናጅተዋል', sub: 'ባለቤቶች · ፋይናንስ · ባለድርሻዎች' },
        { sel: '#pricing', title: 'ተለዋዋጭ የሕንፃ ዋጋ', sub: 'ፎቅና አገልግሎት በመምረጥ ዋጋውን በቀጥታ ይዩ' },
      ],
    };

    milestones.en.forEach((m, idx) => {
      window.ScrollTrigger.create({
        trigger: m.sel,
        start: 'top 65%',
        end: 'bottom 35%',
        onEnter: () => {
          const item = (milestones[document.documentElement.lang] || milestones.en)[idx];
          popupTitle.textContent = item.title;
          popupSub.textContent = item.sub;
          popup.classList.add('is-visible');
        },
        onEnterBack: () => {
          const item = (milestones[document.documentElement.lang] || milestones.en)[idx];
          popupTitle.textContent = item.title;
          popupSub.textContent = item.sub;
          popup.classList.add('is-visible');
        },
        onLeaveBack: () => {
          if (m.sel === '#clarity') popup.classList.remove('is-visible');
        },
      });
    });
  }
}

/* ============================================================================
 * 4. Interactive 3D Tilt Cards, Magnetic Buttons, HUD & Login Connections
 * ========================================================================== */
function initInteractions(sceneCtrl) {
  // Custom Architectural [ ] Profile Cursor
  const cursor = document.getElementById('tp-cursor');
  const cursorLabel = document.getElementById('tp-cursor-label');
  if (
    cursor &&
    window.matchMedia('(hover: hover) and (pointer: fine)').matches &&
    typeof window.gsap !== 'undefined'
  ) {
    document.body.classList.add('has-custom-cursor');
    const xTo = window.gsap.quickTo(cursor, 'left', { duration: 0.16, ease: 'power3.out' });
    const yTo = window.gsap.quickTo(cursor, 'top', { duration: 0.16, ease: 'power3.out' });

    window.addEventListener('pointermove', (e) => {
      xTo(e.clientX);
      yTo(e.clientY);
    });

    const setCursorState = (hovering, label = '') => {
      cursor.classList.toggle('is-hovering', hovering);
      cursor.classList.toggle('has-label', Boolean(label));
      if (cursorLabel) cursorLabel.textContent = label;
    };

    document.querySelectorAll('a, button').forEach((el) => {
      const label = el.matches('[href="/app/"]')
        ? 'LOGIN'
        : el.matches('[data-android-launch]')
        ? 'ANDROID'
        : el.matches('[data-open-walkthrough], #est-quote-btn')
        ? 'DEMO'
        : '';
      el.addEventListener('pointerenter', () => setCursorState(true, label));
      el.addEventListener('pointerleave', () => setCursorState(false, ''));
    });

    document.querySelectorAll('.floor-bar').forEach((bar) => {
      bar.addEventListener('pointerenter', () => setCursorState(true, `${bar.dataset.floor}F`));
      bar.addEventListener('pointerleave', () => setCursorState(false, ''));
    });
  }

  // Subtle card elevation on hover (clean architectural feel, no game wobble)
  if (window.matchMedia('(hover: hover)').matches) {
    document.querySelectorAll('.tilt-card').forEach((card) => {
      card.addEventListener('pointerenter', () => {
        card.style.transform = 'translateY(-4px)';
      });
      card.addEventListener('pointerleave', () => {
        card.style.transform = '';
      });
    });

    // Subtle magnetic pull on primary/secondary buttons
    document.querySelectorAll('.magnetic').forEach((btn) => {
      btn.addEventListener('pointermove', (e) => {
        const r = btn.getBoundingClientRect();
        const dx = (e.clientX - (r.left + r.width / 2)) * 0.12;
        const dy = (e.clientY - (r.top + r.height / 2)) * 0.12;
        btn.style.transform = `translate(${dx.toFixed(1)}px, ${dy.toFixed(1)}px)`;
      });
      btn.addEventListener('pointerleave', () => {
        btn.style.transform = '';
      });
    });
  }

  // Zone filter tabs (bilingual)
  let activeZone = 'all';
  const zoneCopy = {
    en: {
      all: {
        zone: 'Full 10-Floor Tower',
        tax: 'Commercial 15% VAT · Residential Exempt',
        figures: '42 Units · 95.2% Occupied',
      },
      commercial: {
        zone: 'Floors 1–4 · Commercial Offices',
        tax: '15% VAT (Proc. 1341/2024) + Rental Tax',
        figures: '16 Office Suites · 100% Occupied',
      },
      residential: {
        zone: 'Floors 5–10 · Apartments',
        tax: 'Residential Rent (VAT-Exempt) · Owner Shares',
        figures: '26 Apartments · 92.3% Occupied',
      },
    },
    am: {
      all: {
        zone: 'ሙሉ 10 ፎቅ ሕንፃ',
        tax: 'ንግድ 15% ቫት · መኖሪያ ከቫት ነፃ',
        figures: '42 ክፍሎች · 95.2% የተከራየ',
      },
      commercial: {
        zone: 'ፎቅ 1–4 · የንግድ ቢሮዎች',
        tax: '15% ቫት (አዋጅ 1341/2024) + የኪራይ ግብር',
        figures: '16 ቢሮዎች · 100% የተከራየ',
      },
      residential: {
        zone: 'ፎቅ 5–10 · መኖሪያ ቤቶች',
        tax: 'የመኖሪያ ኪራይ (ከቫት ነፃ) · የባለቤት ድርሻ',
        figures: '26 መኖሪያዎች · 92.3% የተከራየ',
      },
    },
  };

  const zoneEl = document.getElementById('hud-zone');
  const taxEl = document.getElementById('hud-tax');
  const figuresEl = document.getElementById('hud-figures');

  const renderZone = () => {
    const lang = document.documentElement.lang === 'am' ? 'am' : 'en';
    const info = (zoneCopy[lang] && zoneCopy[lang][activeZone]) || zoneCopy.en.all;
    if (zoneEl) zoneEl.textContent = info.zone;
    if (taxEl) taxEl.textContent = info.tax;
    if (figuresEl) figuresEl.textContent = info.figures;
  };

  document.querySelectorAll('[data-floor-filter]').forEach((btn) => {
    btn.addEventListener('click', () => {
      activeZone = btn.getAttribute('data-floor-filter') || 'all';
      document.querySelectorAll('[data-floor-filter]').forEach((b) => b.classList.remove('is-active'));
      btn.classList.add('is-active');
      renderZone();
      if (sceneCtrl) sceneCtrl.applyFilter(activeZone);
    });
  });

  // Dynamic Building Pricing Estimator (bilingual)
  const floorsSlider = document.getElementById('est-floors');
  const floorsVal = document.getElementById('est-floors-val');
  const estSummary = document.getElementById('est-summary');
  const estSaas = document.getElementById('est-saas');
  const estCustom = document.getElementById('est-custom');
  const estPilot = document.getElementById('est-pilot');
  const estMulti = document.getElementById('est-multiowner');
  const estPayroll = document.getElementById('est-payroll');
  const estSms = document.getElementById('est-sms');
  const estQuoteBtn = document.getElementById('est-quote-btn');

  let recalcEstimator = () => {};
  if (floorsSlider && estSaas && estCustom && estPilot) {
    let space = 'standard';
    let useType = 'mixed';

    const spaceUnits = { compact: 2.5, standard: 4.2, large: 8.0 };
    const spaceMult = { compact: 0.8, standard: 1.0, large: 1.35 };
    const useMult = { apartment: 0.85, office: 1.05, mixed: 1.2 };
    const useLabels = {
      en: {
        apartment: 'Apartments Only',
        office: 'Offices Only',
        mixed: 'Mixed-Use (Office + Apt)',
      },
      am: {
        apartment: 'መኖሪያ ቤቶች ብቻ',
        office: 'ቢሮዎች ብቻ',
        mixed: 'ድብልቅ (ቢሮ እና መኖሪያ)',
      },
    };

    const fmt = (n) => Math.round(n / 500) * 500;

    recalcEstimator = () => {
      const lang = document.documentElement.lang === 'am' ? 'am' : 'en';
      const floors = parseInt(floorsSlider.value, 10);
      const units = Math.round(floors * spaceUnits[space]);
      const addons =
        (estMulti?.checked ? 1800 : 0) +
        (estPayroll?.checked ? 1500 : 0) +
        (estSms?.checked ? 1200 : 0);

      const baseSaas = (3500 + floors * 750) * spaceMult[space] * useMult[useType] + addons;
      const saas = Math.max(4000, fmt(baseSaas));
      const custom = Math.max(150000, fmt((120000 + floors * 14500) * spaceMult[space] * useMult[useType] + addons * 12) / 1000 * 1000);
      const pilotSetup = Math.max(25000, fmt(25000 + floors * 2500) / 1000 * 1000);
      const pilotMo = Math.max(2500, fmt(saas * 0.28));

      const cur = lang === 'am' ? 'ብር' : 'ETB';
      const mo = lang === 'am' ? '/ወር' : '/mo';
      const setupWord = lang === 'am' ? 'መጫኛ' : 'setup';

      if (floorsVal) floorsVal.textContent = lang === 'am' ? `${floors} ፎቅ` : `${floors} Floors`;
      if (estSummary) {
        estSummary.textContent =
          lang === 'am'
            ? `${floors} ፎቅ ${useLabels.am[useType]} · ~${units} ክፍሎች`
            : `${floors}-Floor ${useLabels.en[useType]} · ~${units} Units`;
      }
      estSaas.innerHTML = `${saas.toLocaleString()} ${cur}<small>${mo}</small>`;
      estCustom.textContent = `${custom.toLocaleString()} ${cur}`;
      estPilot.innerHTML = `${pilotSetup.toLocaleString()} ${cur} <small>${setupWord} + ${pilotMo.toLocaleString()}${mo}</small>`;
    };

    floorsSlider.addEventListener('input', recalcEstimator);
    [estMulti, estPayroll, estSms].forEach((el) => el?.addEventListener('change', recalcEstimator));

    document.querySelectorAll('[data-space]').forEach((btn) => {
      btn.addEventListener('click', () => {
        document.querySelectorAll('[data-space]').forEach((b) => b.classList.remove('is-active'));
        btn.classList.add('is-active');
        space = btn.getAttribute('data-space') || 'standard';
        recalcEstimator();
      });
    });

    document.querySelectorAll('[data-use]').forEach((btn) => {
      btn.addEventListener('click', () => {
        document.querySelectorAll('[data-use]').forEach((b) => b.classList.remove('is-active'));
        btn.classList.add('is-active');
        useType = btn.getAttribute('data-use') || 'mixed';
        recalcEstimator();
        if (sceneCtrl) {
          const map = { apartment: 'residential', office: 'commercial', mixed: 'all' };
          sceneCtrl.applyFilter(map[useType] || 'all');
        }
      });
    });

    estQuoteBtn?.addEventListener('click', () => {
      const dialog = document.getElementById('walkthrough-dialog');
      const floorsInput = document.getElementById('floors-count');
      const buildingInput = document.getElementById('building-name');
      if (floorsInput) floorsInput.value = floorsSlider.value;
      if (buildingInput && !buildingInput.value) {
        buildingInput.placeholder = `${floorsSlider.value}-Floor ${useLabels.en[useType]}`;
      }
      dialog?.showModal();
    });

    recalcEstimator();
  }

  // Interactive App Screen Preview tabs (bilingual)
  let activePreview = 'overview';
  const previewData = {
    en: {
      overview: {
        kpis: [
          ['Cash on Hand', '1,482,500 ETB'],
          ['Collected This Month', '645,000 ETB'],
          ['Overdue Rent', '32,500 ETB'],
        ],
        rows: [
          ['Ground Floor · Bank Branch (15% VAT)', 'Paid · 145,000 ETB', 'is-good'],
          ['Floor 03 · Engineering Office (15% VAT)', 'Paid · 88,000 ETB', 'is-good'],
          ['Floor 08 · Apt 8B (Exempt)', 'Due · 32,500 ETB', 'is-warn'],
        ],
      },
      units: {
        kpis: [
          ['Total Mixed-Use Units', '42 Units'],
          ['Commercial Offices (1–4F)', '16 / 16 Occupied'],
          ['Apartments (5–10F)', '24 / 26 Occupied'],
        ],
        rows: [
          ['Floor 01–04 · Commercial Suites', '15% VAT Active', 'is-good'],
          ['Floor 05–09 · Family Apartments', 'VAT-Exempt Leases', 'is-good'],
          ['Floor 07 · Unit 7C Lease Renewal', 'Expiring in 18 Days', 'is-warn'],
        ],
      },
      tax: {
        kpis: [
          ['Output VAT (Commercial)', '64,500 ETB'],
          ['Input VAT (Receipts)', '11,200 ETB'],
          ['Rental Tax (Proc. 1395/2025)', 'Est. Per Co-Owner'],
        ],
        rows: [
          ['VAT Return · Commercial Floors 1–4', 'Net Payable: 53,300 ETB', 'is-warn'],
          ['Staff Payroll + Pension (7% / 11%)', 'Monthly Pay Run Sealed', 'is-good'],
          ['Fiscal Year · Hamle 1', 'Accountant Export Ready', 'is-good'],
        ],
      },
      approvals: {
        kpis: [
          ['Approval Threshold', '25,000 ETB'],
          ['Waiting 2nd Signature', '1 Expense'],
          ['Opening Position', 'Sealed by 2 Owners'],
        ],
        rows: [
          ['Generator Overhaul · 68,000 ETB', '1/2 Owners Signed · Pending', 'is-warn'],
          ['Elevator Maintenance · 14,500 ETB', 'Approved & Logged', 'is-good'],
          ['Audit Trail Enforcement', 'Append-Only · Immutable', 'is-good'],
        ],
      },
    },
    am: {
      overview: {
        kpis: [
          ['ያለ ጥሬ ገንዘብ', '1,482,500 ብር'],
          ['በዚህ ወር የተሰበሰበ', '645,000 ብር'],
          ['ያልተከፈለ ኪራይ', '32,500 ብር'],
        ],
        rows: [
          ['የመሬት ፎቅ · የባንክ ቅርንጫፍ (15% ቫት)', 'ተከፍሏል · 145,000 ብር', 'is-good'],
          ['3ኛ ፎቅ · የምህንድስና ቢሮ (15% ቫት)', 'ተከፍሏል · 88,000 ብር', 'is-good'],
          ['8ኛ ፎቅ · መኖሪያ 8B (ከቫት ነፃ)', 'የሚከፈል · 32,500 ብር', 'is-warn'],
        ],
      },
      units: {
        kpis: [
          ['ጠቅላላ ክፍሎች', '42 ክፍሎች'],
          ['የንግድ ቢሮዎች (1–4F)', '16 / 16 የተከራየ'],
          ['መኖሪያ ቤቶች (5–10F)', '24 / 26 የተከራየ'],
        ],
        rows: [
          ['ፎቅ 01–04 · የንግድ ቢሮዎች', '15% ቫት ንቁ ነው', 'is-good'],
          ['ፎቅ 05–09 · የመኖሪያ ቤቶች', 'ከቫት ነፃ ውሎች', 'is-good'],
          ['ፎቅ 07 · ክፍል 7C ውል ማደሻ', 'በ18 ቀናት ያልቃል', 'is-warn'],
        ],
      },
      tax: {
        kpis: [
          ['የውጤት ቫት (ንግድ)', '64,500 ብር'],
          ['የግብዓት ቫት (ደረሰኞች)', '11,200 ብር'],
          ['የኪራይ ገቢ ግብር (1395/2025)', 'በባለቤት ድርሻ ግምት'],
        ],
        rows: [
          ['የቫት ሪፖርት · ንግድ ፎቅ 1–4', 'የሚከፈል: 53,300 ብር', 'is-warn'],
          ['ደመወዝ እና ጡረታ (7% / 11%)', 'ወርሃዊ ክፍያ ታትሟል', 'is-good'],
          ['በጀት ዓመት · ሐምሌ 1', 'ለሂሳብ ባለሙያ ዝግጁ', 'is-good'],
        ],
      },
      approvals: {
        kpis: [
          ['የማጽደቂያ ገደብ', '25,000 ብር'],
          ['2ኛ ፊርማ የሚጠብቅ', '1 ወጪ'],
          ['የመነሻ ሂሳብ', 'በ2 ባለቤቶች ታትሟል'],
        ],
        rows: [
          ['የጀነሬተር ጥገና · 68,000 ብር', '1/2 ባለቤቶች ፈርመዋል · በመጠባበቅ ላይ', 'is-warn'],
          ['የሊፍት ጥገና · 14,500 ብር', 'ጸድቆ ተመዝግቧል', 'is-good'],
          ['የኦዲት መዝገብ ደህንነት', 'አይሰረዝም · የማይለወጥ', 'is-good'],
        ],
      },
    },
  };

  const renderPreview = () => {
    const lang = document.documentElement.lang === 'am' ? 'am' : 'en';
    const data = (previewData[lang] && previewData[lang][activePreview]) || previewData.en.overview;

    data.kpis.forEach(([label, val], idx) => {
      const lEl = document.getElementById(`pv-k${idx + 1}-label`);
      const vEl = document.getElementById(`pv-k${idx + 1}-val`);
      if (lEl) lEl.textContent = label;
      if (vEl) vEl.textContent = val;
    });

    const rowsEl = document.getElementById('pv-rows');
    if (rowsEl) {
      rowsEl.innerHTML = data.rows
        .map(
          ([title, status, cls]) =>
            `<div class="pv-row"><span>${title}</span><strong class="${cls}">${status}</strong></div>`
        )
        .join('');
    }
  };

  document.querySelectorAll('[data-preview]').forEach((tab) => {
    tab.addEventListener('click', () => {
      activePreview = tab.getAttribute('data-preview') || 'overview';
      document.querySelectorAll('[data-preview]').forEach((t) => {
        const active = t === tab;
        t.classList.toggle('is-active', active);
        t.setAttribute('aria-selected', String(active));
      });
      renderPreview();
    });
  });

  // English / Amharic (EN | አማ) Language Toggle (full-page coverage)
  const langBtn = document.getElementById('lang-toggle');
  if (langBtn) {
    // Remembered across pages, so clicking through to /demo keeps the choice.
    let lang = savedLang();
    const applyLang = (nextLang) => {
      lang = nextLang;
      document.documentElement.lang = lang;
      langBtn.textContent = lang === 'en' ? 'EN · አማ' : 'አማ · EN';
      const strings = TRANSLATIONS[lang];
      document.querySelectorAll('[data-i18n]').forEach((el) => {
        const key = el.getAttribute('data-i18n');
        if (key && strings[key]) el.innerHTML = strings[key];
      });
      if (motionLabel && sceneCtrl) {
        const paused = sceneCtrl.state.paused;
        motionLabel.textContent =
          lang === 'am' ? (paused ? '3D አስነሳ' : '3D አቁም') : paused ? 'Play 3D' : 'Pause 3D';
      }
      renderZone();
      renderPreview();
      recalcEstimator();
    };

    // Every render function applyLang calls is defined above this point, so
    // applying a stored choice here is the same work the click handler does.
    if (lang !== 'en') applyLang(lang);

    langBtn.addEventListener('click', () => {
      const next = lang === 'en' ? 'am' : 'en';
      saveLang(next);
      applyLang(next);
    });
  }

  // Android App deep-link with desktop web fallback
  const isAndroid = /Android/i.test(navigator.userAgent);
  document.querySelectorAll('[data-android-launch]').forEach((link) => {
    link.addEventListener('click', (e) => {
      if (!isAndroid) {
        e.preventDefault();
        window.location.href = '/app/';
      }
    });
  });

  // Pause / Resume 3D Motion button (WCAG 2.2.2)
  const motionBtn = document.getElementById('toggle-motion-btn');
  const motionLabel = document.getElementById('motion-label');
  if (motionBtn && motionLabel && sceneCtrl) {
    const syncMotionLabel = () => {
      const paused = sceneCtrl.state.paused;
      motionBtn.setAttribute('data-paused', String(paused));
      motionLabel.textContent = paused ? 'Play 3D' : 'Pause 3D';
    };
    syncMotionLabel();
    motionBtn.addEventListener('click', () => {
      sceneCtrl.setPaused(!sceneCtrl.state.paused);
      syncMotionLabel();
    });
  }

  // Native <dialog> walkthrough modal with WhatsApp / Telegram handoff
  const dialog = document.getElementById('walkthrough-dialog');
  const planSelect = document.getElementById('plan-select');
  const cancelBtn = document.getElementById('dialog-cancel');
  const form = document.getElementById('walkthrough-form');
  const statusEl = document.getElementById('form-status');
  const handoffBox = document.getElementById('handoff-actions');
  const waLink = document.getElementById('wa-handoff');
  const tgLink = document.getElementById('tg-handoff');
  const copyBtn = document.getElementById('copy-handoff');

  if (dialog) {
    let lastSummaryText = '';

    document.querySelectorAll('[data-open-walkthrough]').forEach((trigger) => {
      trigger.addEventListener('click', () => {
        const plan = trigger.getAttribute('data-plan');
        if (plan && planSelect) planSelect.value = plan;
        if (statusEl) statusEl.textContent = '';
        if (handoffBox) handoffBox.hidden = true;
        dialog.showModal();
      });
    });

    cancelBtn?.addEventListener('click', () => dialog.close('cancel'));

    form?.addEventListener('submit', (e) => {
      e.preventDefault();
      const data = new FormData(form);
      const building = data.get('buildingName');
      const floors = data.get('floors');
      const plan = data.get('plan');
      const contact = data.get('contact');
      const est = document.getElementById('est-summary')?.textContent || '';
      const saas = document.getElementById('est-saas')?.textContent || '';

      lastSummaryText =
        `Tewekay Profile Walkthrough Request\n` +
        `Building: ${building}\n` +
        `Floors: ${floors}\n` +
        `Plan: ${plan}\n` +
        (est ? `Profile: ${est} (${saas})\n` : '') +
        `Contact: ${contact}`;

      const encoded = encodeURIComponent(lastSummaryText);
      if (waLink) waLink.href = `https://wa.me/?text=${encoded}`;
      if (tgLink) tgLink.href = `https://t.me/share/url?url=${encodeURIComponent(window.location.href)}&text=${encoded}`;
      if (handoffBox) handoffBox.hidden = false;
      if (statusEl) {
        statusEl.textContent = `Walkthrough summary ready for "${building}". Send it via WhatsApp, Telegram, or copy below.`;
      }
    });

    copyBtn?.addEventListener('click', async () => {
      if (!lastSummaryText || !navigator.clipboard) return;
      await navigator.clipboard.writeText(lastSummaryText);
      if (statusEl) statusEl.textContent = 'Summary copied to clipboard.';
    });
  }
}

/* ============================================================================
 * Boot
 * ========================================================================== */
function boot() {
  initNavbar();
  const sceneCtrl = initBuildingScene();
  initInteractions(sceneCtrl);
  initAnimations(sceneCtrl);
}

if (document.readyState === 'loading') {
  window.addEventListener('DOMContentLoaded', boot);
} else {
  boot();
}
