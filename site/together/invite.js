'use strict';
// The invite stays in the fragment: it is never sent to the website server.
const code = new URLSearchParams(location.hash.slice(1)).get('code') || '';
const params = new URLSearchParams(location.search);
if (/^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{12}$/.test(code)) {
  const pretty = code.match(/.{4}/g).join('–');
  const custom = `beatbox://together/${code}`;
  const legacy = `opentune://together/${code}`;
  const isAndroid = /Android/i.test(navigator.userAgent);
  // Keep fallback on this page instead of redirecting to Play Store (BeatBox is not on Play Store).
  const fallbackUrl = `${location.origin}${location.pathname}?fallback=1#code=${code}`;
  const link = document.getElementById('open');
  link.href = isAndroid
    ? `intent://together/${code}#Intent;scheme=beatbox;package=com.beatbox.app;S.browser_fallback_url=${encodeURIComponent(fallbackUrl)};end`
    : custom;
  link.hidden = false;

  const alt = document.getElementById('open-legacy');
  if (alt) {
    alt.href = isAndroid
      ? `intent://together/${code}#Intent;scheme=opentune;package=com.beatbox.app;S.browser_fallback_url=${encodeURIComponent(fallbackUrl)};end`
      : legacy;
    alt.hidden = false;
  }

  if (params.get('fallback') === '1') {
    document.getElementById('message').textContent = 'Could not open BeatBox automatically. Tap the older-version button below, or copy the code and paste it inside BeatBox → Listen together.';
  }

  document.getElementById('help').hidden = false;
  document.getElementById('code').textContent = pretty;
} else {
  document.getElementById('message').textContent = 'This invite is incomplete or invalid. Ask your friend to share the room link again.';
}
