/* No se almacenan pedidos, pagos, sesiones ni respuestas de Supabase. */
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',event=>event.waitUntil(self.clients.claim()));
self.addEventListener('fetch',event=>{
 const request=event.request;
 if(request.mode!=='navigate'||request.method!=='GET'||new URL(request.url).origin!==self.location.origin||!request.url.startsWith(self.registration.scope))return;
 event.respondWith(fetch(request,{cache:'no-store'}).catch(()=>new Response(
 '<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>EJ Gestión sin conexión</title><body style="background:#f5f2eb;font:17px system-ui;color:#29241f;padding:32px"><h1>EJ Inspiration</h1><p>Sin conexión a internet.</p><p>Para proteger tus datos, los pedidos y cobros requieren conexión. Vuelve a abrir la aplicación cuando tengas internet.</p><button onclick="location.reload()" style="padding:12px 20px;border:0;border-radius:8px;background:#29241f;color:white">Reintentar</button></body></html>',{status:503,headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'}})));
});
