// Backend-only Yappy V2 UAT adapter. Not a deployed public endpoint.
// Source: https://www.yappy.com.pa/comercial/desarrolladores/boton-de-pago-yappy-nueva-integracion/
import { createHmac, timingSafeEqual } from 'node:crypto';
const BASE='https://api-comecom-uat.yappycloud.com';
const statuses=new Set(['E','R','C','X']);
export function verifyNotification({orderId,status,domain,hash}, {secretBase64,expectedDomain}) {
  if(typeof orderId!=='string'||!/^[a-zA-Z0-9]{1,15}$/.test(orderId)||!statuses.has(status)||domain!==expectedDomain||typeof hash!=='string'||!/^[a-fA-F0-9]{64}$/.test(hash)||typeof secretBase64!=='string') return false;
  const secret=Buffer.from(secretBase64,'base64').toString('utf8').split('.')[0];
  if(!secret) return false;
  const computed=createHmac('sha256',secret).update(orderId+status+domain).digest();
  return timingSafeEqual(computed,Buffer.from(hash,'hex'));
}
// quote is an immutable, already validated server-side order; never pass through browser totals.
export async function createUatOrder(quote, {merchantId,domain,ipnUrl,enabled=false}, fetcher=fetch) {
  if(!enabled||!merchantId||!domain||!ipnUrl||!quote?.orderId||!/^[a-zA-Z0-9]{1,15}$/.test(quote.orderId)) throw Error('Yappy UAT not configured');
  const callback=new URL(ipnUrl); if(callback.protocol!=='https:') throw Error('Callback HTTPS required');
  if(!/^\d{8}$/.test(quote.aliasYappy)||!Number.isSafeInteger(quote.subtotalCents)||!Number.isSafeInteger(quote.taxCents)||!Number.isSafeInteger(quote.discountCents)||!Number.isSafeInteger(quote.totalCents)||Math.min(quote.subtotalCents,quote.taxCents,quote.discountCents)<0||quote.totalCents<1||quote.subtotalCents+quote.taxCents-quote.discountCents!==quote.totalCents) throw Error('Invalid server quote');
  const post=async(path,body,token)=>{
    const response=await fetcher(BASE+path,{method:'POST',headers:{'Content-Type':'application/json',...(token?{'Authorization':token}:{})},body:JSON.stringify(body),signal:AbortSignal.timeout(15000)});
    if(!response.ok) throw Error('Yappy UAT unavailable');
    const data=await response.json();
    if(!data?.body) throw Error('Yappy UAT response invalid');
    return data.body;
  };
  const auth=await post('/payments/validate/merchant',{merchantId,urlDomain:domain});
  if(typeof auth.token!=='string'||!auth.token||auth.epochTime==null) throw Error('Yappy auth invalid');
  const money=c=>(c/100).toFixed(2);
  const order=await post('/payments/payment-wc',{merchantId,orderId:quote.orderId,domain,paymentDate:auth.epochTime,aliasYappy:quote.aliasYappy,ipnUrl,discount:money(quote.discountCents),taxes:money(quote.taxCents),subtotal:money(quote.subtotalCents),total:money(quote.totalCents)},auth.token);
  if(!order.transactionId||!order.token||!order.documentName) throw Error('Yappy order response invalid');
  return {transactionId:order.transactionId,token:order.token,documentName:order.documentName};
}
// On verified E notification: look up unique existing provider order, reconcile with trusted
// provider evidence and stored expected amount; apply payment transaction once.
// R/C/X do not mark paid; release held stock only through audited expiry/cancellation workflow.
// Never mark paid just from eventSuccess in the browser. No production URL or secrets in this file.
