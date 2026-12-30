// Staged only. No production charge until catalog and inventory checkout are approved.
import { createClient } from "npm:@supabase/supabase-js@2.49.4";
const domain = "https://stephanypitano.com";
const api = "https://apipagosbg.bgeneral.cloud";
const enc = new TextEncoder();
const hex = (bytes: ArrayBuffer) => Array.from(new Uint8Array(bytes), b=>b.toString(16).padStart(2,"0")).join("");
const cors = {"Access-Control-Allow-Origin":domain,"Access-Control-Allow-Methods":"POST,OPTIONS","Access-Control-Allow-Headers":"content-type, apikey, authorization, x-client-info","Vary":"Origin"};
function response(data: unknown,status=200) {return new Response(JSON.stringify(data),{status,headers:{...cors,"Content-Type":"application/json","Cache-Control":"no-store"}})}
const required=(name:string)=>{const value=Deno.env.get(name);if(!value) throw Error("Missing config");return value};
function db(){return createClient(required("SUPABASE_URL"),required("SUPABASE_SERVICE_ROLE_KEY"),{auth:{persistSession:false,autoRefreshToken:false}})}
async function sign(secret:string, message:string) {
 const keyText=new TextDecoder().decode(Uint8Array.from(atob(secret),c=>c.charCodeAt(0))).split(".")[0];
 if(!keyText) throw Error("Invalid key");
 const key=await crypto.subtle.importKey("raw",enc.encode(keyText),{name:"HMAC",hash:"SHA-256"},false,["sign"]);
 return hex(await crypto.subtle.sign("HMAC",key,enc.encode(message)));
}
function equal(a:string,b:string){if(a.length!==b.length)return false;let result=0;for(let i=0;i<a.length;i++)result|=a.charCodeAt(i)^b.charCodeAt(i);return result===0}
async function post(path:string, body:unknown, token?:string){
 const r=await fetch(api+path,{method:"POST",headers:{"Content-Type":"application/json",...(token?{Authorization:token}:{})},body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
 const data=await r.json();if(!r.ok||data?.status?.code!=="0000"||!data.body)throw Error("Provider did not confirm");return data.body;
}
Deno.serve(async req=>{
 const url=new URL(req.url);
 const origin=req.headers.get("origin");
 if(req.method==="OPTIONS")return origin===domain?new Response(null,{status:204,headers:cors}):response({},403);
 try{
  if(req.method==="GET"){
   const id=url.searchParams.get("orderId")||"",status=url.searchParams.get("status")||"",hash=url.searchParams.get("hash")||"",receivedDomain=url.searchParams.get("domain")||"";
   if(receivedDomain!==domain||!(/^[A-Z0-9]{1,15}$/).test(id)||!["E","R","C","X"].includes(status)||!(/^[0-9a-f]{64}$/i).test(hash))return response({success:false},400);
   const expected=await sign(required("YAPPY_SECRET"),id+status+receivedDomain);
   if(!equal(expected,hash.toLowerCase()))return response({success:false},403);
   const {data,error}=await db().rpc("ej_yappy_notificar",{p_id:id,p_estado:status});
   if(error)return response({success:false},503);
   return response({success:data===true},data===true?200:404);
  }
  if(req.method!=="POST"||origin!==domain)return response({},405);
  if(Deno.env.get("YAPPY_ENABLED")!=="true")return response({error:"Pagos web todavía no disponibles"},503);
  const payload=await req.json();
  if(!(/^[a-f0-9]{64}$/).test(payload.checkoutToken||"")||!(/^[6]\d{7}$/).test(payload.aliasYappy||""))return response({error:"Datos de pago inválidos"},400);
  const merchantId=required("YAPPY_MERCHANT_ID");
  required("YAPPY_SECRET"); 
  const tokenHash=hex(await crypto.subtle.digest("SHA-256",enc.encode(payload.checkoutToken)));
  const client=db();
  const {data,error}=await client.rpc("ej_yappy_reclamar",{p_token_hash:tokenHash});
  if(error||data?.length!==1)return response({error:"Pedido no disponible para pagar; consulta el estado"},409);
  const intent=data[0];
  try{
   const merchant=await post("/payments/validate/merchant",{merchantId,urlDomain:domain});
   const amount=Number(intent.monto).toFixed(2);
   const payment=await post("/payments/payment-wc",{merchantId,orderId:intent.id,domain,paymentDate:merchant.epochTime,aliasYappy:payload.aliasYappy,ipnUrl:required("YAPPY_IPN_URL"),discount:"0.00",taxes:"0.00",subtotal:amount,total:amount},merchant.token);
   if(!payment.transactionId||!payment.token||!payment.documentName)throw Error("Incomplete payment response");
   const result=await client.from("ej_yappy_intentos").update({estado:"pendiente",actualizado_en:new Date().toISOString()}).eq("id",intent.id).eq("estado","iniciando");
   if(result.error)throw Error("Database unavailable");
   return response({body:{transactionId:payment.transactionId,token:payment.token,documentName:payment.documentName}});
  }catch{
   await client.from("ej_yappy_intentos").update({estado:"incierto",actualizado_en:new Date().toISOString()}).eq("id",intent.id).eq("estado","iniciando");
   return response({error:"No se pudo confirmar el inicio. Consulta el estado antes de repetir."},503);
  }
 }catch{return response({error:"No disponible"},503)}
});
