'use strict';
(() => {
 let pendingPrompt;
 const standalone = () => window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
 const refresh = () => document.querySelectorAll('[data-ej-install]').forEach(button => { button.hidden = standalone(); });
 window.addEventListener('beforeinstallprompt', event => { event.preventDefault(); pendingPrompt = event; refresh(); });
 window.addEventListener('appinstalled', () => { pendingPrompt = null; refresh(); });
 function setup() {
   refresh();
   setupUpdates();
   document.querySelectorAll('[data-ej-install]').forEach(button => button.addEventListener('click', async () => {
     if (standalone()) return;
     if (pendingPrompt) {
       const prompt = pendingPrompt;
       pendingPrompt = null;
       try { await prompt.prompt(); await prompt.userChoice; refresh(); return; } catch (_) {}
     }
     const help = document.getElementById(button.getAttribute('aria-controls'));
     if (!help) return;
     help.hidden = !help.hidden;
     button.setAttribute('aria-expanded', String(!help.hidden));
   }));
 }

 // Detectar publicaciones nuevas al volver a la app y mientras esté abierta.
 let baseline = null, checking = false, updateAvailable = false;
 const entry = new URL('./index.html', document.baseURI);
 async function releaseSignature() {
   const response = await fetch(entry, {method:'HEAD',cache:'no-store',credentials:'same-origin'});
   if (response.ok) {
     const etag = response.headers.get('etag');
     if (etag) return 'etag:'+etag;
     const last = response.headers.get('last-modified');
     if (last) return 'modified:'+last;
   }
   const source = await fetch(entry, {cache:'no-store',credentials:'same-origin'});
   if (!source.ok) return null;
   const hash = await crypto.subtle.digest('SHA-256', await source.arrayBuffer());
   return 'sha:'+Array.from(new Uint8Array(hash), b=>b.toString(16).padStart(2,'0')).join('');
 }
 function showUpdate() {
   if (updateAvailable) return;
   updateAvailable = true;
   const login = document.getElementById('login');
   const email = document.getElementById('email');
   const password = document.getElementById('password');
   if (login && getComputedStyle(login).display !== 'none' && !email?.value && !password?.value) { location.reload(); return; }
   const banner = document.createElement('section');
   banner.setAttribute('role','status');
   banner.className = 'ej-update-notice';
   const details = document.createElement('div');
   const title = document.createElement('strong'); title.textContent = 'Nueva versión disponible';
   const help = document.createElement('div'); help.textContent = 'Guarda cualquier cambio pendiente antes de actualizar.';
   details.append(title,help);
   const button = document.createElement('button'); button.type = 'button'; button.textContent = 'Actualizar'; button.className = 'btn';
   button.addEventListener('click', () => { location.reload(); });
   banner.append(details,button); document.body.append(banner);
 }
 async function checkUpdate() {
   if (checking || updateAvailable || document.visibilityState === 'hidden' || !navigator.onLine) return;
   checking = true;
   try { const signature = await releaseSignature(); if (!signature) return; if (baseline && signature !== baseline) showUpdate(); else baseline = signature; }
   catch (_) { /* conservar la sesión si la conexión no está disponible */ }
   finally { checking = false; }
 }
 function setupUpdates() {
   checkUpdate();
   window.addEventListener('focus', checkUpdate);
   window.addEventListener('pageshow', checkUpdate);
   window.addEventListener('online', checkUpdate);
   document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') checkUpdate(); });
   setInterval(checkUpdate, 180000);
 }

 if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', setup); else setup();
 if ('serviceWorker' in navigator && window.isSecureContext) {
   window.addEventListener('load', () => navigator.serviceWorker.register('./sw.js', {scope:'./',updateViaCache:'none'}).catch(error => console.warn('EJ PWA:', error)));
 }
})();
