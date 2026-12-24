  // Presentation only — nothing in here touches the service.
  // The custom cursor: dot and trailing ring, mouse only.
  (function () {
    var reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

    // Custom cursor: a dot that tracks the mouse exactly and a
    // ring that trails it on rAF. The ring grows over anything
    // pressable and squeezes while pressed. Mouse only — on
    // touch devices nothing here ever runs and the native
    // cursor (or none) stays as it was.
    var dot = document.getElementById('cDot'), ringEl = document.getElementById('cRing');
    if (dot && ringEl && !reduce && window.matchMedia('(hover: hover) and (pointer: fine)').matches) {
      document.documentElement.classList.add('fx-cursor');
      var mx = -100, my = -100, rx = -100, ry = -100, scale = 1, tScale = 1, shown = false;
      document.addEventListener('pointermove', function (e) {
        mx = e.clientX; my = e.clientY;
        wake();
        if (!shown) { shown = true; rx = mx; ry = my; dot.style.opacity = '1'; ringEl.style.opacity = '1'; }
        dot.style.transform = 'translate3d(' + mx + 'px,' + my + 'px,0)';
      });
      var hovering = false, pressed = false;
      document.addEventListener('pointerover', function (e) {
        hovering = !!e.target.closest('a, button, .urlbox');
        if (!pressed) tScale = hovering ? 1.7 : 1;
        wake();
      });
      document.addEventListener('pointerdown', function () { pressed = true; tScale = 0.8; wake(); });
      document.addEventListener('pointerup', function () { pressed = false; tScale = hovering ? 1.7 : 1; wake(); });
      document.documentElement.addEventListener('pointerleave', function () {
        shown = false; dot.style.opacity = '0'; ringEl.style.opacity = '0';
      });
      // The ring loop runs only while it is still catching up:
      // once position and scale settle it stops asking for frames
      // (no idle rAF burn), and any pointer activity wakes it.
      var looping = false;
      function wake() {
        if (!looping) { looping = true; requestAnimationFrame(cursorLoop); }
      }
      function cursorLoop() {
        if (!document.hidden) {
          rx += (mx - rx) * 0.16; ry += (my - ry) * 0.16;
          scale += (tScale - scale) * 0.22;
          ringEl.style.transform = 'translate3d(' + rx + 'px,' + ry + 'px,0) scale(' + scale.toFixed(3) + ')';
          ringEl.style.background = scale > 1.3 ? 'rgba(139,127,240,.10)' : 'transparent';
          if (Math.abs(mx - rx) < 0.1 && Math.abs(my - ry) < 0.1 && Math.abs(tScale - scale) < 0.001) {
            rx = mx; ry = my; scale = tScale;
            ringEl.style.transform = 'translate3d(' + rx + 'px,' + ry + 'px,0) scale(' + scale.toFixed(3) + ')';
            looping = false;
            return;
          }
        }
        requestAnimationFrame(cursorLoop);
      }
      wake();
    }

  })();
