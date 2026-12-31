'use strict';
// No almacenar pedidos, información privada ni llamadas a Supabase.
self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', e => e.waitUntil(self.clients.claim()));
self.addEventListener('fetch', e => {
  const request = e.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin || !url.href.startsWith(self.registration.scope)) return;
  const base = new URL(self.registration.scope);
  const relative = url.pathname.slice(base.pathname.length);
  if (request.mode !== 'navigate') {
    if (relative === 'pwa-install.js' || relative === 'ej-push.js' || relative === 'manifest.webmanifest' || relative.startsWith('icons/')) e.respondWith(fetch(request, {cache:'no-store'}));
    return;
  }
  e.respondWith(fetch(request, {cache:'no-store'}).catch(() => new Response(`<!doctype html><html lang="es"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>EJ Gestión</title><body style="background:#f6f1e8;color:#34291f;font:16px Arial,sans-serif;padding:36px;max-width:540px;margin:auto"><h1>EJ Inspiration</h1><h2>Sin conexión</h2><p>Conéctate a internet para consultar información actualizada y registrar pedidos con seguridad.</p><button onclick="location.reload()" style="padding:14px 22px;border:0;border-radius:10px;background:#563827;color:white">Reintentar</button></body></html>`, {status:503,headers:{'Content-Type':'text/html; charset=utf-8','Cache-Control':'no-store'}})));
});

// El número del pedido ya viene en la notificación; no se exponen datos del cliente.
function ejOrderNumber(title,body){
 if(!/^Nuevo pedido$/i.test(String(title||'').trim()))return null;
 const m=String(body||'').match(/^(EJ-\d{1,12})(?=\s|$)/);
 return m?m[1]:null;
}
function ejInvoiceId(title,body){
 if(title!=='Factura pendiente de revisión')return null;
 const m=String(body||'').match(/\s*\[factura:([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\]\s*$/i);
 return m?m[1]:null;
}
function ejOrderURL(numero,invoice=false,id=null){
 const url=new URL(self.registration.scope);
 if(/^EJ-\d{1,12}$/.test(numero||''))url.searchParams.set('pedido',numero);
 if(invoice){if(/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(id||''))url.searchParams.set('factura',id);else url.searchParams.set('facturas','1');}
 return url.href;
}
self.addEventListener('push',e=>{
 let p={};try{p=e.data?.json()||{};}catch{}
 const numero=ejOrderNumber(p.title,p.body),id=ejInvoiceId(p.title,p.body);
 const body=id?String(p.body).replace(/\s*\[factura:[0-9a-f-]{36}\]\s*$/i,''):String(p.body||'Tienes una actualización en gestión.');
 e.waitUntil(self.registration.showNotification(String(p.title||'EJ Inspiration').slice(0,100),{body:body.slice(0,160),icon:'./icons/ej-est2014-192.png',badge:'./icons/ej-est2014-192.png',tag:String(p.tag||'ej-notificacion'),data:{pedido:numero,factura:id}}));
});
self.addEventListener('notificationclick',e=>{
 const n=e.notification;
 const numero=ejOrderNumber(n.title,n.body);
 const invoice=n.title==='Factura pendiente de revisión';
 const url=ejOrderURL(numero,invoice,n.data?.factura||ejInvoiceId(n.title,n.body));
 n.close();
 e.waitUntil((async()=>{
  const windows=await self.clients.matchAll({type:'window',includeUncontrolled:true});
  const target=windows.find(c=>c.url.startsWith(self.registration.scope));
  if(target){
   if(!numero&&!invoice){await target.focus();return;}
   try{const opened=await target.navigate(url);if(opened){await opened.focus();return;}}catch{}
  }
  await self.clients.openWindow(url);
 })());
});
