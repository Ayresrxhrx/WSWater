import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const hex=(bytes:ArrayBuffer)=>Array.from(new Uint8Array(bytes)).map(v=>v.toString(16).padStart(2,"0")).join("");
async function sha256(value:string){return hex(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value)));}
Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:{"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"POST, OPTIONS"}});
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const token=(req.headers.get("authorization")||"").replace(/^Bearer\s+/i,"").trim();
 if(!token.startsWith("aqiot_")||token.length<40)return json({error:"Device token missing or invalid"},401);
 const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
 if(!url||!key)return json({error:"Server not configured"},500);
 const body=await req.json().catch(()=>null);
 if(!body||typeof body.org_id!=="string"||typeof body.device_code!=="string"||typeof body.metric_key!=="string")return json({error:"Invalid payload"},400);
 const value=body.numeric_value===null||body.numeric_value===undefined?null:Number(body.numeric_value);
 if(value!==null&&!Number.isFinite(value))return json({error:"numeric_value must be finite"},400);
 const recordedAt=body.recorded_at?new Date(body.recorded_at):new Date();
 if(Number.isNaN(recordedAt.getTime())||recordedAt.getTime()>Date.now()+300000||recordedAt.getTime()<Date.now()-7*86400000)return json({error:"recorded_at outside accepted window"},400);
 const client=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data,error}=await client.rpc("ingest_iot_telemetry",{
  p_org_id:body.org_id,p_device_code:body.device_code,p_token_hash:await sha256(token),
  p_metric_key:body.metric_key,p_numeric_value:value,p_unit:typeof body.unit==="string"?body.unit.slice(0,30):null,
  p_payload:body.payload&&typeof body.payload==="object"?body.payload:{},
  p_recorded_at:recordedAt.toISOString()
 });
 if(error)return json({error:"Telemetry rejected",detail:error.message},401);
 return json({accepted:true,telemetry_id:data,recorded_at:recordedAt.toISOString()});
});
