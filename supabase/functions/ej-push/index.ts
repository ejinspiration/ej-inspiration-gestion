import {createClient} from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";
const db=createClient(Deno.env.get("SUPABASE_URL")!,Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,{auth:{persistSession:false,autoRefreshToken:false}});
const origin="https://ejinspiration.github.io";
const cors={"Access-Control-Allow-Origin":origin,"Access-Control-Allow-Headers":"authorization,apikey,content-type,x-client-info","Access-Control-Allow-Methods":"POST,OPTIONS","Content-Type":"application/json","Cache-Control":"no-store"};
const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:cors});
const validEndpoint=(e:unknown)=>{try{if(typeof e!=="string"||e.length>2048)return false;const u=new URL(e);const h=u.hostname;return u.protocol==="https:"&&!u.username&&!u.password&&!u.port&&(h==="fcm.googleapis.com"||h==="android.googleapis.com"||h.endsWith(".push.apple.com")||h==="web.push.apple.com"||h.endsWith(".push.services.mozilla.com")||h.endsWith(".notify.windows.com"));}catch{return false}};
const validKey=(v:unknown,min:number,max:number)=>typeof v==="string"&&v.length>=min&&v.length<=max&&/^[A-Za-z0-9_-]+={0,2}$/.test(v);
async function settings(){const {data,error}=await db.from("ej_push_config").select("*").eq("id",1).single();if(error||!data)throw Error("config");return data;}
async function keys(){let c=await settings();if(!c.vapid_private){const k=webpush.generateVAPIDKeys();const {error}=await db.from("ej_push_config").update({vapid_public:k.publicKey,vapid_private:k.privateKey}).eq("id",1).is("vapid_private",null);if(error)throw Error("keys");c=await settings();}return c;}
async function send(d:any,title:string,body:string,c:any,tag:string){
 if(!validEndpoint(d.endpoint))return 410;
 try{await webpush.sendNotification({endpoint:d.endpoint,keys:{p256dh:d.p256dh,auth:d.auth_key}},JSON.stringify({title,body,tag}),{vapidDetails:{subject:"mailto:ej.inspiration26@gmail.com",publicKey:c.vapid_public,privateKey:c.vapid_private},TTL:3600,urgency:"high",timeout:6000});return 201;}catch(e:any){return Number(e.statusCode)||503;}
}
async function dispatch(c:any){
 const {data:jobs,error}=await db.rpc("ej_push_claim");if(error)throw Error("queue");if(!jobs?.length)return {processed:0};
 if(!c.vapid_private)c=await keys();
 let sent=0;
 await Promise.all(jobs.map(async (j:any)=>{
  const {data:d,error:de}=await db.from("ej_push_devices").select("*,profiles!inner(activo)").eq("id",j.device_id).maybeSingle();
  if(de)return;
  if(!d||!d.profiles?.activo){await db.from("ej_push_queue").update({status:"failed"}).eq("id",j.id);return;}
  const status=await send(d,j.title,j.body,c,j.id);
  if(status===201){sent++;await db.from("ej_push_queue").update({status:"sent"}).eq("id",j.id);}
  else if(status===404||status===410){await db.from("ej_push_devices").delete().eq("id",d.id);}
  else if(j.attempts>=5||(status>=400&&status<500&&status!==429)){await db.from("ej_push_queue").update({status:"failed"}).eq("id",j.id);}
 }));
 return {processed:jobs.length,sent};
}
Deno.serve(async(req)=>{
 if(req.method==="OPTIONS")return new Response(null,{headers:cors});
 if(req.method!=="POST")return reply({error:"Método no permitido"},405);
 if(req.headers.get("origin")&&req.headers.get("origin")!==origin)return reply({error:"Origen no permitido"},403);
 try{
  const b=await req.json();
  if(b.action==="dispatch"){
   const c=await settings();
   const supplied=req.headers.get("x-ej-dispatch")||"";
   if(supplied.length!==c.dispatch_token.length)return reply({error:"No autorizado"},401);
   let diff=0;for(let i=0;i<supplied.length;i++)diff|=supplied.charCodeAt(i)^c.dispatch_token.charCodeAt(i);
   if(diff)return reply({error:"No autorizado"},401);
   return reply(await dispatch(c));
  }
  const token=(req.headers.get("authorization")||"").replace(/^Bearer /i,"");
  if(!token)return reply({error:"Sesión requerida"},401);
  const {data:{user},error:ae}=await db.auth.getUser(token);
  if(ae||!user)return reply({error:"Sesión inválida"},401);
  const {data:profile}=await db.from("profiles").select("activo").eq("id",user.id).single();
  if(!profile?.activo)return reply({error:"Perfil no activo"},403);
  if(b.action==="config"){const c=await keys();return reply({publicKey:c.vapid_public});}
  if(b.action==="subscribe"){
   const s=b.subscription;
   if(!validEndpoint(s?.endpoint)||!validKey(s?.keys?.p256dh,80,100)||!validKey(s?.keys?.auth,20,30))return reply({error:"Suscripción inválida"},400);
   const {error}=await db.from("ej_push_devices").upsert({user_id:user.id,endpoint:s.endpoint,p256dh:s.keys.p256dh,auth_key:s.keys.auth,updated_at:new Date().toISOString()},{onConflict:"endpoint"});
   if(error)throw Error("subscribe");
   return reply({ok:true});
  }
  if(b.action==="unsubscribe"){
   const {error}=await db.from("ej_push_devices").delete().eq("user_id",user.id).eq("endpoint",String(b.endpoint||""));if(error)throw Error("unsubscribe");return reply({ok:true});
  }
  if(b.action==="test"){
   const {data:d}=await db.from("ej_push_devices").select("*").eq("user_id",user.id).eq("endpoint",String(b.endpoint||"")).maybeSingle();
   if(!d)return reply({error:"Activa las notificaciones primero"},400);
   const status=await send(d,"EJ Inspiration","Notificación de prueba · Tu dispositivo está conectado.",await keys(),crypto.randomUUID());
   if(status===201)return reply({ok:true});
   if(status===404||status===410)await db.from("ej_push_devices").delete().eq("id",d.id);
   return reply({error:"No se pudo enviar la prueba. Reactiva las notificaciones.",providerStatus:status},502);
  }
  return reply({error:"Acción no válida"},400);
 }catch(e){console.error("EJ push request failed");return reply({error:"No se pudo procesar la notificación"},500);}
});