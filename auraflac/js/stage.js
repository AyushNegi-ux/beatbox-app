  // Presentation only — nothing in here touches the service.
  // The stage system: the equalizer ring, the spec ticker,
  // the grab-and-tumble motion of the 3D stage, the cursor
  // glow the page's cards share,
  // and the top bar's measured fit and liquid-glass lens.
  // It also conducts the stage's entrance choreography and
  // runs the visibility governor that parks every animated
  // system the moment it leaves the screen.
  (function () {
    var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    // Equalizer ring: 56 bars standing on a circle around the disc.
    // Each bar is a positioned shell; the bounce runs on its child,
    // so the two transforms never fight. Heights and timing vary by
    // index for an organic, never-repeating feel.
    var ring = document.getElementById('eqRing');
    if (ring) {
      var N = 56, frag = document.createDocumentFragment();
      for (var i = 0; i < N; i++) {
        var bar = document.createElement('span');
        bar.className = 'bar';
        var h = 6 + ((i * 7) % 5) + ((i % 3) * 0.7);
        bar.style.height = h.toFixed(1) + 'cqw';
        bar.style.transform = 'rotate(' + (i * 360 / N).toFixed(2) + 'deg) translateY(28.5cqw)';
        var inner = document.createElement('i');
        inner.style.animationDuration = (0.9 + (i % 5) * 0.14).toFixed(2) + 's';
        inner.style.animationDelay = (-(i * 0.07)).toFixed(2) + 's';
        bar.appendChild(inner);
        frag.appendChild(bar);
      }
      ring.appendChild(frag);
    }

    // The disc's two face words are written letter by
    // letter in the choreography: split them into letter
    // spans now, each carrying its place in its word.
    document.querySelectorAll('.disc b, .disc small').forEach(function (el) {
      var text = el.textContent, lfrag = document.createDocumentFragment();
      for (var i = 0; i < text.length; i++) {
        var ch = document.createElement('span');
        ch.className = 'dch';
        ch.style.setProperty('--i', i);
        ch.textContent = text[i];
        lfrag.appendChild(ch);
      }
      el.textContent = '';
      el.appendChild(lfrag);
    });

    // Ticker, a measured engine. The old build slid a CSS
    // track by -50%: its widths came from offsetWidth, whose
    // integer rounding left the seam up to half a pixel out
    // on every loop, and any rebuild restarted the slide
    // where it stood. This one instead:
    //  - measures one set with getBoundingClientRect, whose
    //    sub-pixel width is the loop's true step;
    //  - lays out only as many copies as the view plus one
    //    step needs, never a guessed count;
    //  - drives the track with the Web Animations API, one
    //    step per loop at the strip's long-standing speed
    //    (one set width per 30s), on the compositor;
    //  - rebuilds (fonts landing, a resize that changes the
    //    maths) without a jump: the new drive starts at the
    //    old drive's phase;
    //  - keeps its copies out of the accessibility tree and
    //    the tab order — only the first set is real;
    //  - and parks under the visibility governor below.
    var track = document.getElementById('tickerTrack');
    var tickView = track ? track.parentElement : null;
    var tickAnim = null, tickStep = 0, tickCopies = 0, tickOnScreen = true;
    var tickApply = function () {
      if (!tickAnim) return;
      if (tickOnScreen && !document.hidden) tickAnim.play();
      else tickAnim.pause();
    };
    if (track && !reduce && track.animate) {
      var tickSet = track.children[0];
      var buildTicker = function () {
        if (!tickSet) return;
        var step = tickSet.getBoundingClientRect().width;
        var viewW = tickView.clientWidth;
        if (!step || !viewW) return;
        var copies = Math.max(2, Math.ceil((viewW + step) / step));
        if (tickAnim && copies === tickCopies && Math.abs(step - tickStep) < 0.01) return;
        var phase = 0;
        if (tickAnim) {
          phase = (tickAnim.currentTime || 0) / 30000;
          tickAnim.cancel();
        }
        tickStep = step; tickCopies = copies;
        var frag = document.createDocumentFragment();
        frag.appendChild(tickSet);
        for (var n = 1; n < copies; n++) {
          var clone = tickSet.cloneNode(true);
          clone.setAttribute('aria-hidden', 'true');
          clone.inert = true;
          frag.appendChild(clone);
        }
        track.textContent = '';
        track.appendChild(frag);
        tickAnim = track.animate(
          [{ transform: 'translateX(0px)' }, { transform: 'translateX(' + (-step) + 'px)' }],
          { duration: 30000, iterations: Infinity, easing: 'linear' }
        );
        tickAnim.currentTime = (phase % 1) * 30000;
        tickApply();
      };
      buildTicker();
      if (document.fonts && document.fonts.ready) document.fonts.ready.then(buildTicker);
      var tickTimer = null;
      window.addEventListener('resize', function () {
        clearTimeout(tickTimer);
        tickTimer = setTimeout(buildTicker, 200);
      });
      document.addEventListener('visibilitychange', tickApply);
    }

    // The visibility governor: one observer watching the
    // page's animated systems. Whatever leaves the screen
    // stops moving — the stage's CSS animations park under
    // its .offscreen class (css/stage.css), and the
    // ticker's drive, which CSS cannot reach, is paused
    // and resumed here. A hidden tab parks the ticker too
    // (see tickApply above).
    var stageEl = document.getElementById('stage');
    if ('IntersectionObserver' in window) {
      var governor = new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          en.target.classList.toggle('offscreen', !en.isIntersecting);
          if (tickView && en.target === tickView) {
            tickOnScreen = en.isIntersecting;
            tickApply();
          }
        });
      }, { threshold: 0.02 });
      if (tickView) governor.observe(tickView);
      if (stageEl) governor.observe(stageEl);
    }

    // Top bar fit: the capsule floats over the scroller,
    // and the scroller's top inset (--barh) is the
    // capsule's own bottom edge — its float offset plus
    // its height — measured, never guessed, so the
    // resting page sits exactly clear of it on any
    // screen, and re-measured when the fonts land or the
    // window changes size. Same rhythm as the ticker.
    var bar = document.querySelector('header');
    if (bar) {
      var fitBar = function () {
        document.documentElement.style.setProperty('--barh', (bar.offsetTop + bar.offsetHeight) + 'px');
      };
      fitBar();
      if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitBar);
      var barTimer = null;
      window.addEventListener('resize', function () {
        clearTimeout(barTimer);
        barTimer = setTimeout(fitBar, 200);
      });
    }

    // Capsule compaction: shrink once the page is truly
    // under way, restore only at the very top — the gap
    // between the two thresholds is the hysteresis that
    // keeps the edge from flickering mid-gesture.
    var scroller = document.querySelector('.scroll');
    if (bar && scroller) {
      var onScroll = function () {
        var y = scroller.scrollTop;
        if (y > 16) bar.classList.add('compact');
        else if (y < 2) bar.classList.remove('compact');
      };
      scroller.addEventListener('scroll', onScroll, { passive: true });
      onScroll();
    }

    // Liquid glass: the capsule is a lens, not a frost.
    // Two canvas maps are drawn from the capsule's own
    // shape — a rounded-rect SDF — and one SVG backdrop
    // filter spends them:
    //  - a displacement map bends the page at the rim
    //    (convex squircle profile, Snell's law at IOR
    //    1.5, sampled inward around the neutral 128),
    //    three times at staggered scales so the rim
    //    fringes faintly red-to-blue, as real glass does;
    //  - a specular map lights the rim from the
    //    surface's own normals, bright where the glass
    //    faces the light above, gone where it turns away.
    // Chromium only: the SVG backdrop filter draws
    // nothing in Safari/Firefox, so the lens is switched
    // on by a Chromium brand check — never by @supports,
    // which passes in browsers that render nothing — and
    // every other browser keeps the frost layer. The
    // maps are rebuilt only when the capsule changes
    // size, never on scroll or movement.
    if (bar && navigator.userAgentData &&
        navigator.userAgentData.brands.some(function (b) { return b.brand === 'Chromium'; })) {
      var NS = 'http://www.w3.org/2000/svg';
      var mk = function (tag, attrs) {
        var el = document.createElementNS(NS, tag);
        for (var k in attrs) el.setAttribute(k, attrs[k]);
        return el;
      };
      var svg = mk('svg', { width: '0', height: '0', 'aria-hidden': 'true' });
      svg.style.position = 'absolute';
      var filter = mk('filter', { id: 'auraflac-lg', x: '0', y: '0', width: '100%', height: '100%', 'color-interpolation-filters': 'sRGB' });
      var feDispMap = mk('feImage', { preserveAspectRatio: 'none', result: 'dispmap' });
      var feSpecMap = mk('feImage', { preserveAspectRatio: 'none', result: 'specmap' });
      filter.appendChild(feDispMap); filter.appendChild(feSpecMap);
      filter.appendChild(mk('feGaussianBlur', { in: 'SourceGraphic', stdDeviation: '0.4', result: 'soft' }));
      // Chromatic passes: one displacement per channel,
      // the outer channels bent a breath wider/narrower.
      var pass = function (scale, matrix, aRow, out) {
        filter.appendChild(mk('feDisplacementMap', { in: 'soft', in2: 'dispmap', scale: scale, xChannelSelector: 'R', yChannelSelector: 'G', result: out + '0' }));
        filter.appendChild(mk('feColorMatrix', { in: out + '0', type: 'matrix', values: matrix + aRow, result: out }));
      };
      // Every pass keeps the backdrop's alpha: SVG
      // colours are premultiplied, so a pass that zeroes
      // alpha has its colour clamped away with it — an
      // earlier build lost the red and green passes to
      // exactly that and the whole bar went blue. With
      // alpha intact, screen-blending the passes is
      // exact addition, channel by channel.
      pass('59', '1 0 0 0 0  0 0 0 0 0  0 0 0 0 0 ', ' 0 0 0 0 1', 'dR');
      pass('55', '0 0 0 0 0  0 1 0 0 0  0 0 0 0 0 ', ' 0 0 0 0 1', 'dG');
      pass('51', '0 0 0 0 0  0 0 0 0 0  0 0 1 0 0 ', ' 0 0 0 0 1', 'dB');
      filter.appendChild(mk('feBlend', { in: 'dR', in2: 'dG', mode: 'screen', result: 'rg' }));
      filter.appendChild(mk('feBlend', { in: 'rg', in2: 'dB', mode: 'screen', result: 'bent' }));
      filter.appendChild(mk('feColorMatrix', { in: 'bent', type: 'saturate', values: '1.5', result: 'sat' }));
      // No frost in the lens: the glass stays clear
      // through its centre as well as its rim — the
      // blur lives only in the fallback layer other
      // browsers get. The specular map screens its
      // light over the bent image.
      filter.appendChild(mk('feBlend', { in: 'sat', in2: 'specmap', mode: 'screen' }));
      svg.appendChild(filter);
      document.body.appendChild(svg);

      // The rim's bend strength, from the squircle
      // profile's slope run through Snell's law and
      // normalised to its own peak: 1 at the rim itself,
      // 0 where the bezel meets the flat centre.
      var SAMPLES = 256;
      var bend = new Float32Array(SAMPLES + 1);
      (function () {
        var height = function (u) { return Math.pow(1 - Math.pow(1 - u, 4), 0.25); };
        var raw = new Float32Array(SAMPLES + 1), peak = 0, i, slope, th;
        for (i = 0; i <= SAMPLES; i++) {
          var u = i / SAMPLES;
          slope = (height(Math.min(1, u + 1 / SAMPLES)) - height(u)) * SAMPLES;
          if (slope > 4) slope = 4;
          th = Math.atan(slope);
          raw[i] = Math.tan(th - Math.asin(Math.sin(th) / 1.5));
          if (raw[i] > peak) peak = raw[i];
        }
        for (i = 0; i <= SAMPLES; i++) bend[i] = peak ? raw[i] / peak : 0;
      })();

      var sdf = function (px, py, hw, hh, r) {
        var qx = Math.abs(px) - (hw - r), qy = Math.abs(py) - (hh - r);
        var ax = Math.max(qx, 0), ay = Math.max(qy, 0);
        return Math.sqrt(ax * ax + ay * ay) + Math.min(Math.max(qx, qy), 0) - r;
      };

      // One pass over the pixels writes both maps:
      // the SDF and its gradient are shared work.
      var buildMaps = function (w, h) {
        var mkCanvas = function () {
          var cv = document.createElement('canvas');
          cv.width = w; cv.height = h;
          return [cv, cv.getContext('2d')];
        };
        var dC = mkCanvas(), sC = mkCanvas();
        var dImg = dC[1].createImageData(w, h), sImg = sC[1].createImageData(w, h);
        var dD = dImg.data, sD = sImg.data;
        var hw = w / 2, hh = h / 2, radius = hh, bezel = 20;
        // The light hangs above, a touch to the left.
        var lx = -0.330, ly = -0.944;
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            var idx = (y * w + x) * 4;
            var px = x + 0.5 - hw, py = y + 0.5 - hh;
            var d = -sdf(px, py, hw, hh, radius);
            var rC = 128, gC = 128, spec = 0;
            if (d > 0) {
              if (d < bezel) {
                var gx = sdf(px + 1, py, hw, hh, radius) - sdf(px - 1, py, hw, hh, radius);
                var gy = sdf(px, py + 1, hw, hh, radius) - sdf(px, py - 1, hw, hh, radius);
                var gl = Math.sqrt(gx * gx + gy * gy) || 1;
                var nx = gx / gl, ny = gy / gl;
                var mag = bend[Math.round((d / bezel) * SAMPLES)];
                rC = Math.round(128 - nx * mag * 127);
                gC = Math.round(128 - ny * mag * 127);
                var facing = nx * lx + ny * ly;
                if (facing > 0) spec = Math.pow(facing, 1.5) * mag;
              }
            }
            dD[idx] = rC; dD[idx + 1] = gC; dD[idx + 2] = 128; dD[idx + 3] = 255;
            var sv = Math.round(spec * 0.5 * 255);
            sD[idx] = sv; sD[idx + 1] = sv; sD[idx + 2] = sv; sD[idx + 3] = 255;
          }
        }
        dC[1].putImageData(dImg, 0, 0); sC[1].putImageData(sImg, 0, 0);
        var put = function (fe, cv) {
          fe.setAttribute('href', cv.toDataURL());
          fe.setAttribute('width', w);
          fe.setAttribute('height', h);
        };
        put(feDispMap, dC[0]); put(feSpecMap, sC[0]);
      };

      var mapW = 0, mapH = 0, mapTimer = null;
      var fitGlass = function () {
        var w = Math.round(bar.clientWidth), h = Math.round(bar.clientHeight);
        if (!w || !h || (w === mapW && h === mapH)) return;
        mapW = w; mapH = h;
        buildMaps(w, h);
        bar.classList.add('lg-on');
      };
      fitGlass();
      if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitGlass);
      if (window.ResizeObserver) new ResizeObserver(function () {
        clearTimeout(mapTimer);
        mapTimer = setTimeout(fitGlass, 150);
      }).observe(bar);
    }

    // The stage's conductor: the entrance hands over the
    // moment with an auraflac:enter event, and the acts in
    // css/stage.css run off the .staged class added here;
    // the equaliser's gate (.eq-on) opens on the last
    // beat, 2.9s in. Two safeties: with no entrance in the
    // page the stage conducts itself at once, and if the
    // hand-over never arrives it starts anyway — a stage
    // left unassembled is the one outcome refused here.
    var stageEntered = false;
    function enterStage() {
      if (!stageEl || stageEntered) return;
      stageEntered = true;
      stageEl.classList.add('staged');
      setTimeout(function () { stageEl.classList.add('eq-on'); }, 2900);
    }
    if (stageEl) {
      stageEl.addEventListener('auraflac:enter', enterStage);
      if (!document.documentElement.classList.contains('en')) enterStage();
      else setTimeout(enterStage, 6000);
    }

    // Stage motion, one rAF loop, three acts:
    //  - hover (fine pointers): the disc leans a few degrees
    //    toward the cursor.
    //  - grab (mouse/pen held): the lean grows into a full 3D
    //    tumble that follows the hand around the centre —
    //    circle your hand and the disc rolls in space under
    //    it, like a hologram you are pushing around.
    //  - release: the pose holds for 5 quiet seconds, then
    //    eases home to rest. The rings keep their own spins
    //    throughout; this layer only leans the whole stage.
    //    Touch never grabs — the stage keeps native scrolling
    //    so visitors heading for the link never get trapped.
    var stage = document.getElementById('stage'), tilt = document.getElementById('tilt');
    if (stage && tilt && !reduce) {
      var fine = window.matchMedia('(hover: hover) and (pointer: fine)').matches;
      var tx = 0, ty = 0, cx = 0, cy = 0;
      var mode = 'idle', holdTimer = 0, raf = 0;
      var disc = stage.querySelector('.disc');
      function frame() {
        var ease = mode === 'drag' ? 0.2 : mode === 'return' ? 0.055 : 0.08;
        cx += (tx - cx) * ease; cy += (ty - cy) * ease;
        if (disc) {
          // The room's light stays put; the ball rolls under it.
          disc.style.setProperty('--hlx', (34 - cx * 0.35).toFixed(1) + '%');
          disc.style.setProperty('--hly', (30 + cy * 0.35).toFixed(1) + '%');
        }
        if (mode === 'return' && Math.abs(cx) < 0.05 && Math.abs(cy) < 0.05) {
          cx = 0; cy = 0; mode = 'idle';
        }
        tilt.style.transform = 'rotateX(' + cy.toFixed(2) + 'deg) rotateY(' + cx.toFixed(2) + 'deg)';
        if (mode === 'drag' || mode === 'return' || Math.abs(tx - cx) > 0.01 || Math.abs(ty - cy) > 0.01) raf = requestAnimationFrame(frame);
        else raf = 0;
      }
      function kick() { if (!raf) raf = requestAnimationFrame(frame); }
      function leanFrom(e, range) {
        var r = stage.getBoundingClientRect();
        var nx = ((e.clientX - r.left) / r.width - 0.5) * 2;
        var ny = ((e.clientY - r.top) / r.height - 0.5) * 2;
        nx = Math.max(-1.15, Math.min(1.15, nx));
        ny = Math.max(-1.15, Math.min(1.15, ny));
        tx = nx * range; ty = -ny * range;
      }
      if (fine) {
        stage.addEventListener('pointermove', function (e) {
          if (mode === 'idle') { leanFrom(e, 14); kick(); }
        });
        stage.addEventListener('pointerleave', function () {
          if (mode === 'idle') { tx = 0; ty = 0; kick(); }
        });
      }
      stage.addEventListener('pointerdown', function (e) {
        if (e.pointerType === 'touch') return;
        mode = 'drag';
        if (holdTimer) { clearTimeout(holdTimer); holdTimer = 0; }
        leanFrom(e, 55);
        if (stage.setPointerCapture) { try { stage.setPointerCapture(e.pointerId); } catch (err) {} }
        kick();
      });
      stage.addEventListener('pointermove', function (e) {
        if (mode === 'drag') { leanFrom(e, 55); kick(); }
      });
      function endDrag() {
        if (mode !== 'drag') return;
        mode = 'hold';
        if (holdTimer) clearTimeout(holdTimer);
        holdTimer = setTimeout(function () {
          holdTimer = 0; mode = 'return'; tx = 0; ty = 0; kick();
        }, 5000);
      }
      window.addEventListener('pointerup', endDrag);
      stage.addEventListener('pointercancel', endDrag);
    }

    // Card glow: a soft light follows the cursor across every
    // card on the page — the mint card, the steps and the facts.
    // This only feeds each card its --mx/--my coordinates; the
    // CSS owns the look and keeps it hidden without a fine pointer.
    var glowCards = document.querySelectorAll('.card, .step, .fact');
    if (glowCards.length && !reduce && window.matchMedia('(hover: hover) and (pointer: fine)').matches) {
      glowCards.forEach(function (el) {
        var raf = 0, x = 0, y = 0;
        el.addEventListener('pointermove', function (e) {
          var r = el.getBoundingClientRect();
          // Divide out any scale on the card (the mint card is
          // scaled up in focus mode), so the glow lands exactly
          // under the cursor in the card's own coordinates.
          var sc = el.offsetWidth ? r.width / el.offsetWidth : 1;
          x = (e.clientX - r.left) / sc; y = (e.clientY - r.top) / sc;
          if (!raf) raf = requestAnimationFrame(function () {
            raf = 0;
            el.style.setProperty('--mx', x.toFixed(0) + 'px');
            el.style.setProperty('--my', y.toFixed(0) + 'px');
          });
        });
      });
    }

  })();
