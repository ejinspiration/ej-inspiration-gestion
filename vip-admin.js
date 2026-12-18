/* EJ VIP CLUB -- loaded by existing EJ Gestión; no changes to order/cash workflows. */
let vipState=null, vipPhone='', vipBusy=false, vipGeneration=0, vipPilot=true;
const vipNormalize=v=>{let d=String(v||'').replace(/\D/g,'');if(/^5076\d{7}$/.test(d))d=d.slice(3);return /^6\d{7}$/.test(d)?d:''};
const vipDate=v=>v?new Date(v).toLocaleDateString('es-PA',{timeZone:'America/Panama'}):'—';
const vipCardUrl=token=>new URL('vip/#'+encodeURIComponent(token),location.href).href;
const vipPublicUrl=()=>new URL('vip/',location.href).href;

// Prepare the message from the confirmed balance returned by the database; never send automatically.
function vipShareText(m,b,action='lookup'){
  const n=Math.max(0,Number(b.stamps||0)), available=Math.max(0,Number(b.available_certificates||0)), pending=Math.max(0,Number(b.pending||0));
  const intro=action==='register'?'¡Bienvenida a EJ VIP CLUB! Tu membresía gratuita está activa.':
    action==='stamp'?'¡Gracias por tu compra en EJ Inspiration! Acabas de recibir un nuevo sello de EJ VIP CLUB.':
    action==='issue'?'¡Felicidades! Hemos emitido tu certificado de regalo de B/.10.':
    action==='redeem'?'Tu canje de certificado ha quedado registrado. ¡Gracias por elegirnos!':'Te compartimos tu tarjeta EJ VIP CLUB actualizada.';
  const status=b.hold?'Contacta a EJ Inspiration para revisar tus recompensas.':
    available>0?'¡Has completado 10 sellos! Tienes '+available+' certificado(s) de B/.10 por emitir.':
    pending>0?'Tienes '+pending+' certificado(s) de B/.10 disponible(s).':'Te faltan '+(10-(n%10))+' sellos para tu siguiente certificado de B/.10.';
  return ['¡Hola, '+m.name+'!',intro,'Sellos sin utilizar: '+n+'.',status,'Consulta tu tarjeta actualizada aquí:',vipCardUrl(m.token),'Guarda este mensaje. Tu enlace es privado; no lo compartas.'].join('\n\n');
}
function vipShareUrl(m,b,action){return 'https://wa.me/507'+m.phone+'?text='+encodeURIComponent(vipShareText(m,b,action));}

const vipMoney=v=>'B/.'+Number(v||0).toFixed(2);
async function vipCall(action,extra={}){
  const {data,error}=await sb.rpc('ej_vip_staff',{p_action:action,p_phone:vipPhone,...extra});
  if(error)throw Error(error.message);return data;
}
function vipDisplayMessage(message,error=false){
  const el=document.getElementById('vip-msg');if(el){el.textContent=message;el.style.color=error?'#8a4038':'#366641'}
}
function vipClub(){
  vipGeneration++;vipState=null;vipPhone='';vipBusy=false;vipPilot=true;
  content.innerHTML=`<style>
  .vip-hero{background:#23201d;color:#f7e9d2;border-radius:17px;padding:23px;margin-bottom:16px}
  .vip-hero h2{font-size:30px;color:#f7e9d2}.vip-hero p{margin:8px 0;color:#eadfce}
  .vip-pill{border:1px solid #ac926c;color:#f7e9d2;border-radius:999px;font-size:12px;padding:6px 10px;display:inline-block}
  .vip-stamps{display:grid;grid-template-columns:repeat(5,minmax(26px,1fr));gap:9px;max-width:390px;margin:14px 0}
  .vip-stamp{aspect-ratio:1;border-radius:50%;border:1px solid #aca08b;color:#bcb09c;display:grid;place-items:center;font-size:20px;background:#fffdf9}
  .vip-stamp.on{background:#d8c19a;color:#33281b;border-color:#d8c19a}
  .vip-actions{display:flex;flex-wrap:wrap;gap:8px;margin:9px 0}
  .vip-row{padding:12px 0;border-bottom:1px solid var(--line);display:flex;justify-content:space-between;align-items:center;gap:10px;flex-wrap:wrap}
  .vip-row:last-child{border:0}.vip-row button{max-width:100%}
  </style><div class="vip-hero"><h2>EJ VIP CLUB</h2><p>Porque elegirnos también tiene su recompensa.</p><span class="vip-pill">1 compra desde B/.5 = 1 sello · 10 sellos = B/.10 · Sin vencimiento</span><p id="vip-mode">Piloto privado · Inscripciones públicas cerradas.</p></div>
  <div class="panel"><h2>Buscar membre­sía</h2><p id="vip-instructions" style="color:var(--muted)">Ingresa tu propio celular para activar tu tarjeta del piloto, o el de tu compañera para buscar su tarjeta ya registrada.</p>
  <form id="vip-search"><label for="vip-phone">Número de celular (+507)</label><input id="vip-phone" type="tel" inputmode="tel" autocomplete="off" placeholder="6000-0000" required maxlength="18" style="max-width:360px"><button type="submit" class="btn">Buscar</button></form>
  <div class="vip-actions"><a href="${esc(vipPublicUrl())}" target="_blank" rel="noopener noreferrer" class="btn alt" id="vip-public-link">Abrir tarjeta VIP</a><button class="btn alt" id="vip-requests-btn" hidden>Solicitudes pendientes</button></div>
  <p id="vip-msg" class="msg" role="status" aria-live="polite"></p></div><div id="vip-result"></div><div id="vip-requests"></div>`;
  document.getElementById('vip-search').onsubmit=e=>{e.preventDefault();vipSearch(document.getElementById('vip-phone').value)};
  document.getElementById('vip-requests-btn').onclick=vipRequests;
  vipLoadMode();
}
async function vipLoadMode(){
  const gen=vipGeneration;try{const mode=await vipCall('status',{p_phone:null});if(gen!==vipGeneration||title.textContent!=='EJ VIP CLUB')return;
    vipPilot=mode?.pilot!==false;const modeEl=document.getElementById('vip-mode'),instruct=document.getElementById('vip-instructions');
    modeEl.textContent=vipPilot?'Piloto privado · Inscripciones públicas cerradas.':'Inscripciones abiertas.';
    instruct.textContent=vipPilot?'Ingresa tu propio número para activar una tarjeta del piloto. Solo una por administradora. Puedes buscar las tarjetas piloto ya activadas.':'Solicita el número de celular. No necesitas cámara ni QR.';
    document.getElementById('vip-requests-btn').hidden=vipPilot;document.getElementById('vip-public-link').textContent=vipPilot?'Abrir tarjeta VIP':'Formulario de inscripción';
    if(vipPilot&&mode.pilot_phone&&!vipPhone){document.getElementById('vip-phone').value=mode.pilot_phone;await vipSearch(mode.pilot_phone)}
    if(!vipPilot)vipRequests();
  }catch(e){if(gen===vipGeneration)vipDisplayMessage('No se pudo consultar el estado del club. '+e.message,true)}
}
async function vipSearch(raw){
  if(vipBusy)return;const ph=vipNormalize(raw);if(!ph){vipDisplayMessage('Ingresa los 8 dígitos de un celular panameño.',true);return;}
  vipPhone=ph;document.getElementById('vip-phone').value=ph;await vipOperate('lookup');
}
async function vipOperate(action,extra={}){
  if(vipBusy)return; const gen=vipGeneration; vipBusy=true;vipDisplayMessage('Procesando…');
  try{
    const data=await vipCall(action,extra);if(gen!==vipGeneration||title.textContent!=='EJ VIP CLUB')return;
    vipState=data; vipRender(action);vipDisplayMessage(action==='stamp'?'Sello acreditado. Usa Enviar actualización por WhatsApp para avisar a la clienta.':action==='issue'?'Certificado emitido.':action==='redeem'?'Canje registrado.':action==='register'?'Membresía activada. Comparte el enlace privado.':'');
    if(action==='register'&&!vipPilot)vipRequests();
  }catch(e){if(gen===vipGeneration)vipDisplayMessage(e.message,true)}
  finally{if(gen===vipGeneration)vipBusy=false}
}
async function vipRequests(){
  const el=document.getElementById('vip-requests');if(!el)return;const gen=vipGeneration;
  try{
    const data=await vipCall('requests',{p_phone:null});if(gen!==vipGeneration||!el.isConnected)return;
    el.innerHTML='<div class="panel"><h2>Solicitudes de inscripción</h2><p style="color:var(--muted)">Confirma el número por WhatsApp o en persona antes de activar y enviar la tarjeta.</p>'+((data||[]).map(r=>`<div class="vip-row"><span><b>${esc(r.name)}</b><br>+507 ${esc(r.phone)} · ${vipDate(r.requested_at)}</span><div class="vip-actions"><button class="btn alt" data-phone="${esc(r.phone)}">Revisar</button><button class="btn alt" data-dismiss="${esc(r.phone)}">Descartar</button></div></div>`).join('')||'<p>Sin solicitudes pendientes.</p>')+'</div>';
    el.querySelectorAll('[data-phone]').forEach(b=>b.onclick=()=>vipSearch(b.dataset.phone));
    el.querySelectorAll('[data-dismiss]').forEach(b=>b.onclick=async()=>{if(!confirm('¿Descartar esta solicitud?'))return;try{await vipCall('dismiss',{p_phone:b.dataset.dismiss});vipRequests()}catch(e){vipDisplayMessage(e.message,true)}});
  }catch(e){if(gen===vipGeneration&&el.isConnected)el.innerHTML='<div class="panel">Módulo pendiente de conexión o sin acceso autorizado.</div>';}
}
function vipRender(action='lookup'){
  const el=document.getElementById('vip-result');if(!el||!vipState)return;
  const s=vipState;
  if(!s.member){
    if(s.pilot&&s.pilot_phone){
      el.innerHTML=`<div class="panel"><h2>Tu tarjeta piloto ya está activa</h2><p>Este número no tiene una membresía. Puedes consultar tu tarjeta con el número que registraste (+507 ${esc(s.pilot_phone)}).</p><button id="vip-my-card" class="btn">Buscar mi tarjeta</button></div>`;
      document.getElementById('vip-my-card').onclick=()=>vipSearch(s.pilot_phone);return;
    }
    el.innerHTML=`<div class="panel"><h2>${s.pilot?'Activar mi tarjeta piloto':'Activar nueva membresía'}</h2><p>Celular: +507 ${esc(vipPhone)}. ${s.pilot?'Confirma que es tu propio celular. El nombre se asigna desde tu cuenta de administradora.':'Antes de activarla, verifica que pertenece a la clienta.'}</p><form id="vip-register"><label for="vip-name">Nombre confirmado</label><input id="vip-name" required maxlength="100" minlength="2" value="${esc(s.pilot?s.pilot_name:s.request?.name||'')}" ${s.pilot?'readonly':''}><label><input style="width:auto;margin-right:8px" type="checkbox" required>${s.pilot?'Confirmo que este es mi celular y acepto activar mi tarjeta del piloto.':'Confirmé el número y la aceptación del programa.'}</label><br><button class="btn" type="submit">${s.pilot?'Activar mi tarjeta piloto':'Activar membresía gratuita'}</button></form></div>`;
    document.getElementById('vip-register').onsubmit=e=>{e.preventDefault();vipOperate('register',{p_name:document.getElementById('vip-name').value.trim()})};return;
  }
  const m=s.member,b=s.balance||{},stamps=Number(b.stamps||0),show=Math.min(stamps,10);
  const marks=Array.from({length:10},(_,i)=>`<div class="vip-stamp ${i<show?'on':''}">${i<show?'✓':i===9?'★':i+1}</div>`).join('');
  el.innerHTML=`<div class="panel"><div class="head"><div><h2>${esc(m.name)}</h2><p>+507 ${esc(m.phone)}</p></div><span class="badge">Miembro VIP</span></div>
  <div class="vip-stamps" aria-label="${show} de 10 sellos">${marks}</div>
  <p><b>${stamps} sellos sin utilizar</b> · ${Number(b.available_certificates||0)} recompensa(s) por emitir</p>
  ${b.hold?'<p class="msg">Revisar compras anuladas o sin pago completo antes de canjear.</p>':''}
  <div class="vip-actions"><button id="vip-share" class="btn">${action==='register'?'Enviar tarjeta por WhatsApp':'Enviar actualización por WhatsApp'}</button><button id="vip-copy" class="btn alt">Copiar enlace privado</button><button id="vip-rotate" class="btn alt">Reemitir enlace</button></div></div>
  <div class="panel"><h2>Acreditar sello</h2><p>Pedidos de esta clienta desde la inscripción, pagados por completo, de B/.5 o más y sin sello. Solo un sello por pedido.</p>
  ${(s.orders||[]).map(o=>`<div class="vip-row"><span><b>Pedido ${esc(o.order_number)}</b><br>${esc(o.order_date)} · ${vipMoney(o.amount)}</span><button class="btn" data-stamp="${esc(o.order_id)}">Agregar 1 sello</button></div>`).join('')||'<p>No hay compras elegibles sin sello.</p>'}</div>
  <div class="panel"><h2>Certificados de regalo</h2><p>Los 10 sellos válidos se convierten en un certificado de B/.10.00.</p>
  <button class="btn" id="vip-issue" ${b.available_certificates>0?'':'disabled'}>Emitir certificado B/.10</button>
  ${(s.certificates||[]).map(c=>`<div class="vip-row"><span><b>${esc(c.code)}</b><br>${vipMoney(c.value)} · ${c.redeemed_at?'Canjeado · '+esc(c.redemption_order_number):'Disponible'} · ${vipDate(c.issued_at)}</span>
    ${c.redeemed_at||b.hold?'':`<form data-redeem="${esc(c.id)}" style="max-width:300px"><label>Pedido de canje</label><select required><option value="">Elige el pedido</option>${(s.redemption_orders||[]).filter(o=>new Date(o.created_at)>=new Date(c.issued_at)&&(!o.stamp_created_at||new Date(o.stamp_created_at)>new Date(c.issued_at))).map(o=>`<option value="${esc(o.id)}">${esc(o.number)} · ${vipMoney(o.amount)}</option>`).join('')}</select><button class="btn alt">Registrar canje</button></form>`}</div>`).join('')}
    <p style="color:var(--muted)">El registro del canje no aplica descuentos ni cambia la caja: el valor debe registrarse correctamente en el pedido antes de confirmar el canje.</p></div>
  <div class="panel"><h2>Historial de sellos</h2>${(s.history||[]).map(o=>`<div class="vip-row"><span>Pedido ${esc(o.number)} · ${vipMoney(o.amount)} · ${vipDate(o.created_at)}</span><span class="badge ${o.valid?'':'out'}">${o.valid?'Válido':'No válido'}</span></div>`).join('')||'<p>Aún no tiene sellos.</p>'}</div>`;
  const link=vipCardUrl(m.token);
  document.getElementById('vip-share').onclick=()=>window.open(vipShareUrl(m,b,action),'_blank','noopener,noreferrer');
  document.getElementById('vip-copy').onclick=async()=>{try{await navigator.clipboard.writeText(link);vipDisplayMessage('Enlace copiado. Compártelo solo con la clienta.')}catch(e){prompt('Copia el enlace privado:',link)}};
  document.getElementById('vip-rotate').onclick=()=>{if(confirm('Esto desactiva el enlace anterior. ¿Generar uno nuevo?'))vipOperate('rotate')};
  el.querySelectorAll('[data-stamp]').forEach(btn=>btn.onclick=()=>{if(confirm('¿Acreditar un sello por esta compra pagada?'))vipOperate('stamp',{p_order:btn.dataset.stamp})});
  document.getElementById('vip-issue').onclick=()=>{if(!b.available_certificates)return;if(confirm('¿Emitir certificado de B/.10 y utilizar 10 sellos?'))vipOperate('issue')};
  el.querySelectorAll('[data-redeem]').forEach(form=>form.onsubmit=e=>{e.preventDefault();if(confirm('Confirma que el certificado se utilizó en esa compra y que su valor ya fue registrado en el pedido.'))vipOperate('redeem',{p_certificate:form.dataset.redeem,p_order:form.querySelector('select').value})});
}
