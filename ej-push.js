'use strict';
(() => {
 const el=()=>document.getElementById('ejPushPanel');
 const msg=(value)=>{const n=document.getElementById('ejPushStatus');if(n)n.textContent=value;};
 const supported=()=>window.isSecureContext&&'serviceWorker' in navigator&&'PushManager' in window&&'Notification' in window;
 function buttons(busy){el()?.querySelectorAll('button').forEach(b=>b.disabled=busy);}
 async function api(action,fields={}){
   const {data}=await sb.auth.getSession();
   if(!data.session)throw new Error('Inicia sesión nuevamente.');
   const res=await fetch(SUPABASE_URL+'/functions/v1/ej-push',{method:'POST',headers:{'Content-Type':'application/json','apikey':SUPABASE_KEY,'Authorization':'Bearer '+data.session.access_token},body:JSON.stringify({action,...fields})});
   const body=await res.json().catch(()=>({}));
   if(!res.ok)throw new Error(body.error||'No se pudo conectar. Intenta más tarde.');
   return body;
 }
 async function registration(){
  const r=await navigator.serviceWorker.getRegistration(new URL('./',document.baseURI).href);
  if(!r)throw new Error('Actualiza la app y vuelve a intentar.');
  return await Promise.race([navigator.serviceWorker.ready,new Promise((_,reject)=>setTimeout(()=>reject(new Error('Actualiza la app y vuelve a intentar.')),8000))]);
 }
 const keyBytes=(s)=>Uint8Array.from(atob(s.replace(/-/g,'+').replace(/_/g,'/').padEnd(Math.ceil(s.length/4)*4,'=')),c=>c.charCodeAt(0));
 window.ejPushActivate=async ()=>{
  if(!supported()){msg('En iPhone abre la app instalada desde la pantalla de inicio (iOS 16.4 o posterior).');return;}
  try{
   // Invocar el permiso directamente desde el gesto del usuario.
   const permission=Notification.permission==='granted'?'granted':await Notification.requestPermission();
   if(permission!=='granted'){msg('Permiso no concedido. Revísalo en Ajustes > Notificaciones.');return;}
   buttons(true);msg('Conectando este dispositivo…');
   const r=await registration();const config=await api('config');let s=await r.pushManager.getSubscription();
   if(!s)s=await r.pushManager.subscribe({userVisibleOnly:true,applicationServerKey:keyBytes(config.publicKey)});
   await api('subscribe',{subscription:s.toJSON()});
   msg('Notificaciones activadas en este dispositivo. Envía una prueba.');
  }catch(e){msg(e.message||'No se pudo activar.');}finally{buttons(false);}
 };
 window.ejPushTest=async ()=>{
  try{buttons(true);const s=await (await registration()).pushManager.getSubscription();if(!s)throw new Error('Activa primero las notificaciones.');
   await api('test',{endpoint:s.endpoint});msg('Prueba aceptada por el servicio de notificaciones. Comprueba si llegó al celular.');
  }catch(e){msg(e.message||'No se pudo enviar la prueba.');}finally{buttons(false);}
 };
 window.ejPushDeactivate=async (quiet=false)=>{
  try{if(!supported())return;const s=await (await registration()).pushManager.getSubscription();if(s){try{await api('unsubscribe',{endpoint:s.endpoint});}finally{await s.unsubscribe();}}
   if(!quiet)msg('Notificaciones desactivadas en este dispositivo.');
  }catch(e){if(!quiet)msg(e.message||'No se pudo desactivar.');}
 };
 window.ejPushStatus=async ()=>{
  if(!supported()){msg('En iPhone, usa la app instalada en la pantalla de inicio.');return;}
  if(Notification.permission==='denied'){msg('Permiso bloqueado. Actívalo en Ajustes del dispositivo.');return;}
  try{const s=await (await registration()).pushManager.getSubscription();msg(s?'Suscripción presente. Pulsa Activar para vincularla con tu cuenta, o realiza una prueba.':'Activa los avisos en este dispositivo.');}catch{msg('Abre o actualiza la app para habilitar avisos.');}
 };
})();
