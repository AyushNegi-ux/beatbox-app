'use strict';

(() => {
  const SERVICE = 'https://aertune.aerluc.workers.dev';
  const HEALTH_KEY = 'auraflacHealth';
  const LINK_KEY = 'auraflacLink';
  const ACTIVE_KEY = 'auraflacLinkActive';

  const dot = document.getElementById('dot');
  const statusText = document.getElementById('statusText');
  const urlBox = document.getElementById('manifestUrl');
  const mintBtn = document.getElementById('mintBtn');
  const copyBtn = document.getElementById('copyBtn');
  const mintNote = document.getElementById('mintNote');
  const openHint = document.getElementById('openHint');
  const legacyOpen = document.getElementById('legacyOpen');

  let mintedUrl = '';
  let openMode = false;
  let activeMode = false;
  let linkShown = false;
  let countdownTimer = null;
  let clockOffset = 0;

  function showHealth(online) {
    dot.className = online ? 'dot on' : 'dot off';
    statusText.textContent = online ? 'Online' : 'Unreachable';
  }

  function loadHealth() {
    try {
      const cached = JSON.parse(sessionStorage.getItem(HEALTH_KEY) || 'null');
      if (cached && Date.now() - cached.at < 5 * 60 * 1000) {
        showHealth(!!cached.online);
        return;
      }
    } catch (_) {}
    fetch(SERVICE + '/health')
      .then((r) => (r.ok ? r.text() : Promise.reject(r.status)))
      .then((text) => {
        const ok = text.trim() === 'ok';
        showHealth(ok);
        try { sessionStorage.setItem(HEALTH_KEY, JSON.stringify({ online: ok, at: Date.now() })); } catch (_) {}
      })
      .catch(() => {
        showHealth(false);
        try { sessionStorage.setItem(HEALTH_KEY, JSON.stringify({ online: false, at: Date.now() })); } catch (_) {}
      });
  }

  function storedLink() {
    try { return localStorage.getItem(LINK_KEY) || ''; } catch (_) { return ''; }
  }
  function rememberLink(url) {
    try { localStorage.setItem(LINK_KEY, url); } catch (_) {}
  }
  function forgetLink() {
    try { localStorage.removeItem(LINK_KEY); } catch (_) {}
    try { localStorage.removeItem(ACTIVE_KEY); } catch (_) {}
  }
  function rememberActive(url) {
    try { localStorage.setItem(ACTIVE_KEY, JSON.stringify({ url, at: Date.now() })); } catch (_) {}
  }
  function cachedActive(url) {
    try {
      const d = JSON.parse(localStorage.getItem(ACTIVE_KEY) || 'null');
      return !!(d && d.url === url && Date.now() - d.at < 24 * 60 * 60 * 1000);
    } catch (_) { return false; }
  }
  function tokenOf(url) {
    const m = /\/k\/([0-9a-f]{32})\//.exec(url || '');
    return m ? m[1] : '';
  }

  function stopCountdown() {
    if (countdownTimer) {
      clearInterval(countdownTimer);
      countdownTimer = null;
    }
  }
  function formatLeft(s) {
    if (s >= 86400) return `${Math.floor(s / 86400)}d ${Math.floor((s % 86400) / 3600)}h`;
    const m = Math.floor(s / 60);
    const r = s % 60;
    return `${String(m).padStart(2, '0')}:${String(r).padStart(2, '0')}`;
  }
  function startCountdown(expiresAt, serverNow) {
    stopCountdown();
    if (!expiresAt) {
      mintNote.textContent = 'Your link is live — add it in BeatBox now, then it stays permanent.';
      return;
    }
    if (typeof serverNow === 'number') clockOffset = serverNow - Date.now();
    const tick = () => {
      const left = Math.max(0, Math.round((expiresAt - (Date.now() + clockOffset)) / 1000));
      if (left <= 0) {
        stopCountdown();
        checkLink(true);
        return;
      }
      mintNote.textContent = `Expires in ${formatLeft(left)} — add it now, then it stays permanent.`;
    };
    tick();
    countdownTimer = setInterval(tick, 1000);
  }

  function expireLink() {
    forgetLink();
    stopCountdown();
    linkShown = false;
    openMode = false;
    activeMode = false;
    mintedUrl = '';
    urlBox.textContent = 'Your link appears here.';
    copyBtn.hidden = true;
    openHint.hidden = true;
    mintBtn.disabled = false;
    mintBtn.textContent = 'Add to BeatBox';
    mintNote.textContent = 'That link expired. Generate a fresh one when you are ready.';
  }

  function showActive(url) {
    stopCountdown();
    linkShown = true;
    openMode = false;
    activeMode = true;
    mintedUrl = url;
    urlBox.textContent = url;
    copyBtn.hidden = true;
    openHint.hidden = true;
    mintBtn.disabled = false;
    mintBtn.textContent = 'Copy link';
    mintNote.textContent = 'Your link is active and permanent. You are all set.';
  }

  function showLive(url, expiresAt, serverNow) {
    linkShown = true;
    openMode = true;
    activeMode = false;
    mintedUrl = url;
    urlBox.textContent = url;
    copyBtn.hidden = false;
    legacyOpen.href = 'opentune://add-source?url=' + encodeURIComponent(url);
    mintBtn.disabled = false;
    mintBtn.textContent = 'Open in BeatBox';
    startCountdown(expiresAt, serverNow);
  }

  function openInApp(url) {
    let opened = false;
    const markOpened = () => { opened = true; };
    document.addEventListener('visibilitychange', markOpened);
    window.addEventListener('blur', markOpened);
    window.location.href = 'beatbox://add-source?url=' + encodeURIComponent(url);
    setTimeout(() => {
      document.removeEventListener('visibilitychange', markOpened);
      window.removeEventListener('blur', markOpened);
      if (!opened && !document.hidden) openHint.hidden = false;
    }, 2500);
  }

  function copyText(text, targetBtn, restoreLabel) {
    let ok = false;
    try {
      const ta = document.createElement('textarea');
      ta.value = text;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      ok = document.execCommand('copy');
      document.body.removeChild(ta);
    } catch (_) { ok = false; }
    const done = () => {
      targetBtn.textContent = 'Copied';
      setTimeout(() => { targetBtn.textContent = restoreLabel; }, 2000);
    };
    if (ok) done();
    else if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(done).catch(() => {
        targetBtn.textContent = 'Copy manually';
        setTimeout(() => { targetBtn.textContent = restoreLabel; }, 2400);
      });
    }
  }

  function checkLink(fromCountdown) {
    const url = storedLink();
    const token = tokenOf(url);
    if (!token) {
      if (fromCountdown) expireLink();
      return;
    }
    if (!fromCountdown && cachedActive(url)) {
      showActive(url);
      return;
    }
    fetch(SERVICE + '/link-status', { method: 'POST', body: token })
      .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
      .then((d) => {
        if (d.state === 'active') {
          rememberActive(url);
          showActive(url);
        } else if (d.state === 'temp' || d.state === 'pending') {
          showLive(url, d.expiresAt, d.now);
        } else if (d.state === 'gone') {
          if (linkShown) expireLink();
          else forgetLink();
        }
      })
      .catch(() => {
        if (fromCountdown) {
          mintNote.textContent = 'Could not check your link right now — it is still saved here. Reopen this page in a moment.';
        }
      });
  }

  mintBtn.addEventListener('click', () => {
    if (activeMode) {
      copyText(mintedUrl, mintBtn, 'Copy link');
      return;
    }
    if (openMode) {
      openInApp(mintedUrl);
      return;
    }
    mintBtn.textContent = 'Working…';
    mintBtn.disabled = true;
    fetch(SERVICE + '/get-link', { method: 'POST' })
      .then((r) => (r.ok ? r.json() : Promise.reject(r.status)))
      .then((d) => {
        rememberLink(d.url);
        showLive(d.url, d.expiresAt, d.now);
        mintNote.textContent = 'Opening BeatBox with your link…';
        openInApp(d.url);
      })
      .catch(() => {
        mintBtn.disabled = false;
        mintBtn.textContent = 'Try again';
        mintNote.textContent = 'The service did not answer. Wait a moment and try again.';
      });
  });

  copyBtn.addEventListener('click', () => {
    if (mintedUrl) copyText(mintedUrl, copyBtn, 'Copy');
  });

  document.addEventListener('visibilitychange', () => {
    if (!document.hidden && storedLink()) checkLink(false);
  });

  loadHealth();
  checkLink(false);
})();
