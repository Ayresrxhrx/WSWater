import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

const json=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store","Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"GET, OPTIONS"}});
const hex=(bytes:ArrayBuffer)=>Array.from(new Uint8Array(bytes)).map(v=>v.toString(16).padStart(2,"0")).join("");
async function sha256(value:string){return hex(await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value)));}

const resources:Record<string,{scope:string;select:string;order:string}> = {
 customers:{scope:"customers:read",select:"id,customer_code,full_name,phone,email,address,locality,status,created_at",order:"created_at"},
 meters:{scope:"meters:read",select:"id,meter_number,serial_number,brand,model,customer_id,connection_id,installed_at,status",order:"installed_at"},
 readings:{scope:"readings:read",select:"id,meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,status,notes",order:"read_at"},
 invoices:{scope:"invoices:read",select:"id,invoice_number,customer_id,issue_date,due_date,period_start,period_end,consumption_m3,total_amount,balance_due,status,currency_code",order:"issue_date"},
 payments:{scope:"payments:read",select:"id,customer_id,invoice_id,amount,payment_method,reference,paid_at,status",order:"paid_at"},
 assets:{scope:"assets:read",select:"id,name,asset_type,status,location_description,latitude,longitude,capacity_m3,created_at",order:"created_at"},
 work_orders:{scope:"work_orders:read",select:"id,code,title,description,priority,status,asset_id,assigned_to,due_at,completed_at,created_at",order:"created_at"},
 water_production:{scope:"water:read",select:"id,asset_id,source_name,produced_m3,energy_kwh,measured_at,notes",order:"measured_at"}
};

Deno.serve(async(req:Request)=>{
 if(req.method==="OPTIONS")return new Response("ok",{headers:{"Access-Control-Allow-Origin":"*","Access-Control-Allow-Headers":"authorization, apikey, content-type","Access-Control-Allow-Methods":"GET, OPTIONS"}});
 if(req.method!=="GET")return json({error:"Only GET is supported by the public API"},405);
 const token=(req.headers.get("authorization")||"").replace(/^Bearer\s+/i,"").trim();
 if(!token.startsWith("aqg_")||token.length<36)return json({error:"API key missing or invalid"},401);
 const url=Deno.env.get("SUPABASE_URL")||"",key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")||"";
 if(!url||!key)return json({error:"Server not configured"},500);
 const client=createClient(url,key,{auth:{persistSession:false,autoRefreshToken:false}});
 const {data:credential,error:authError}=await client.rpc("verify_api_client",{p_token_hash:await sha256(token)});
 if(authError||!credential?.org_id)return json({error:"API key is invalid, revoked or expired"},401);
 const resourceName=new URL(req.url).pathname.split("/").filter(Boolean).at(-1)||"";
 const resource=resources[resourceName];
 if(!resource)return json({error:"Unknown resource",available:Object.keys(resources)},404);
 const scopes=Array.isArray(credential.scopes)?credential.scopes:[];
 if(!scopes.includes("*")&&!scopes.includes(resource.scope))return json({error:"API key does not have the required scope"},403);
 const urlParams=new URL(req.url).searchParams;
 const limit=Math.max(1,Math.min(500,Number(urlParams.get("limit")||100)||100));
 let query=client.from(resourceName==="water_production"?"water_production_records":resourceName).select(resource.select).eq("org_id",credential.org_id).order(resource.order,{ascending:false}).limit(limit);
 const from=urlParams.get("from");
 if(from&&/^\d{4}-\d{2}-\d{2}/.test(from)){
  const dateColumn=resourceName==="readings"?"read_at":resourceName==="payments"?"paid_at":resourceName==="invoices"?"issue_date":resourceName==="water_production"?"measured_at":"created_at";
  query=query.gte(dateColumn,from);
 }
 const {data,error}=await query;
 if(error)return json({error:"Query failed",detail:error.message},500);
 return json({data:data||[],meta:{resource:resourceName,count:data?.length||0,limit,organisation_id:credential.org_id}});
});
