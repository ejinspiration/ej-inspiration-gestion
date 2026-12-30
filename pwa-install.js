'use strict';
(() => {
 let pendingPrompt;
 const standalone = () => window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;
 const refresh = () => document.querySelectorAll('[data-ej-install]').forEach(button => { button.hidden = standalone(); });
 window.addEventListener('beforeinstallprompt', event => { event.preventDefault(); pendingPrompt = event; refresh(); });
 window.addEventListener('appinstalled', () => { pendingPrompt = null; refresh(); });
 function setup() {
   refresh();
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
 if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', setup); else setup();
 if ('serviceWorker' in navigator && window.isSecureContext) {
   window.addEventListener('load', () => navigator.serviceWorker.register('./sw.js', {scope:'./'}).catch(error => console.warn('EJ PWA:', error)));
 }
})();
