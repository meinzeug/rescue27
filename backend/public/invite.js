'use strict';
// Local rendering only. Never fetch an invitation, auto-accept it, redirect,
// log its contents, or forward it to a third party.
const match = /^\/invite\/([2-9A-HJ-NP-Z]{10})$/.exec(location.pathname);
if (match && !location.search && !location.hash) {
  document.querySelector('section').hidden = false;
  document.querySelector('output').textContent = match[1];
  history.replaceState(null, '', '/');
  const copy = document.querySelector('button');
  copy.onclick = async () => {
    try {
      await navigator.clipboard.writeText(match[1]);
      copy.textContent = 'Kopiert';
    } catch { copy.textContent = 'Bitte Code markieren und kopieren'; }
  };
}
