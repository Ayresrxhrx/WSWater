import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2";

type ReportKey = "billing"|"payments"|"customers"|"readings"|"water_balance"|"maintenance"|"quality"|"inventory"|"service_desk"|"fleet";
type ReportSpec = { table:string; select:string; order?:string };

const specs:Record<ReportKey,ReportSpec>={
 billing:{table:"invoices",select:"invoice_number,customer_id,issue_date,due_date,period_start,period_end,consumption_m3,subtotal,tax_amount,total_amount,balance_due,status,currency_code",order:"issue_date"},
 payments:{table:"payments",select:"customer_id,invoice_id,amount,payment_method,reference,paid_at,status",order:"paid_at"},
 customers:{table:"customers",select:"customer_code,full_name,phone,email,tax_number,customer_type,address,locality,status,created_at",order:"created_at"},
 readings:{table:"meter_readings",select:"meter_id,customer_id,previous_reading,current_reading,consumption_m3,read_at,status,notes",order:"read_at"},
 water_balance:{table:"v_water_balance_daily",select:"day,produced_m3,consumption_m3,estimated_unbilled_m3,estimated_loss_pct",order:"day"},
 maintenance:{table:"work_orders",select:"code,title,description,priority,status,asset_id,assigned_to,due_at,completed_at,maintenance_type,estimated_cost,actual_cost",order:"created_at"},
 quality:{table:"water_quality_samples",select:"sample_code,sampled_at,ph,turbidity_ntu,residual_chlorine,temperature_c,status,lab_name,location_description,assessment_details",order:"sampled_at"},
 inventory:{table:"inventory_items",select:"sku,name,category,unit,quantity,minimum_quantity,unit_cost,created_at",order:"name"},
 service_desk:{table:"customer_service_cases",select:"case_number,customer_id,category,subject,description,priority,status,assigned_to,due_at,resolved_at,resolution,created_at",order:"created_at"},
 fleet:{table:"fleet_vehicles",select:"vehicle_code,registration_number,make,model,vehicle_type,assigned_to,fuel_type,odometer_km,next_service_km,next_service_date,status",order:"registration_number"}
};
const json=(value:unknown,status=200)=>new Response(JSON.stringify(value),{status,headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
const csvCell=(value:unknown)=>'"'+String(value===null||value===undefined?"":typeof value==="object"?JSON.stringify(value):value).replace(/"/g,'""')+'"';
const toCsv=(rows:Record<string,unknown>[])=>{
 const keys=rows.length?Object.keys(rows[0]):["sem_registos"];
 return ["\ufeff"+keys.map(csvCell).join(";"),...rows.map(row=>keys.map(key=>csvCell(row[key])).join(";"))].join("\r\n");
};
const env=(key:string)=>Deno.env.get(key)?.trim()||"";

Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return json({error:"Method not allowed"},405);
 const url=env("SUPABASE_URL"),anonKey=env("SUPABASE_ANON_KEY"),serviceKey=env("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!anonKey||!serviceKey)return json({error:"Supabase server environment is incomplete"},500);
 const token=(req.headers.get("authorization")||"").replace(/^Bearer\s+/i,"").trim();
 if(!token)return json({error:"Authentication required"},401);
 let body:any={};
 try{body=await req.json()}catch{return json({error:"Invalid JSON"},400)}
 const orgId=String(body.org_id||"");
 const admin=createClient(url,serviceKey,{auth:{persistSession:false,autoRefreshToken:false}});
 let role="service_role";
 if(token!==serviceKey){
  const authClient=createClient(url,anonKey,{auth:{persistSession:false,autoRefreshToken:false},global:{headers:{Authorization:"Bearer "+token}}});
  const {data:{user},error:authError}=await authClient.auth.getUser(token);
  if(authError||!user)return json({error:"Invalid session"},401);
  const {data:membership,error:memberError}=await admin.from("organization_members").select("role").eq("org_id",orgId).eq("user_id",user.id).maybeSingle();
  if(memberError)return json({error:"Unable to verify organization access"},500);
  role=membership?.role||"";
  if(!["owner","admin","manager","finance"].includes(role))return json({error:"Insufficient permission"},403);
 }
 if(!orgId)return json({error:"org_id is required"},400);

 if(body.action==="download"){
  const runId=String(body.run_id||"");
  if(!runId)return json({error:"run_id is required"},400);
  const {data:run,error}=await admin.from("report_runs").select("id,file_path,status").eq("org_id",orgId).eq("id",runId).maybeSingle();
  if(error||!run)return json({error:"Report not found"},404);
  if(!run.file_path||run.status!=="completed")return json({error:"Report file is not ready"},409);
  const {data:signed,error:signError}=await admin.storage.from("aquagest-reports").createSignedUrl(run.file_path,60*60);
  if(signError||!signed?.signedUrl)return json({error:"Could not create a temporary download link"},500);
  return json({url:signed.signedUrl,expires_in_seconds:3600});
 }

 if(body.action!=="process")return json({error:"Unsupported action"},400);
 if(!["owner","admin","manager","finance","service_role"].includes(role))return json({error:"Insufficient permission"},403);

 const enqueued=await admin.rpc("enqueue_due_aquagest_scheduled_reports");
 if(enqueued.error && !String(enqueued.error.message||"").includes("permission")) {
  return json({error:"Could not enqueue scheduled reports",detail:enqueued.error.message},500);
 }

 const {data:runs,error:runsError}=await admin.from("report_runs").select("id,report_key,scheduled_report_id").eq("org_id",orgId).eq("status","queued").order("created_at",{ascending:true}).limit(20);
 if(runsError)return json({error:"Could not load report queue",detail:runsError.message},500);
 const results:Array<Record<string,unknown>>=[];
 for(const run of runs||[]){
  const claimed=await admin.from("report_runs").update({status:"running",started_at:new Date().toISOString(),error_message:null}).eq("id",run.id).eq("org_id",orgId).eq("status","queued").select("id").maybeSingle();
  if(claimed.error||!claimed.data)continue;
  try{
   const key=run.report_key as ReportKey, spec=specs[key];
   if(!spec)throw new Error("Unsupported report type: "+run.report_key);
   let query=admin.from(spec.table).select(spec.select).eq("org_id",orgId).limit(5000);
   if(spec.order)query=query.order(spec.order,{ascending:false});
   const {data,error}=await query;
   if(error)throw error;
   const rows=(data||[]) as Record<string,unknown>[];
   const path=orgId+"/"+run.id+".csv";
   const file=new Blob([toCsv(rows)],{type:"text/csv;charset=utf-8"});
   const {error:uploadError}=await admin.storage.from("aquagest-reports").upload(path,file,{contentType:"text/csv",upsert:true});
   if(uploadError)throw uploadError;
   const {error:completeError}=await admin.from("report_runs").update({status:"completed",file_path:path,row_count:rows.length,completed_at:new Date().toISOString(),error_message:null}).eq("id",run.id).eq("org_id",orgId);
   if(completeError)throw completeError;
   if(run.scheduled_report_id){
    const {data:scheduled}=await admin.from("scheduled_reports").select("name,recipient_email").eq("id",run.scheduled_report_id).eq("org_id",orgId).maybeSingle();
    if(scheduled?.recipient_email){
     const {data:signed}=await admin.storage.from("aquagest-reports").createSignedUrl(path,7*24*60*60);
     if(signed?.signedUrl){
      const {error:mailError}=await admin.from("communication_outbox").insert({
       org_id:orgId,channel:"email",recipient:scheduled.recipient_email,
       subject:"Relatório AquaGest: "+scheduled.name,
       body:"O relatório programado está pronto. A ligação de transferência é válida durante 7 dias: "+signed.signedUrl,
       status:"queued",scheduled_at:new Date().toISOString()
      });
      if(mailError)throw mailError;
     }
    }
   }
   results.push({run_id:run.id,status:"completed",row_count:rows.length,file_path:path});
  }catch(error){
   const message=error instanceof Error?error.message:"Unknown report processing error";
   await admin.from("report_runs").update({status:"failed",error_message:message.slice(0,1000),completed_at:new Date().toISOString()}).eq("id",run.id).eq("org_id",orgId);
   results.push({run_id:run.id,status:"failed",error:message});
  }
 }
 const debtNotices=await admin.rpc("enqueue_debt_collection_notices",{p_org_id:orgId});
 const automation=await admin.rpc("process_aquagest_automation_runs",{p_org_id:orgId});
 return json({
  enqueued_reports:enqueued.data??0,
  processed_reports:results.length,
  report_results:results,
  queued_debt_notices:debtNotices.data??0,
  debt_notice_error:debtNotices.error?.message??null,
  automation:automation.data??null,
  automation_error:automation.error?.message??null
 });
});
