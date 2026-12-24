// Entrance choreography: the page does not all arrive at
// once. The bar settles down, the small caps labels decode
// from a short scramble, the headlines rise word by word
// from behind a mask, the prose dissolves in, and the
// actions pop — in that order, with a breath between each:
// a scheduler hands out start times, and no two moves ever
// begin in the same moment.
//
// The sequence starts mid-dive, on the splash's own signal
// (js/splash.js), while the window is still opening onto
// the page. Below the fold, each part takes its turn as it
// scrolls into view. The visitor's own words are never
// touched: the status line, the mint button, and above all
// the link box, which holds a personal key.
(function () {
  // The head's boot script holds a failsafe on this flag:
  // it disarms the page if the entrance never arrives.
  window.__auraflacEntrance = true;
  // Left out with reduced motion in the system, like the
  // opening and the scroll reveals.
  if (window.matchMedia('(prefers-reduced-motion: reduce)').matches) return;
  var root = document.documentElement;
  root.classList.add('en');

  var GAP = 90; // ms between any two moves

  // ---------- word masks ----------
  function wrapWords(el) {
    var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) { return n.nodeValue.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT; }
    });
    var nodes = [], n;
    while ((n = walker.nextNode())) nodes.push(n);
    nodes.forEach(function (node) {
      var frag = document.createDocumentFragment();
      node.nodeValue.split(/(\s+)/).forEach(function (part) {
        if (!part) return;
        if (/^\s+$/.test(part)) { frag.appendChild(document.createTextNode(' ')); return; }
        var o = document.createElement('span'); o.className = 'wm';
        var i = document.createElement('span'); i.className = 'ww'; i.textContent = part;
        o.appendChild(i); frag.appendChild(o);
      });
      node.parentNode.replaceChild(frag, node);
    });
    // A gradient clipped to a parent's text stops painting
    // over moving children; the words carry it themselves
    // now (css/entrance.css), so lift the parent's copy.
    el.querySelectorAll('em').forEach(function (em) {
      if (em.querySelector('.ww')) em.style.background = 'none';
    });
    return el.querySelectorAll('.ww');
  }

  // ---------- the scramble, kept where it belongs ----------
  // Small caps labels and the card's figures: short, mono,
  // technical — the one place a decode reads as professional.
  var sJobs = [], sRaf = null, primed = new Map();
  // The churn respects what a character is: digits tumble
  // among digits, letters among letters of the same case.
  function glyphFor(c) {
    if (c >= '0' && c <= '9') return String((Math.random() * 10) | 0);
    var pool = c >= 'a' && c <= 'z' ? 'abcdefghijklmnopqrstuvwxyz' : 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
    return pool[(Math.random() * 26) | 0];
  }
  function jumble(text) { return text.replace(/[A-Za-z0-9]/g, function (c) { return glyphFor(c); }); }
  function collect(el) {
    var nodes = [];
    var walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) { return n.nodeValue.trim() ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT; }
    });
    var n;
    while ((n = walker.nextNode())) nodes.push({ node: n, text: n.nodeValue, len: n.nodeValue.length });
    return nodes;
  }
  // Scramble targets are born scrambled: the moment the
  // system arms, their text is already a churn, so the
  // settled words are never seen first. Their turn in the
  // sequence only resolves what is already tumbling.
  function prime(el) {
    if (!el || primed.has(el)) return;
    var nodes = collect(el);
    if (!nodes.length) return;
    primed.set(el, nodes);
    nodes.forEach(function (j) { j.node.nodeValue = jumble(j.text); });
  }
  function scramble(el) {
    if (el.dataset.scrambled) return;
    el.dataset.scrambled = '1';
    var nodes = primed.get(el) || collect(el);
    if (!nodes.length) return;
    var chars = 0;
    nodes.forEach(function (j) { chars += j.text.replace(/[^A-Za-z0-9]/g, '').length; });
    sJobs.push({ nodes: nodes, start: performance.now(), dur: Math.min(800, 380 + chars * 9) });
    sRun();
  }
  function sFrame(now) {
    sRaf = null;
    sJobs = sJobs.filter(function (job) {
      var p = (now - job.start) / job.dur;
      if (p >= 1) { job.nodes.forEach(function (j) { j.node.nodeValue = j.text; }); return false; }
      job.nodes.forEach(function (j) {
        var resolved = Math.floor(p * j.len), out = '';
        for (var i = 0; i < j.len; i++) {
          var c = j.text[i];
          if (i < resolved || !/[A-Za-z0-9]/.test(c)) out += c;
          else out += glyphFor(c);
        }
        j.node.nodeValue = out;
      });
      return true;
    });
    if (sJobs.length) sRun();
  }
  function sRun() { if (sRaf === null) sRaf = requestAnimationFrame(sFrame); }

  // ---------- the scheduler ----------
  var seqClock = { last: 0 }, ioClock = { last: 0 }, pending = [];
  function slot(clock, atTime, gap) {
    var s = Math.max(atTime, clock.last + (gap || GAP));
    clock.last = s;
    return s;
  }
  function play(el, kind, atTime, gap, clock) {
    if (!el || el.dataset.enDone) return;
    el.dataset.enDone = '1';
    var start = slot(clock || seqClock, atTime, gap), delay = Math.max(0, start - performance.now());
    if (kind === 'scramble') {
      pending.push(setTimeout(function () { scramble(el); }, delay));
    } else if (kind === 'words') {
      // The container's own hidden state (its data-en, in
      // the markup since before the first paint) lifts in
      // this same tick: from here the words' masks hold
      // the headline, not the blanket rule.
      el.removeAttribute('data-en');
      var words = el.querySelectorAll('.ww, .wwm'), wordSlot = -1;
      words.forEach(function (w) {
        // The mark spends no beat of its own: it takes the
        // start time of the word it closes, so the two
        // rise as one piece.
        if (!w.classList.contains('wwm')) wordSlot++;
        w.style.setProperty('--en-d', (delay / 1000 + Math.max(0, wordSlot) * 0.075) + 's');
      });
      el.classList.add('en-words');
      var last = words[words.length - 1];
      if (last) last.addEventListener('animationend', function () { settleWords(el, words); });
    } else if (kind === 'stage') {
      // The stage runs a layered choreography of its own
      // (css/stage.css), conducted by js/stage.js — the
      // entrance only hands it the moment, on schedule.
      // Its blanket hidden state holds until that tick,
      // then lifts in the same tick the event lands.
      pending.push(setTimeout(function () {
        el.removeAttribute('data-en');
        el.dispatchEvent(new CustomEvent('auraflac:enter'));
      }, delay));
    } else {
      el.style.setProperty('--en-d', (delay / 1000) + 's');
      el.classList.add('en-' + kind);
      el.addEventListener('animationend', function (ev) { if (ev.target === el) settle(el, kind); });
    }
  }

  // When a move is over it lets go completely — the class,
  // the delay, the hidden state all come off, and the
  // element is exactly what it was before the sequence.
  // Anything less is not tidiness but a bug: an animation
  // left filling on the bar walls off the backdrop its
  // glass lens drinks from, and the glass goes dead.
  function settle(el, kind) {
    el.classList.remove('en-' + kind);
    el.removeAttribute('data-en');
    el.style.removeProperty('--en-d');
  }
  function settleWords(el, words) {
    words.forEach(function (w) {
      w.style.transform = 'none'; w.style.removeProperty('--en-d');
    });
    el.classList.remove('en-words');
  }

  // ---------- cast ----------
  var header = document.querySelector('header');
  var heroKicker = document.querySelector('.hero .kicker');
  var h1 = document.querySelector('.hero h1');
  var heroP = document.querySelector('.hero p');
  var split = document.querySelector('.herocta .split');
  var ghost = document.querySelector('.herocta .ghost');
  var sub = document.querySelector('.herocta .sub');
  var stage = document.getElementById('stage');
  [h1].concat(Array.prototype.slice.call(document.querySelectorAll('.card h2, .sechead h2'))).forEach(wrapWords);
  // The BeatBox mark rides with the headline's last word: it
  // is not text, so the word wrapper passes it by. It takes
  // a mask box of its own and the closing word's own start
  // time (see play), so the two rise as one piece — and
  // never the words' own class, whose gradient-text rule
  // would empty its masked background.
  var hmark = h1.querySelector('.hmark');
  if (hmark) {
    var hwm = document.createElement('span');
    hwm.className = 'hwm';
    hmark.parentNode.insertBefore(hwm, hmark);
    hwm.appendChild(hmark);
    hmark.classList.add('wwm');
  }
  // The hero kicker is not scrambled: a scramble is born
  // visible, and the kicker stands where the first paint
  // lands, so a churn there would be caught mid-tumble. It
  // takes the hidden-until-its-turn state (its data-en is
  // in the markup, armed before the first paint by the
  // head's boot script) and a wipe of its own instead. The
  // scrambles below the fold keep theirs — nothing sees
  // them before their turn.
  [[header, 'bar'], [heroKicker, 'label'], [heroP, 'fade'], [split, 'pop'], [ghost, 'pop'], [sub, 'fade'], [stage, 'stage']].forEach(function (pair) {
    if (pair[0]) pair[0].dataset.en = pair[1];
  });

  var ioItems = [];
  function watch(el, kind) { if (!el) return; if (kind === 'scramble') prime(el); else if (kind !== 'words') el.dataset.en = kind; ioItems.push([el, kind]); }
  document.querySelectorAll('.steps .kicker, .facts .kicker').forEach(function (el) { watch(el, 'scramble'); });
  document.querySelectorAll('.cardstats b, .cardstats span').forEach(function (el) { watch(el, 'scramble'); });
  document.querySelectorAll('.card h2, .sechead h2').forEach(function (el) { watch(el, 'words'); });
  document.querySelectorAll('.note, .sechead p, .step p, .fact h3, .fact p, .footin').forEach(function (el) { watch(el, 'fade'); });

  // ---------- the sequence ----------
  var started = false;
  function start(skipped, diveAt) {
    if (started) return;
    started = true;
    /* Anchor to the dive moment on the shared opening
       clock, not to whenever this script happened to
       arrive: late arrival catches up, never replays. */
    var t = typeof diveAt === 'number' ? diveAt : performance.now();
    // A skipped opening has no dive to overlap, so the same
    // moves run on a tighter beat: the page never stands
    // armed and empty waiting for a show that already ended.
    var o = skipped
      ? { bar: 60, kicker: 220, words: 380, p: 740, split: 900, ghost: 1020, sub: 1140, stage: 1300 }
      : { bar: 380, kicker: 540, words: 700, p: 1080, split: 1240, ghost: 1360, sub: 1480, stage: 1640 };
    play(header, 'bar', t + o.bar);
    play(heroKicker, 'label', t + o.kicker);
    play(h1, 'words', t + o.words);
    play(heroP, 'fade', t + o.p);
    play(split, 'pop', t + o.split);
    play(ghost, 'pop', t + o.ghost);
    play(sub, 'fade', t + o.sub);
    play(stage, 'stage', t + o.stage);
    if ('IntersectionObserver' in window) {
      var io = new IntersectionObserver(function (entries) {
        entries.forEach(function (en) {
          if (en.isIntersecting) {
            var item = ioItems.filter(function (p) { return p[0] === en.target; })[0];
            if (item) play(item[0], item[1], performance.now(), undefined, ioClock);
            io.unobserve(en.target);
          }
        });
      }, { threshold: 0.1 });
      ioItems.forEach(function (p) { io.observe(p[0]); });
    } else {
      ioItems.forEach(function (p) { play(p[0], p[1], performance.now(), undefined, ioClock); });
    }
    // The platform menu decodes its rows the first time it opens.
    var menu = document.getElementById('platMenu');
    if (menu && 'MutationObserver' in window) {
      var mo = new MutationObserver(function () {
        if (!menu.hidden) {
          mo.disconnect();
          menu.querySelectorAll('.pm-item').forEach(function (el, i) {
            el.dataset.en = 'item';
            play(el, 'item', performance.now() + i * 40, 40, ioClock);
          });
        }
      });
      mo.observe(menu, { attributes: true, attributeFilter: ['hidden'] });
    }
  }

  // The splash calls as the dive begins; the timers cover a
  // skipped opening, and the last one is a failsafe in the
  // splash's own spirit: the page is never left unentered.
  if (window.__auraflacOpening) {
    window.__auraflacOpening.onDive(function (opening) { start(!!opening.skipped, opening.diveAt); });
  }
  setTimeout(function () { if (!root.classList.contains('opening')) start(true); }, 350);
  setTimeout(function () { start(false); }, 5000);
  // And if anything above ever stalls, nothing stays hidden.
  setTimeout(function () {
    document.querySelectorAll('[data-en]').forEach(function (el) {
      if (!el.dataset.enDone) play(el, el.dataset.en, performance.now(), undefined, ioClock);
    });
  }, 6500);
})();
