/* Real headless Chromium UI regression; all requests go to a local fake API. */
const assert=require('node:assert/strict'),http=require('node:http'),fs=require('node:fs'),path=require('node:path'),os=require('node:os'),cp=require('node:child_process');
const project=path.resolve(__dirname,'..'),token='b'.repeat(64);
const chrome=process.env.CHROME_BIN||['google-chrome','chromium','chromium-browser'].map(x=>{try{return cp.execFileSync('which',[x],{encoding:'utf8'}).trim()}catch{return ''}}).find(Boolean);
assert.ok(chrome,'Headless Chrome is required for this regression test');
const driver=`(async()=>{
 const wait=async(fn)=>{for(let i=0;i<60;i++){if(fn())return;await new Promise(r=>setTimeout(r,100))}throw Error('UI timed out')};
 const check=(v,msg)=>{if(!v)throw Error(msg)};
 try{
  if(location.hash){
   await wait(()=>document.getElementById('member').textContent==='Clienta Ficticia'&&!document.getElementById('vip-card').hidden);
   check(document.querySelectorAll('.stamp.filled').length===4,'Initial four marks not visible');
   await fetch('/test/advance',{method:'POST'});
   document.getElementById('refresh').click();
   await wait(()=>document.querySelectorAll('.stamp.filled').length===5);
   document.getElementById('install').click();
   await wait(()=>localStorage.getItem('ej_vip_club_private_card_v1')===location.hash.slice(1));
   check(!document.getElementById('install-guide').hidden,'Installation fallback is not shown');
  }else if(location.search.includes('closed')){
   await wait(()=>document.getElementById('pilot-info')&&!document.getElementById('pilot-info').hidden);
   check(document.getElementById('register').hidden,'Public signup exposed in pilot');
  }else{
   await wait(()=>!document.getElementById('register').hidden);
   document.getElementById('name').value='Clienta Ficticia';
   document.getElementById('phone').value='+507 6000-0001';
   document.querySelector('#signup input[type=checkbox]').checked=true;
   document.getElementById('submit').click();
   await wait(()=>document.getElementById('signup').hidden);
   check(document.getElementById('status').textContent.includes('Solicitud recibida'),'Registration confirmation missing');
  }
  check(document.documentElement.scrollWidth<=window.innerWidth+1,'Horizontal overflow');
  document.body.dataset.testStatus='pass';
 }catch(e){document.body.dataset.testStatus='failed';document.body.dataset.testError=e.message}
})();`;
let balance=4,registered=false,enrollmentOpen=false;
const server=http.createServer((req,res)=>{
 const url=new URL(req.url,'http://127.0.0.1');
 if(req.method==='POST'){
  let body='';req.on('data',d=>body+=d);req.on('end',()=>{
   res.setHeader('Content-Type','application/json');
   if(url.pathname==='/test/advance'){balance=5;return res.end('{}')}
   const p=JSON.parse(body||'{}');
   if(url.pathname==='/rest/v1/rpc/ej_vip_enrollment_open')return res.end(JSON.stringify(enrollmentOpen));
   if(url.pathname==='/rest/v1/rpc/ej_vip_card'&&p.p_token===token)return res.end(JSON.stringify({name:'Clienta Ficticia',member_number:'TEST1234',stamps:balance,available_certificates:0,pending:0,hold:false}));
   if(url.pathname==='/rest/v1/rpc/ej_vip_request'&&p.p_phone==='60000001'){registered=true;return res.end('{"received":true}')}
   res.statusCode=400;return res.end('{"error":"fake request rejected"}');
  });return;
 }
 let file=url.pathname==='/vip/'?'vip/index.html':url.pathname.slice(1);
 if(!['vip/index.html','vip/manifest.webmanifest','vip/sw.js','vip/icon-192.png','vip/icon-512.png'].includes(file)){res.statusCode=404;return res.end('Not found')}
 if(file.endsWith('.html')){
  res.setHeader('Content-Type','text/html;charset=utf-8');
  const html=fs.readFileSync(path.join(project,file),'utf8').replace(/const API=.*?, KEY="[^"]+";/,'const API=location.origin, KEY="test-only";').replace('</body>','<script>'+driver+'</script></body>');
  return res.end(html);
 }
 res.setHeader('Content-Type',file.endsWith('.png')?'image/png':file.endsWith('.webmanifest')?'application/manifest+json':'application/javascript');
 res.end(fs.readFileSync(path.join(project,file)));
});
const sleep=ms=>new Promise(r=>setTimeout(r,ms));
async function waitFor(fn,timeout=20000){const end=Date.now()+timeout;while(Date.now()<end){try{const v=await fn();if(v)return v}catch(e){}await sleep(100)}throw Error('Timed out waiting for Chrome')}
async function run(url){
 assert.equal(typeof WebSocket,'function','Node 22+ WebSocket is required');
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'vip-browser-'));
 const proc=cp.spawn(chrome,['--headless','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--no-proxy-server','--remote-debugging-port=0','--remote-allow-origins=*','--user-data-dir='+dir,'about:blank'],{stdio:'ignore'});
 let ws;
 try{
  const port=await waitFor(()=>{const f=path.join(dir,'DevToolsActivePort');if(!fs.existsSync(f))return null;return fs.readFileSync(f,'utf8').split('\n')[0]},12000);
  const target=await (await fetch('http://127.0.0.1:'+port+'/json/new?about:blank',{method:'PUT'})).json();
  ws=new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve,reject)=>{ws.addEventListener('open',resolve,{once:true});ws.addEventListener('error',reject,{once:true})});
  let id=0;const callbacks=new Map(), errors=[];
  ws.addEventListener('message',e=>{const m=JSON.parse(e.data);if(m.id&&callbacks.has(m.id)){const {resolve,reject}=callbacks.get(m.id);callbacks.delete(m.id);m.error?reject(Error(m.error.message)):resolve(m.result)}else if(m.method==='Runtime.exceptionThrown'){errors.push(m.params?.exceptionDetails?.exception?.description||m.params?.exceptionDetails?.text)}});
  const c=(method,params={})=>new Promise((resolve,reject)=>{const n=++id;callbacks.set(n,{resolve,reject});ws.send(JSON.stringify({id:n,method,params}));setTimeout(()=>{if(callbacks.delete(n))reject(Error('CDP timeout '+method))},4000).unref()});
  const evaluate=async expression=>(await c('Runtime.evaluate',{expression,returnByValue:true})).result.value;
  await c('Page.enable');await c('Runtime.enable');
  await c('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
  await c('Emulation.setTouchEmulationEnabled',{enabled:true});
  await c('Page.navigate',{url});
  let status;
  try{status=await waitFor(()=>evaluate("document.body?.dataset.testStatus || ''"),18000)}
  catch(e){const page=await evaluate("JSON.stringify({url:location.href,title:document.title,body:document.body?.innerText.slice(0,240)})");throw Error('UI completion marker absent: '+page+'; JavaScript: '+errors.join('; ').slice(0,400))}
  if(status!=='pass')throw Error('Browser UI did not pass: '+await evaluate("document.body.dataset.testError"));
  const viewport=await evaluate("({width:innerWidth, scroll:document.documentElement.scrollWidth})");
  assert.equal(viewport.width,390);assert.ok(viewport.scroll<=391);
 }finally{if(ws)ws.close();proc.kill('SIGTERM');await Promise.race([new Promise(r=>proc.once('exit',r)),sleep(1000)]);fs.rmSync(dir,{recursive:true,force:true})}
}
(async()=>{try{
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const base='http://127.0.0.1:'+server.address().port+'/vip/';
 await run(base+'?closed');assert.equal(registered,false);enrollmentOpen=true;await run(base);assert.equal(registered,true);
 await run(base+'#'+token);assert.equal(balance,5);
 console.log('PASS: real headless Chrome closed pilot, public registration, private card render, refresh 4→5, installation guidance and layout overflow.');
 }finally{server.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
