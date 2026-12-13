// Three.js tower scene, the custom cursor, and the generic section-reveal
// pattern — the reusable third of app.js, extracted so demo.html can carry
// the same visual language without dragging in the hero HUD, the pricing
// estimator, the onboarding timeline or anything else that only exists on
// the landing page.
//
// index.html's behaviour must not change by this extraction: every function
// here is byte-for-byte what app.js used to define inline.

import * as THREE from 'three';

export function initBuildingScene() {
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

  // One uniform colour wash across every floor, for demo.html's "who you
  // are" section: gold for the owner, emerald for finance, a dimmed grey
  // read as "same building, read-only" for the stakeholder. null restores
  // each floor to its own ordinary colour (gold for the commercial floors,
  // emerald for the residential ones) — the resting state applyFilter also
  // assumes, so the two never fight over what "normal" looks like.
  //
  // glassMat.emissive is what this actually has to tween: it is the floor's
  // whole visible face, built once per floor from a dim, type-specific
  // colour (0x2b210e warm / 0x10241c dark green) that trimMat/lineMat's
  // brighter accent band sits on top of but never dominates. The first cut
  // of this only tweened the accent and the wash was invisible. Restoring
  // "null" needs each floor's OWN original, so it is captured once here
  // rather than guessed back from commercialColor/residentialColor, which
  // are brighter than the glass was ever built with.
  //
  // trimMat.emissiveIntensity is deliberately left alone: renderFrame below
  // overwrites it every frame for the active-floor pulse (state.filter is
  // always 'all' on this page), so tweening it here would only ever lose.
  const goldGlow = new THREE.Color(0xffe088);
  const emeraldGlow = new THREE.Color(0x4a9d7c);
  const dimGrey = new THREE.Color(0x3a3a3a);
  floors.forEach((f) => {
    f.restGlass = f.glassMat.emissive.clone();
  });

  const setGlow = (role) => {
    const dimmed = role === 'stakeholder';
    floors.forEach((f) => {
      const target =
        role === 'owner' ? goldGlow
        : role === 'finance' ? emeraldGlow
        : dimmed ? dimGrey
        : f.isCommercial ? commercialColor : residentialColor;
      const glassTarget = role && !dimmed ? target : dimmed ? dimGrey : f.restGlass;
      const glassIntensity = dimmed ? 0.18 : role ? 0.9 : 0.35;
      const lineOpacity = dimmed ? 0.14 : 0.42;
      // Colour alone does not read as "dimmed": the scene's fixed gold and
      // emerald point lights go on bathing every surface regardless of what
      // its own material says, so a merely-grey floor still picks up a gold
      // or green cast from them. Fading the floor out — lower opacity on
      // every material, not just a colour shift — is what actually reads as
      // muted on screen, and it is the one thing those lights cannot undo.
      const glassOpacity = dimmed ? 0.4 : 0.9;
      const trimOpacity = dimmed ? 0.35 : 0.95;
      if (typeof window.gsap === 'undefined') {
        f.trimMat.color.copy(target);
        f.lineMat.color.copy(target);
        f.glassMat.emissive.copy(glassTarget);
        f.glassMat.emissiveIntensity = glassIntensity;
        f.glassMat.opacity = glassOpacity;
        f.trimMat.opacity = trimOpacity;
        f.lineMat.opacity = lineOpacity;
        return;
      }
      const tween = { duration: 0.6, ease: 'power2.out' };
      window.gsap.to(f.trimMat.color, { r: target.r, g: target.g, b: target.b, ...tween });
      window.gsap.to(f.lineMat.color, { r: target.r, g: target.g, b: target.b, ...tween });
      window.gsap.to(f.glassMat.emissive, { r: glassTarget.r, g: glassTarget.g, b: glassTarget.b, ...tween });
      window.gsap.to(f.glassMat, { emissiveIntensity: glassIntensity, opacity: glassOpacity, ...tween });
      window.gsap.to(f.trimMat, { opacity: trimOpacity, ...tween });
      window.gsap.to(f.lineMat, { opacity: lineOpacity, ...tween });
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
    setGlow,
    setPaused(paused) {
      state.paused = paused;
    },
    destroy() {
      cancelAnimationFrame(rafId);
      window.removeEventListener('resize', onResize);
    },
  };
}

/// The custom [ ] cursor and the magnetic pull on .magnetic buttons.
/// Self-contained — no scene controller needed, just DOM elements any page
/// may or may not have.
export function initCursorAndMagnets() {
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
      const f = bar.dataset.floor;
      const label = f === '-1' ? 'B' : f === '0' ? 'G' : `${f}F`;
      bar.addEventListener('pointerenter', () => setCursorState(true, label));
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
}

/// The two-layer reveal every .section-pad / .section-head on the site
/// already gets: a scrubbed parallax as the section's head scrolls into
/// view, then its children staggering in. Both are pure class-selector
/// sweeps — no page-specific markup — so any page with the same classes
/// gets the same motion for free.
export function revealSections() {
  if (typeof window.gsap === 'undefined') return;
  const gsap = window.gsap;
  if (window.ScrollTrigger) gsap.registerPlugin(window.ScrollTrigger);
  if (!window.ScrollTrigger) return;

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
}
