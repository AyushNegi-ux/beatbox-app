  // Card focus mode: rest the cursor on the mint card for 3
  // seconds — or click its body, never the link box or the
  // buttons — and it lifts to the centre of the screen over a
  // dim veil, leaning with the cursor while it is up. It
  // settles back on ONE gesture only: a press on the veil
  // itself (Mahdi's call, 2026-12-03 — leaving the card,
  // Escape and resizes never close it).
  //
  // The engine is deliberately small, and the card never
  // leaves its seat: no reparenting, no fixed positioning, no
  // spacer, no inline sizes. Its centre and size are measured
  // once at open; from then on a single rAF loop drives one
  // transform — translate, scale, lean — and the compositor
  // does all the work. The flights out and home are
  // fixed-duration tweens that land exactly on their last
  // frame; only the lean tracks by exponential approach,
  // because following a hand is not a journey with an end.
  //
  // The lean is under two protections. It stays asleep
  // until an opening has fully settled — the flight landed
  // AND the veil's fade done — so the card never starts
  // following the hand while it is still taking its place,
  // and it rests flat for as long as the platform menu is
  // open over the card, so the card cannot lean out from
  // under its own menu. Closing locks it the same way.
  // The target is fitted to the viewport with margin at
  // measure time, so the card cannot leave the screen by
  // construction. While focused and settled the loop parks;
  // a pointer move or a resize wakes it. Closing reverses
  // the same flight, and teardown is three removals — the
  // class, the transform, the body flag — nothing else was
  // ever touched, so nothing can be left behind.
  (function () {
    var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    var fine = window.matchMedia('(hover: hover) and (pointer: fine)').matches;
    var card = document.querySelector('.card');
    if (!card || reduce || !fine) return;
    var scroller = document.querySelector('.scroll');

    var HOVER_MS = 3000;   // rest time that opens the mode
    var SETTLE_MS = 500;   // the lean's settle lock: armed at open, restarted at landing
    var DUR_IN = 260;      // flight out, ms — fixed, lands exactly
    var DUR_OUT = 200;     // flight home, ms — a landing, not a jump cut
    var TAU_LEAN = 40;     // lean constant: attached to the hand
    var MAX_SCALE = 1.4;
    var FIT_W = 0.86, FIT_H = 0.78;  // of the viewport; corners stay in
    var LEAN_RY = 6, LEAN_RX = 4, LEAN_GAIN = 2.2;

    var veil = document.createElement('div');
    veil.className = 'focus-veil';
    document.body.appendChild(veil);

    var mode = 'idle';     // idle | entering | focused | exiting
    var raf = 0, last = 0, guardUntil = 0, hoverTimer = 0;
    var platMenu = document.getElementById('platMenu');
    var savedOverflow = '';
    var homeW = 0, homeH = 0;
    var cur = { x: 0, y: 0, s: 1, rx: 0, ry: 0 };
    var tgt = { x: 0, y: 0, s: 1, rx: 0, ry: 0 };
    var from = { x: 0, y: 0, s: 1 };
    var flightT0 = 0, flightDur = 0;

    function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }
    function kick() { if (!raf) raf = requestAnimationFrame(frame); }
    function write() {
      card.style.transform = 'perspective(1100px) translate3d(' + cur.x.toFixed(1) + 'px, ' + cur.y.toFixed(1) + 'px, 0) scale(' + cur.s.toFixed(3) + ') rotateX(' + cur.rx.toFixed(2) + 'deg) rotateY(' + cur.ry.toFixed(2) + 'deg)';
    }

    // Measure the card where it sits and fit the flight's
    // target: the viewport's centre, at a scale whose corners
    // stay inside the screen even leaned hard.
    function measure() {
      var r = card.getBoundingClientRect();
      homeW = r.width; homeH = r.height;
      tgt.x = window.innerWidth / 2 - (r.left + r.width / 2);
      tgt.y = window.innerHeight / 2 - (r.top + r.height / 2);
      tgt.s = Math.min(MAX_SCALE, FIT_W * window.innerWidth / r.width, FIT_H * window.innerHeight / r.height);
      if (tgt.s < 1) tgt.s = 1;
    }

    function frame(now) {
      raf = 0;
      var dt = last ? clamp(now - last, 1, 50) : 16.7;
      last = now;
      // The lean tracks by exponential approach — a following
      // motion with no destination, glued to the hand by the
      // short time constant.
      var tl = 1 - Math.exp(-dt / TAU_LEAN);
      cur.rx += (tgt.rx - cur.rx) * tl;
      cur.ry += (tgt.ry - cur.ry) * tl;
      if (mode === 'entering' || mode === 'exiting') {
        // A flight carries no lean, by construction: the
        // lean's current and target are held at zero for
        // the whole journey, whatever any handler asked
        // for, and landing restarts the settle lock — the
        // lean wakes a full SETTLE_MS after the card has
        // arrived, not after it merely set off.
        cur.rx = 0; cur.ry = 0; tgt.rx = 0; tgt.ry = 0;
        // The flights are fixed-duration tweens with a hard
        // landing: easeOutQuart covers most of the distance at
        // once and still arrives at exactly p = 1 — no
        // asymptotic tail creeping the last pixels, which is
        // what made the old exponential flight feel slow.
        if (!flightT0) flightT0 = now;
        var p = clamp((now - flightT0) / flightDur, 0, 1);
        var e = 1 - Math.pow(1 - p, 4);
        cur.x = from.x + (tgt.x - from.x) * e;
        cur.y = from.y + (tgt.y - from.y) * e;
        cur.s = from.s + (tgt.s - from.s) * e;
        write();
        if (p >= 1) {
          if (mode === 'entering') { mode = 'focused'; guardUntil = now + SETTLE_MS; }
          else { teardown(); return; }
        }
        kick();
        return;
      }
      write();
      if (mode === 'focused' && Math.abs(tgt.rx - cur.rx) < 0.01 && Math.abs(tgt.ry - cur.ry) < 0.01) {
        // Settled: land exactly on the lean target and park
        // the loop until a pointer move or a resize wakes it.
        cur.rx = tgt.rx; cur.ry = tgt.ry;
        write();
        return;
      }
      if (mode !== 'idle') kick();
    }

    function open() {
      if (mode !== 'idle') return;
      // The platform menu (service.js) is anchored to the
      // card's resting geometry; it listens for this and
      // dismisses itself on either flight.
      document.dispatchEvent(new CustomEvent('auraflac:focus'));
      // The tracking lock: the lean wakes only once the
      // opening has fully settled (see SETTLE_MS above).
      guardUntil = performance.now() + SETTLE_MS;
      measure();
      cur.x = 0; cur.y = 0; cur.s = 1; cur.rx = 0; cur.ry = 0;
      tgt.rx = 0; tgt.ry = 0;
      from.x = 0; from.y = 0; from.s = 1;
      flightT0 = 0; flightDur = DUR_IN;
      last = 0;
      veil.classList.add('on');
      document.body.classList.add('card-focus');
      if (scroller) { savedOverflow = scroller.style.overflow || ''; scroller.style.overflow = 'hidden'; }
      card.classList.add('focused');
      mode = 'entering';
      kick();
    }

    function close() {
      if (mode !== 'entering' && mode !== 'focused') return;
      // Locked again from the first frame of the way home.
      guardUntil = performance.now() + DUR_OUT + SETTLE_MS;
      document.dispatchEvent(new CustomEvent('auraflac:focus'));
      from.x = cur.x; from.y = cur.y; from.s = cur.s;
      flightT0 = 0; flightDur = DUR_OUT;
      tgt.x = 0; tgt.y = 0; tgt.s = 1; tgt.rx = 0; tgt.ry = 0;
      veil.classList.remove('on');
      mode = 'exiting';
      kick();
    }

    function teardown() {
      mode = 'idle';
      card.classList.remove('focused');
      card.style.transform = '';
      document.body.classList.remove('card-focus');
      if (scroller) scroller.style.overflow = savedOverflow;
    }

    function cancelHover() { if (hoverTimer) { clearTimeout(hoverTimer); hoverTimer = 0; } }

    card.addEventListener('pointerenter', function () {
      if (mode !== 'idle') return;
      cancelHover();
      hoverTimer = setTimeout(function () { hoverTimer = 0; open(); }, HOVER_MS);
    });
    card.addEventListener('pointerleave', cancelHover);
    card.addEventListener('pointerdown', cancelHover);
    card.addEventListener('click', function (e) {
      if (e.target.closest('.urlbox, button')) return;
      cancelHover();
      open();
    });
    veil.addEventListener('click', close);

    // The lean answers the pointer anywhere on the window,
    // measured against the card's rendered size at the
    // viewport's centre: the full lean arrives well before
    // the cursor reaches the card's edge, and off the card
    // the lean rests flat.
    window.addEventListener('pointermove', function (e) {
      if (mode !== 'focused') return;
      // The two protections: no tracking until the opening
      // has fully settled, and none while the platform
      // menu is open over the card — the lean rests flat
      // under the menu and wakes when it closes.
      if (performance.now() < guardUntil) return;
      if (platMenu && !platMenu.hidden) {
        if (tgt.rx !== 0 || tgt.ry !== 0) { tgt.rx = 0; tgt.ry = 0; kick(); }
        return;
      }
      var hw = homeW * cur.s / 2, hh = homeH * cur.s / 2;
      var dx = e.clientX - window.innerWidth / 2;
      var dy = e.clientY - window.innerHeight / 2;
      if (Math.abs(dx) > hw || Math.abs(dy) > hh) { tgt.rx = 0; tgt.ry = 0; }
      else {
        tgt.ry = clamp(dx / hw * LEAN_GAIN, -1, 1) * LEAN_RY;
        tgt.rx = -clamp(dy / hh * LEAN_GAIN, -1, 1) * LEAN_RX;
      }
      kick();
    }, { passive: true });

    // A resize never closes the mode; the target is simply
    // re-measured from the card's seat and the flight
    // retargets mid-air.
    window.addEventListener('resize', function () {
      if (mode !== 'entering' && mode !== 'focused') return;
      var t = card.style.transform;
      card.style.transform = '';
      measure();
      card.style.transform = t;
      kick();
    });
  })();
