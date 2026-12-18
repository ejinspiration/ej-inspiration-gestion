/* Node-only regression test. Fake DOM and RPC; never sends network requests or real WhatsApp messages. */
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),vm=require('node:vm');
const root=path.resolve(__dirname,'..');
const read=f=>fs.readFileSync(path.join(root,f),'utf8');
const t='a'.repeat(64),other='b'.repeat(64);
const adminCtx={URL,location:{href:'https://example.test/ej-inspiration-gestion/index.html'},console};
vm.createContext(adminCtx);vm.runInContext(read('vip-admin.js'),adminCtx);
assert.equal(vm.runInContext("vipNormalize('+507 6123-4567')",adminCtx),'61234567');
adminCtx.member={name:'Ana Ejemplo',phone:'61234567',token:t};adminCtx.balance={stamps:6,available_certificates:0,pending:0};
const stamp=vm.runInContext("vipShareText(member,balance,'stamp')",adminCtx);
assert.match(stamp,/nuevo sello/);assert.match(stamp,/Sellos sin utilizar: 6/);assert.match(stamp,/faltan 4 sellos/);assert.ok(stamp.includes('/ej-inspiration-gestion/vip/#'+t));
assert.doesNotMatch(vm.runInContext("vipShareText(member,balance,'lookup')",adminCtx),/nuevo sello/);
assert.doesNotMatch(vm.runInContext("vipShareText(member,balance,'register')",adminCtx),/nuevo sello/);
const msgUrl=new URL(vm.runInContext("vipShareUrl(member,balance,'stamp')",adminCtx));
assert.equal(msgUrl.hostname,'wa.me');assert.equal(msgUrl.pathname,'/50761234567');assert.equal(msgUrl.searchParams.get('text'),stamp);
adminCtx.balance={stamps:10,available_certificates:1,pending:0};assert.match(vm.runInContext("vipShareText(member,balance,'stamp')",adminCtx),/1 certificado/);
const html=read('vip/index.html'),js=html.match(/<script>([\s\S]*?)<\/script>/)[1],manifest=JSON.parse(read('vip/manifest.webmanifest'));
assert.equal(manifest.start_url,'./');assert.equal(manifest.scope,'./');assert.equal(manifest.display,'standalone');assert.doesNotMatch(html,/Apple Wallet|Google Wallet/);
function fakeApp(hash='',initial={},enrollmentOpen=true){
  const els={},storage=new Map(Object.entries(initial)),calls=[],listeners={};
  let data={name:'Ana Ejemplo',member_number:'TEST1234',stamps:4,pending:0,available_certificates:0,hold:false};let replacement='';
  const elem=()=>({children:[],hidden:true,disabled:false,style:{},textContent:'',value:'',replaceChildren(){this.children=[]},append(e){this.children.push(e)},setAttribute(k,v){this[k]=v},addEventListener(k,f){this[k]=f}});
  const document={getElementById:id=>els[id]??=elem(),createElement:elem,addEventListener(){},hidden:false};
  const ctx={document,location:{href:'https://example.test/ej-inspiration-gestion/vip/'+hash,hash,reload(){},replace(v){replacement=v}},navigator:{},localStorage:{getItem:k=>storage.get(k)||null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)},URL,Date,console,setInterval(){},confirm:()=>true,addEventListener:(k,f)=>listeners[k]=f,fetch:async(url,options)=>{calls.push({url,options});return {ok:true,json:async()=>url.endsWith('ej_vip_enrollment_open')?enrollmentOpen:data}}};
  ctx.window=ctx;vm.createContext(ctx);vm.runInContext(js,ctx);
  return {ctx,storage,els,calls,listeners,setData:d=>data=d,replacement:()=>replacement};
}
(async()=>{
 const closed=fakeApp('',{},false);await new Promise(setImmediate);assert.equal(closed.els.register.hidden,true);assert.equal(closed.els['pilot-info'].hidden,false);await closed.els.signup.submit({preventDefault(){}});assert.equal(closed.calls.length,1);
 const request=fakeApp();await new Promise(setImmediate);request.setData({received:false});request.els.name??={value:'Ana Prueba'};request.els.phone??={value:'60000001'};await request.els.signup.submit({preventDefault(){}});assert.match(request.els.status.textContent,/no podemos recibir más solicitudes/);assert.equal(request.els.submit.disabled,false);
 const a=fakeApp('#'+t);await new Promise(setImmediate);
 assert.equal(a.els.member.textContent,'Ana Ejemplo');assert.equal(a.els.stamps.children.filter(x=>x.className==='stamp filled').length,4);
 assert.equal(a.storage.size,0,'token must not be persisted without action');
 assert.equal(a.calls[0].options.method,'POST');assert.equal(JSON.parse(a.calls[0].options.body).p_token,t);
 a.setData({name:'Ana Ejemplo',member_number:'TEST1234',stamps:5,pending:0,available_certificates:0});await vm.runInContext('refresh()',a.ctx);
 assert.equal(a.els.stamps.children.filter(x=>x.className==='stamp filled').length,5);
 await vm.runInContext('install()',a.ctx);assert.equal(a.storage.get('ej_vip_club_private_card_v1'),t);
 const restored=fakeApp('',Object.fromEntries(a.storage));await new Promise(setImmediate);
 assert.equal(restored.els.member.textContent,'Ana Ejemplo');assert.equal(JSON.parse(restored.calls[0].options.body).p_token,t);
 assert.equal(vm.runInContext("tokenFromInput('https://example.test/ej-inspiration-gestion/vip/#"+"b".repeat(64)+"')",restored.ctx),other);
 assert.equal(vm.runInContext("tokenFromInput('https://evil.test/ej-inspiration-gestion/vip/#"+"b".repeat(64)+"')",restored.ctx),'');
 restored.els.forget.onclick();assert.equal(restored.storage.size,0);
 a.setData(null);await vm.runInContext('refresh()',a.ctx);assert.equal(a.storage.size,0);assert.equal(a.els['vip-card'].hidden,true);
 let fetchListener;const worker={URL,self:{registration:{scope:'https://example.test/ej-inspiration-gestion/vip/'},addEventListener:(k,fn)=>{if(k==='fetch')fetchListener=fn}}};vm.createContext(worker);vm.runInContext(read('vip/sw.js'),worker);
 for(const request of [{method:'POST',url:'https://example.test/ej-inspiration-gestion/vip/'},{method:'GET',url:'https://other.test/rest/v1/rpc/ej_vip_card'},{method:'GET',url:'https://example.test/ej-inspiration-gestion/index.html'}]){let intercepted=false;fetchListener({request,respondWith(){intercepted=true}});assert.equal(intercepted,false)}
 console.log('PASS: pilot frontend blocks public registration, message accuracy, no automatic sending, updated private card, consent-based storage, restore/revocation, isolated PWA shell.');
})().catch(e=>{console.error(e);process.exitCode=1});
