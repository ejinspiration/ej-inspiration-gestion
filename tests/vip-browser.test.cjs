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
  }else{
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
let balance=4,registered=false;
const server=http.createServer((req,res)=>{
 const url=new URL(req.url,'http://127.0.0.1');
 if(req.method==='POST'){
  let body='';req.on('data',d=>body+=d);req.on('end',()=>{
   res.setHeader('Content-Type','application/json');
   if(url.pathname==='/test/advance'){balance=5;return res.end('{}')}
   const p=JSON.parse(body||'{}');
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
async function run(url){
 const dir=fs.mkdtempSync(path.join(os.tmpdir(),'vip-browser-'));
 try{
  const output=await new Promise((resolve,reject)=>cp.execFile(chrome,['--headless','--no-sandbox','--disable-dev-shm-usage','--disable-gpu','--no-first-run','--disable-background-networking','--disable-sync','--no-proxy-server','--host-resolver-rules=MAP * ~NOTFOUND, EXCLUDE localhost','--user-data-dir='+dir,'--window-size=390,844','--virtual-time-budget=14000','--dump-dom',url],{timeout:45000,maxBuffer:1024*1024},(err,stdout,stderr)=>err?reject(Error('Chrome failed: '+err.message)):resolve(stdout)));
  if(!output.includes('data-test-status="pass"'))throw Error('Browser UI did not pass: '+(output.match(/data-test-error="[^"]*"/)?.[0]||'completion marker absent'));
 }finally{fs.rmSync(dir,{recursive:true,force:true})}
}
(async()=>{try{
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const base='http://127.0.0.1:'+server.address().port+'/vip/';
 await run(base);assert.equal(registered,true);
 await run(base+'#'+token);assert.equal(balance,5);
 console.log('PASS: real headless Chrome registration, private card render, refresh 4→5, installation guidance and layout overflow.');
 }finally{server.close()}
})().catch(e=>{console.error(e);process.exitCode=1});
