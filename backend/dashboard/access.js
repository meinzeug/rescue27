import { $, api, icon, button, guard, esc, ApiError } from './ui.js';

export const downloadLinks = `<section class="app-package" aria-label="App für Android">
  <a class="apk-link" href="/download/rescue27.apk" download>
    <svg viewBox="0 0 24 24" width="21" height="21" fill="none" stroke="currentColor"
      stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
      <path d="M12 3v12m-5-5 5 5 5-5M4 16v3q0 2 2 2h12q2 0 2-2v-3"/></svg>
    APK herunterladen
  </a>
  <div><b>Android 8+ · Version 2.7.0</b>
    <small>Testsignatur · <a href="/download/rescue27.apk.sha256" target="_blank" rel="noopener noreferrer">SHA-256 prüfen</a></small>
  </div>
</section>`;
export const deletionWarning = 'Deine Vorräte, Kontakte und Geräte werden gelöscht. Von dir gegründete Familienverbünde und Teams werden für alle aufgelöst. Die Löschung kann nicht rückgängig gemacht werden.';

export async function offerGoogle(container) {
  try {
    const {clientId} = await api('auth/google/config');
    if (!container.isConnected) return;
    if (!clientId) {
      container.innerHTML = '<small>Die Google-Anmeldung ist derzeit nicht eingerichtet.</small>';
      return;
    }
    container.innerHTML = `<div class="auth-or">oder</div>
      ${button('googleLogin','Google-Anmeldung laden','external-link','google-enable')}
      <small>Erst beim Laden verbindet sich dein Browser mit Google. Ein Google-Zugang bleibt von deinem Passwortkonto getrennt.</small>`;
  } catch {
    if (container.isConnected) container.innerHTML = '<small>Die Google-Anmeldung ist momentan nicht verfügbar.</small>';
  }
}

function loadIdentityServices() {
  return new Promise((resolve,reject) => {
    const script=document.createElement('script');
    const fail=()=>{
      clearTimeout(timeout);
      script.remove();
      reject(new ApiError('Google konnte nicht geladen werden. Prüfe deine Verbindung oder kehre zur Anmeldung zurück.'));
    };
    const timeout=setTimeout(fail,15000);
    script.async=true;
    script.src='https://accounts.google.com/gsi/client?hl=de';
    script.referrerPolicy='strict-origin-when-cross-origin';
    script.onerror=fail;
    script.onload=()=>{
      clearTimeout(timeout);
      const gis=window.google?.accounts?.id;
      if (!gis?.initialize || !gis?.renderButton) return fail();
      resolve(gis);
    };
    document.head.append(script);
  });
}

// Render once per document, only after opt-in. The password fields and private
// dashboard have been removed before any Google script can run. Returning to
// either always creates a fresh document without third-party scripts.
export async function beginGoogle(container,deleting) {
  container.innerHTML = `
    <span class="overline">${icon('shield-check',17)} ${deleting ? 'Konto löschen' : 'Persönlicher Bereich'}</span>
    <h2>${deleting ? 'Zugang bestätigen' : 'Mit Google fortfahren'}</h2>
    <p>${deleting ? 'Wähle das Google-Konto, mit dem du dich hier angemeldet hast. Anschließend bestätigst du die Löschung.' :
      'Beim ersten Mal entsteht ein eigenes RESCUE27-Konto. Bestehende Passwortkonten bleiben getrennt.'}</p>
    <div id="google-step" class="google-step" aria-live="polite">Google-Anmeldung wird vorbereitet …</div>
    <p class="error" id="pageError" role="alert"></p>
    <a class="google-back" href="/">${icon('arrow-left',17)} ${deleting ? 'Abbrechen und zurück' : 'Zurück zur Anmeldung'}</a>`;
  const step = $('#google-step',container);
  const started = Date.now();
  let timeout, handled = false, credential = '';
  const expired=()=>{
    clearTimeout(timeout);
    handled=true;
    credential='';
    if (step.isConnected) step.textContent='Die Bestätigung ist abgelaufen. Kehre zurück und starte die Google-Anmeldung erneut.';
  };
  window.addEventListener('pagehide',expired,{once:true});
  async function submit(nonce) {
    if (!step.isConnected || !credential || Date.now()-started >= 300000) return expired();
    clearTimeout(timeout);
    step.textContent = deleting ? 'Löschung wird geprüft …' : 'Anmeldung wird geprüft …';
    const operation = api(deleting ? 'delete' : 'auth/google',{credential,nonce});
    credential='';
    try {
      const result=await operation;
      if (!step.isConnected) return;
      if (!deleting && !result?.user?.uid) throw new ApiError('Die Anmeldung konnte nicht bestätigt werden.');
      if (deleting) {
        container.innerHTML=`<h2>Konto gelöscht</h2><p>Dein Google-Konto bleibt bestehen.</p>
          <a class="google-back" href="/">${icon('arrow-left',17)} Zur Anmeldung</a>`;
      } else {
        location.reload();
      }
    } catch (error) {
      if (step.isConnected) step.textContent = deleting ?
        'Die Löschung wurde nicht bestätigt. Bitte prüfe deinen Kontostand vor einem neuen Versuch.' :
        'Kehre für einen neuen Versuch zur Anmeldung zurück.';
      throw error;
    }
  }
  function confirmDeletion(nonce) {
    step.innerHTML=`<form class="google-confirm">
      <p>${esc(deletionWarning)}</p>
      <label class="check"><input type="checkbox" required>Ich möchte mein RESCUE27-Konto endgültig löschen.</label>
      <button class="btn danger big" type="submit">Endgültig löschen</button></form>`;
    $('form',step).addEventListener('submit',e=>{
      e.preventDefault();
      e.stopPropagation();
      void guard(()=>submit(nonce));
    });
    $('input',step).focus();
  }
  try {
    const {clientId}=await api('auth/google/config');
    if (!clientId) throw new ApiError('Die Google-Anmeldung ist derzeit nicht eingerichtet.');
    const {nonce}=await api('auth/google/challenge',deleting ? {purpose:'delete'} : {});
    if (typeof nonce !== 'string' || !nonce) throw new ApiError('Die Anfrage konnte nicht bestätigt werden.');
    if (!step.isConnected) return;
    $('meta[name=referrer]').content='strict-origin-when-cross-origin';
    const gis=await loadIdentityServices();
    if (!step.isConnected || handled) return;
    const remaining = 300000-(Date.now()-started);
    if (remaining<=0) return expired();
    timeout=setTimeout(expired,remaining);
    gis.initialize({
      client_id:clientId, nonce, ux_mode:'popup', auto_select:false, button_auto_select:false,
      callback:response=>{
        if (!step.isConnected || handled) return;
        handled=true;
        credential=typeof response?.credential === 'string' ? response.credential : '';
        if (!credential) return expired();
        if (deleting) confirmDeletion(nonce);
        else void guard(()=>submit(nonce));
      },
    });
    step.innerHTML='<div id="google-button"></div><small>Die Bestätigung ist fünf Minuten gültig.</small>';
    const slot=$('#google-button',step);
    gis.renderButton(slot,{
      type:'standard', size:'large', theme:'outline', shape:'rectangular', text:'continue_with',
      locale:'de', width:Math.max(200,Math.min(400,Math.floor(slot.clientWidth))),
    });
  } catch(error) {
    clearTimeout(timeout);
    handled=true;
    if (step.isConnected) step.textContent='Google-Anmeldung nicht verfügbar.';
    throw error;
  }
}
