/* Static shell only: never cache customer balances, registration responses or admin data. */
const CACHE='ej-vip-shell-v1';
const BASE=new URL('./',self.registration.scope);
const SHELL=['./','./index.html','./manifest.webmanifest','./icon-192.png','./icon-512.png'].map(p=>new URL(p,BASE).href);
self.addEventListener('install',e=>e.waitUntil(caches.open(CACHE).then(c=>c.addAll(SHELL))));
self.addEventListener('activate',e=>e.waitUntil(caches.keys().then(keys=>Promise.all(keys.filter(k=>k.startsWith('ej-vip-shell-')&&k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim())));
self.addEventListener('fetch',e=>{
 const req=e.request;if(req.method!=='GET')return;
 const u=new URL(req.url);if(u.origin!==BASE.origin)return;
 // Only this app directory is controlled. No requests to the Supabase API or admin shell.
 const url=u.origin+u.pathname;if(!SHELL.includes(url))return;
 e.respondWith((async()=>{
   try{const r=await fetch(req);if(r.ok&&!u.search){const c=await caches.open(CACHE);await c.put(url,r.clone())}return r}
   catch(err){const saved=await caches.match(url,{cacheName:CACHE});if(saved)return saved;
     if(req.mode==='navigate'){const index=await caches.match(new URL('./index.html',BASE).href,{cacheName:CACHE});if(index)return index}
     return new Response('Sin conexión. Intenta de nuevo.',{status:503,headers:{'Content-Type':'text/plain;charset=utf-8'}})}
 })());
});
