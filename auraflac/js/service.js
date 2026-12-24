  var SERVICE = 'https://aertune.aerluc.workers.dev';
  function showHealth(online) {
    document.getElementById('dot').className = online ? 'dot on' : 'dot off';
    document.getElementById('statusText').textContent = online ? 'Online' : 'Unreachable';
  }
  var HEALTH_KEY = 'auraflacHealth';
  var cachedHealth = null;
  try { cachedHealth = JSON.parse(sessionStorage.getItem(HEALTH_KEY) || 'null'); } catch (e) {}
  if (cachedHealth && Date.now() - cachedHealth.at < 5 * 60 * 1000) {
    showHealth(!!cachedHealth.online);
  } else {
    fetch(SERVICE + '/health').then(function (r) {
      if (!r.ok) throw new Error('bad status');
      return r.text();
    }).then(function (t) {
      if (t.trim() !== 'ok') throw new Error('unexpected');
      showHealth(true);
      try { sessionStorage.setItem(HEALTH_KEY, JSON.stringify({ online: true, at: Date.now() })); } catch (e) {}
    }).catch(function () {
      showHealth(false);
      try { sessionStorage.setItem(HEALTH_KEY, JSON.stringify({ online: false, at: Date.now() })); } catch (e) {}
    });
  }

  // Never show a fake scheme (which fails validation if manually pasted into BeatBox).
  // Keep the upstream URL out of the visible box, make the box unselectable, and provide
  // a dedicated Copy button that copies the real HTTPS manifest URL to the clipboard.
  function displayLabel(url) {
    var token = tokenOf(url);
    return token ? ('Personal key #' + token.slice(0, 6).toUpperCase() + ' ready — tap Copy link') : 'Personal key ready — tap Copy link';
  }

  var mintedUrl = '';
  var openMode = false;
  var copyMode = false;
  document.getElementById('mintBtn').addEventListener('click', function () {
    var btn = document.getElementById('mintBtn');
    if (copyMode) { copyLink(); return; }
    if (openMode) { openInApp(mintedUrl); return; }
    btn.textContent = 'Working…';
    btn.disabled = true;
    fetch(SERVICE + '/get-link', { method: 'POST' }).then(function (r) {
      if (!r.ok) throw new Error('mint failed');
      return r.json();
    }).then(function (d) {
      mintedUrl = d.url;
      document.getElementById('manifestUrl').textContent = displayLabel(d.url);
      setMintSplit(true);
      btn.disabled = false;
      btn.textContent = 'Open in BeatBox';
      openMode = true;
      rememberLink(d.url);
      startCountdown(d.expiresAt, d.now);
      document.getElementById('mintNote').textContent = 'Opening BeatBox with your link…';
      openInApp(d.url);
    }).catch(function () {
      btn.textContent = 'Try again';
      btn.disabled = false;
      document.getElementById('mintNote').textContent = 'The service did not answer. Wait a moment and try again.';
    });
  });

  var LINK_KEY = 'auraflacLink';
  var ACTIVE_KEY = 'auraflacLinkActive';
  function rememberLink(url) { try { localStorage.setItem(LINK_KEY, url); } catch (e) {} }
  function forgetLink() {
    try { localStorage.removeItem(LINK_KEY); } catch (e) {}
    try { localStorage.removeItem(ACTIVE_KEY); } catch (e) {}
  }
  function rememberActive(url) {
    try { localStorage.setItem(ACTIVE_KEY, JSON.stringify({ url: url, at: Date.now() })); } catch (e) {}
  }
  function cachedActive(url) {
    try {
      var d = JSON.parse(localStorage.getItem(ACTIVE_KEY) || 'null');
      return !!(d && d.url === url && Date.now() - d.at < 24 * 60 * 60 * 1000);
    } catch (e) { return false; }
  }
  function storedLink() { try { return localStorage.getItem(LINK_KEY) || ''; } catch (e) { return ''; } }
  function tokenOf(url) { var m = /\/k\/([0-9a-f]{32})\//.exec(url || ''); return m ? m[1] : ''; }

  var countdownTimer = null;
  var clockOffset = 0;
  function stopCountdown() { if (countdownTimer) { clearInterval(countdownTimer); countdownTimer = null; } }
  function setMintSplit(show) { document.getElementById('mintSplit').style.display = show ? '' : 'none'; }
  function setCopyMode(on) {
    copyMode = on;
    document.getElementById('mintSplit').classList.toggle('copy', on);
  }
  function formatLeft(s) {
    if (s >= 86400) return Math.floor(s / 86400) + 'd ' + Math.floor((s % 86400) / 3600) + 'h';
    var m = Math.floor(s / 60), r = s % 60;
    return (m < 10 ? '0' : '') + m + ':' + (r < 10 ? '0' : '') + r;
  }
  function startCountdown(expiresAt, serverNow) {
    stopCountdown();
    var note = document.getElementById('mintNote');
    if (!expiresAt) { note.textContent = 'Your link is live — add it in BeatBox now, then it is permanent.'; return; }
    if (typeof serverNow === 'number') clockOffset = serverNow - Date.now();
    function tick() {
      var left = Math.max(0, Math.round((expiresAt - (Date.now() + clockOffset)) / 1000));
      if (left <= 0) { stopCountdown(); checkLink(true); return; }
      note.textContent = 'Expires in ' + formatLeft(left) + ' — add it now, then it\u2019s permanent.';
    }
    tick();
    countdownTimer = setInterval(tick, 1000);
  }
  function expireLink() {
    forgetLink();
    stopCountdown();
    linkShown = false;
    openMode = false;
    mintedUrl = '';
    document.getElementById('manifestUrl').textContent = 'Your key appears here.';
    var cr = document.getElementById('copyRow');
    if (cr) cr.style.display = 'none';
    setCopyMode(false);
    document.getElementById('openHint').style.display = 'none';
    var btn = document.getElementById('mintBtn');
    setMintSplit(true);
    btn.disabled = false;
    btn.textContent = 'Add to BeatBox';
    document.getElementById('mintNote').textContent = 'That link expired. Mint a fresh one when you are ready.';
  }
  function showActive(url) {
    stopCountdown();
    linkShown = true;
    openMode = false;
    mintedUrl = url;
    document.getElementById('manifestUrl').textContent = displayLabel(url);
    setMintSplit(true);
    setCopyMode(true);
    var btn = document.getElementById('mintBtn');
    btn.disabled = false;
    btn.textContent = 'Copy link';
    document.getElementById('openHint').style.display = 'none';
    var cr = document.getElementById('copyRow');
    if (cr) cr.style.display = 'none';
    document.getElementById('mintNote').textContent = 'Your link is active and permanent. You are all set.';
  }
  function showLive(url, expiresAt, serverNow) {
    linkShown = true;
    mintedUrl = url;
    document.getElementById('manifestUrl').textContent = displayLabel(url);
    setCopyMode(false);
    var legacy = document.getElementById('legacyOpen');
    if (legacy) legacy.href = 'opentune://add-source?url=' + encodeURIComponent(url);
    var cr = document.getElementById('copyRow');
    if (cr) cr.style.display = '';
    var btn = document.getElementById('mintBtn');
    setMintSplit(true);
    btn.disabled = false;
    btn.textContent = 'Open in BeatBox';
    openMode = true;
    startCountdown(expiresAt, serverNow);
  }

  var linkShown = false;
  function applyStatus(url, d) {
    if (d.state === 'active') { rememberActive(url); linkShown = true; showActive(url); }
    else if (d.state === 'temp' || d.state === 'pending') { linkShown = true; showLive(url, d.expiresAt, d.now); }
    else if (d.state === 'gone') { if (linkShown) expireLink(); else forgetLink(); }
  }
  function checkLink(fromCountdown) {
    var url = storedLink();
    var token = tokenOf(url);
    if (!token) { if (fromCountdown) expireLink(); return; }
    if (!fromCountdown && cachedActive(url)) { linkShown = true; showActive(url); return; }
    fetch(SERVICE + '/link-status', { method: 'POST', body: token }).then(function (r) {
      if (!r.ok) throw new Error('status failed');
      return r.json();
    }).then(function (d) { applyStatus(url, d); }).catch(function () {
      if (fromCountdown) {
        document.getElementById('mintNote').textContent = 'Could not check your link just now — it is still saved here. Reopen this page in a moment.';
      }
    });
  }
  checkLink(false);
  document.addEventListener('visibilitychange', function () {
    if (!document.hidden && storedLink()) checkLink(false);
  });

  function openInApp(url) {
    var hint = document.getElementById('openHint');
    var opened = false;
    function markOpened() { opened = true; }
    document.addEventListener('visibilitychange', markOpened);
    window.addEventListener('blur', markOpened);
    window.location.href = 'beatbox://add-source?url=' + encodeURIComponent(url);
    setTimeout(function () {
      document.removeEventListener('visibilitychange', markOpened);
      window.removeEventListener('blur', markOpened);
      if (!opened && !document.hidden) hint.style.display = '';
    }, 2500);
  }

  var platMenu = document.getElementById('platMenu');
  var menuBtn = null;
  function closeMenu() {
    if (!platMenu || platMenu.hidden) return;
    platMenu.hidden = true; platMenu.classList.remove('open');
    document.querySelectorAll('.split-arrow').forEach(function (b) { b.setAttribute('aria-expanded', 'false'); });
    menuBtn = null;
  }
  function openMenu(btn) {
    var split = btn.closest('.split'); if (!split) return;
    var r = split.getBoundingClientRect();
    platMenu.hidden = false;
    var mw = platMenu.offsetWidth, mh = platMenu.offsetHeight;
    var left = Math.max(12, Math.min(r.left, window.innerWidth - mw - 12));
    var top = r.bottom + 8; if (top + mh > window.innerHeight - 12) top = Math.max(12, r.top - mh - 8);
    if (top + mh > window.innerHeight - 12) top = Math.max(12, window.innerHeight - mh - 12);
    platMenu.style.left = left + 'px'; platMenu.style.top = top + 'px';
    requestAnimationFrame(function () { platMenu.classList.add('open'); });
    btn.setAttribute('aria-expanded', 'true'); menuBtn = btn;
  }
  document.querySelectorAll('.split-arrow').forEach(function (btn) {
    btn.addEventListener('click', function (e) {
      e.stopPropagation();
      if (menuBtn === btn) closeMenu(); else { closeMenu(); openMenu(btn); }
    });
  });
  document.addEventListener('click', function (e) { if (platMenu && !platMenu.hidden && !platMenu.contains(e.target)) closeMenu(); });
  document.addEventListener('keydown', function (e) { if (e.key === 'Escape') closeMenu(); });
  document.addEventListener('auraflac:focus', closeMenu);
  document.addEventListener('scroll', function (e) {
    if (platMenu && e.target && platMenu.contains(e.target)) return;
    closeMenu();
  }, true);
  window.addEventListener('resize', closeMenu);
  var androidItem = platMenu ? platMenu.querySelector('[data-platform="android"]') : null;
  if (androidItem) androidItem.addEventListener('click', function () {
    closeMenu();
    document.getElementById('add').scrollIntoView({ behavior: 'smooth', block: 'center' });
    var split = document.getElementById('mintSplit');
    if (split && split.style.display !== 'none' && !copyMode) document.getElementById('mintBtn').click();
  });

  var copyBtnEl = document.getElementById('copyBtn');
  if (copyBtnEl) copyBtnEl.addEventListener('click', function () {
    if (mintedUrl) copyLink(copyBtnEl, 'Copy link');
  });
  var urlBoxEl = document.getElementById('manifestUrl');
  if (urlBoxEl) urlBoxEl.addEventListener('click', function () {
    if (mintedUrl) copyLink(copyBtnEl && copyBtnEl.offsetParent !== null ? copyBtnEl : document.getElementById('mintBtn'), 'Copy link');
  });

  function copyLink(targetBtn, restoreLabel) {
    var text = mintedUrl;
    var btn = targetBtn || document.getElementById('mintBtn');
    var label = restoreLabel || 'Copy link';
    var ok = false;
    try {
      var ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed'; ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      ok = document.execCommand('copy');
      document.body.removeChild(ta);
    } catch (e) { ok = false; }
    function done() {
      btn.textContent = 'Copied';
      if (navigator.vibrate) navigator.vibrate([40, 60, 40]);
      setTimeout(function () { btn.textContent = label; }, 2000);
    }
    if (ok) { done(); }
    else if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done).catch(function () { askSelect(); });
    } else { askSelect(); }
    function askSelect() {
      btn.textContent = 'Copy unavailable';
      setTimeout(function () { btn.textContent = label; }, 2600);
    }
  }
