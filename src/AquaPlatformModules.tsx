import {useCallback,useEffect,useMemo,useState} from 'react';
import type {FormEvent} from 'react';
import {Activity,AlertTriangle,CalendarClock,CheckCircle2,Clock3,Download,Droplets,Plus,RefreshCw,ShieldCheck,Truck} from 'lucide-react';
import {supabase} from './lib/supabase';

type Org={id:string;name:string};
const money=(value:any)=>new Intl.NumberFormat('pt-MZ',{style:'currency',currency:'MZN'}).format(Number(value)||0);
const dateTime=(value:any)=>value?new Date(value).toLocaleString('pt-MZ'):'—';
const dateOnly=(value:any)=>value?new Date(value+'T00:00:00').toLocaleDateString('pt-MZ'):'—';
const nullableNumber=(value:string)=>value.trim()===''?null:Number(value);
const csvDownload=(name:string,rows:Record<string,any>[])=>{
 const keys=rows.length?Object.keys(rows[0]):[];
 const quote=(v:any)=>'"'+String(v??'').replace(/"/g,'""')+'"';
 const body=[keys.map(quote).join(';'),...rows.map(r=>keys.map(k=>quote(r[k])).join(';'))].join('\r\n');
 const url=URL.createObjectURL(new Blob(['\ufeff'+body],{type:'text/csv;charset=utf-8'}));
 const a=document.createElement('a');a.href=url;a.download=name;a.click();URL.revokeObjectURL(url);
};
function PageHead({eyebrow,title,description,icon:Icon,action}:{eyebrow:string;title:string;description:string;icon:any;action?:any}){
 return <div className="heading"><div><small>{eyebrow}</small><h1>{title}</h1><p>{description}</p></div><div className="exp-head-actions">{action}<Icon size={22}/></div></div>;
}
function ErrorBox({value}:{value:string}){return value?<div className="aqua-error" role="alert">{value}</div>:null}
function Notice({value}:{value:string}){return value?<div className="aqua-success"><CheckCircle2 size={16}/>{value}</div>:null}
function Empty({children}:{children:string}){return <div className="exp-empty">{children}</div>}

export function AquaQualityWorkspace({org,role}:{org:Org;role:string}){
 const canEdit=['owner','admin','manager'].includes(role),canAssess=canEdit||role==='technician';
 const [limits,L]=useState<any>({ph_min:'',ph_max:'',turbidity_max_ntu:'',chlorine_min:'',chlorine_max:'',temperature_min_c:'',temperature_max_c:''});
 const [samples,S]=useState<any[]>([]),[loading,B]=useState(true),[busy,U]=useState(false),[error,E]=useState(''),[notice,N]=useState('');
 const [form,F]=useState<any>({sample_code:'',sampled_at:new Date().toISOString().slice(0,16),ph:'',turbidity_ntu:'',residual_chlorine:'',temperature_c:'',lab_name:'',location_description:''});
 const load=useCallback(async()=>{
  if(!supabase)return;B(true);E('');
  const [a,b]=await Promise.all([
   supabase.from('operational_alert_settings').select('ph_min,ph_max,turbidity_max_ntu,chlorine_min,chlorine_max,temperature_min_c,temperature_max_c').eq('org_id',org.id).maybeSingle(),
   supabase.from('water_quality_samples').select('id,sample_code,sampled_at,ph,turbidity_ntu,residual_chlorine,temperature_c,status,assessment_details,assessed_at,lab_name,location_description').eq('org_id',org.id).order('sampled_at',{ascending:false}).limit(100)
  ]);
  const failure=a.error||b.error;if(failure)E(failure.message);
  if(a.data)L(Object.fromEntries(Object.entries(a.data).map(([k,v])=>[k,v===null?'':String(v)])));
  S(b.data||[]);B(false);
 },[org.id]);
 useEffect(()=>{void load()},[load]);
 const saveLimits=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;U(true);E('');N('');
  const fields=['ph_min','ph_max','turbidity_max_ntu','chlorine_min','chlorine_max','temperature_min_c','temperature_max_c'];
  const payload:any={org_id:org.id,updated_at:new Date().toISOString()};
  for(const key of fields)payload[key]=nullableNumber(String(limits[key]??''));
  const {data:user}=await supabase.auth.getUser();payload.updated_by=user.user?.id||null;
  const {error}=await supabase.from('operational_alert_settings').upsert(payload,{onConflict:'org_id'});
  U(false);if(error){E(error.message);return}N('Limites de qualidade guardados. As normas aplicáveis devem ser definidas pelo responsável técnico.');await load();
 };
 const addSample=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;U(true);E('');N('');
  const {data:user}=await supabase.auth.getUser();
  const payload={org_id:org.id,sample_code:form.sample_code.trim(),sampled_at:new Date(form.sampled_at).toISOString(),
   ph:nullableNumber(form.ph),turbidity_ntu:nullableNumber(form.turbidity_ntu),residual_chlorine:nullableNumber(form.residual_chlorine),
   temperature_c:nullableNumber(form.temperature_c),lab_name:form.lab_name.trim()||null,location_description:form.location_description.trim()||null,
   recorded_by:user.user?.id||null,status:'pending',results:{}};
  const {data,error}=await supabase.from('water_quality_samples').insert(payload).select('id').single();
  if(error){U(false);E(error.message);return}
  const evaluated=await supabase.rpc('assess_water_quality_sample',{p_sample_id:data.id});
  U(false);if(evaluated.error){E('A amostra foi guardada, mas a avaliação falhou: '+evaluated.error.message);await load();return}
  const status=evaluated.data?.status||'avaliada';N('Amostra registada e avaliada: '+String(status).replaceAll('_',' ')+'.');
  F({sample_code:'',sampled_at:new Date().toISOString().slice(0,16),ph:'',turbidity_ntu:'',residual_chlorine:'',temperature_c:'',lab_name:'',location_description:''});await load();
 };
 const assess=async(id:string)=>{if(!supabase)return;U(true);E('');const {data,error}=await supabase.rpc('assess_water_quality_sample',{p_sample_id:id});U(false);if(error)E(error.message);else{N('Avaliação concluída: '+String(data?.status||'').replaceAll('_',' '));await load()}};
 return <div className="enterprise-page">
  <PageHead eyebrow="CONTROLO SANITÁRIO" title="Qualidade da água" description="Definição de limites por organização, recolha de amostras e avaliação rastreável dos parâmetros medidos." icon={Droplets} action={<button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button>}/>
  <ErrorBox value={error}/><Notice value={notice}/>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Limites operacionais</b><small>Não são impostos valores legais pré-definidos. Introduz os limites aprovados pelo laboratório ou autoridade competente.</small></div><ShieldCheck/></div>
   <form className="formgrid aqua-platform-form" onSubmit={saveLimits}>
    {([['ph_min','pH mínimo'],['ph_max','pH máximo'],['turbidity_max_ntu','Turbidez máxima (NTU)'],['chlorine_min','Cloro residual mínimo'],['chlorine_max','Cloro residual máximo'],['temperature_min_c','Temperatura mínima (°C)'],['temperature_max_c','Temperatura máxima (°C)']] as const).map(([key,label])=><label key={key}>{label}<input type="number" step="0.001" value={limits[key]??''} onChange={e=>L((v:any)=>({...v,[key]:e.target.value}))} disabled={!canEdit}/></label>)}
    {canEdit&&<div className="exp-form-actions"><button className="primary" disabled={busy}>Guardar limites de qualidade</button></div>}
   </form>
  </div>
  {canAssess&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Registar amostra</b><small>Os parâmetros podem ficar em branco quando não tiverem sido medidos.</small></div><Plus/></div>
   <form className="aqua-platform-form" onSubmit={addSample}>
    <div className="formgrid">
     <label>Código da amostra<input required maxLength={80} value={form.sample_code} onChange={e=>F((v:any)=>({...v,sample_code:e.target.value}))} placeholder="Código do laboratório"/></label>
     <label>Data e hora<input required type="datetime-local" value={form.sampled_at} onChange={e=>F((v:any)=>({...v,sampled_at:e.target.value}))}/></label>
     <label>pH<input type="number" min="0" max="14" step="0.001" value={form.ph} onChange={e=>F((v:any)=>({...v,ph:e.target.value}))}/></label>
     <label>Turbidez (NTU)<input type="number" min="0" step="0.001" value={form.turbidity_ntu} onChange={e=>F((v:any)=>({...v,turbidity_ntu:e.target.value}))}/></label>
     <label>Cloro residual<input type="number" min="0" step="0.001" value={form.residual_chlorine} onChange={e=>F((v:any)=>({...v,residual_chlorine:e.target.value}))}/></label>
     <label>Temperatura (°C)<input type="number" step="0.001" value={form.temperature_c} onChange={e=>F((v:any)=>({...v,temperature_c:e.target.value}))}/></label>
     <label>Laboratório<input value={form.lab_name} onChange={e=>F((v:any)=>({...v,lab_name:e.target.value}))}/></label>
     <label>Ponto de recolha<input value={form.location_description} onChange={e=>F((v:any)=>({...v,location_description:e.target.value}))}/></label>
    </div>
    <div className="exp-form-actions"><button className="primary" disabled={busy}>Guardar e avaliar amostra</button></div>
   </form>
  </div>}
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Histórico de amostras</b><small>{samples.length} amostra(s), ordenadas da mais recente.</small></div><button className="secondary" onClick={()=>csvDownload('aquagest-qualidade-agua.csv',samples.map(x=>({codigo:x.sample_code,data:x.sampled_at,pH:x.ph,turbidez:x.turbidity_ntu,cloro:x.residual_chlorine,temperatura:x.temperature_c,estado:x.status,ponto:x.location_description})))}><Download size={15}/> CSV</button></div>
   {loading?<Empty>A carregar amostras…</Empty>:samples.length?<div className="tablewrap"><table><thead><tr><th>Amostra</th><th>Data</th><th>pH</th><th>Turbidez</th><th>Cloro</th><th>Temperatura</th><th>Resultado</th><th>Acções</th></tr></thead><tbody>{samples.map(x=><tr key={x.id}><td><b>{x.sample_code}</b><small>{x.location_description||x.lab_name||''}</small></td><td>{dateTime(x.sampled_at)}</td><td>{x.ph??'—'}</td><td>{x.turbidity_ntu??'—'}</td><td>{x.residual_chlorine??'—'}</td><td>{x.temperature_c??'—'}</td><td><span className={'exp-pill '+(x.status==='compliant'?'good':x.status==='non_compliant'?'warn':'')}>{String(x.status||'pending').replaceAll('_',' ')}</span></td><td>{canAssess&&<button className="secondary" disabled={busy} onClick={()=>void assess(x.id)}>Reavaliar</button>}</td></tr>)}</tbody></table></div>:<Empty>Sem amostras registadas. Regista a primeira amostra para iniciar o histórico.</Empty>}
  </div>
 </div>;
}

export function AquaSlaWorkspace({org,role}:{org:Org;role:string}){
 const canEdit=['owner','admin','manager'].includes(role);
 const [policies,P]=useState<any[]>([]),[cases,C]=useState<any[]>([]),[loading,L]=useState(true),[busy,B]=useState(false),[error,E]=useState(''),[notice,N]=useState('');
 const [form,F]=useState<any>({category:'billing',priority:'normal',first_response_minutes:'240',resolution_minutes:'1440'});
 const load=useCallback(async()=>{if(!supabase)return;L(true);E('');const [a,b]=await Promise.all([
  supabase.from('service_level_policies').select('*').eq('org_id',org.id).order('category').order('priority'),
  supabase.from('customer_service_cases').select('id,case_number,category,subject,priority,status,first_response_due_at,first_response_at,due_at,created_at').eq('org_id',org.id).in('status',['open','assigned','in_progress','waiting_customer']).order('due_at',{ascending:true}).limit(100)
 ]);const err=a.error||b.error;if(err)E(err.message);P(a.data||[]);C(b.data||[]);L(false)},[org.id]);
 useEffect(()=>{void load()},[load]);
 const save=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;B(true);E('');N('');
  const {data:user}=await supabase.auth.getUser();
  const {error}=await supabase.from('service_level_policies').upsert({org_id:org.id,category:form.category.trim(),priority:form.priority,first_response_minutes:Number(form.first_response_minutes),resolution_minutes:Number(form.resolution_minutes),is_active:true,created_by:user.user?.id||null,updated_at:new Date().toISOString()},{onConflict:'org_id,category,priority'});
  B(false);if(error)E(error.message);else{N('Política SLA guardada. Novos casos usarão automaticamente o prazo de resolução configurado.');await load()}
 };
 const markFirstResponse=async(c:any)=>{if(!supabase)return;const {data:user}=await supabase.auth.getUser();const {error}=await supabase.from('customer_service_cases').update({first_response_at:new Date().toISOString()}).eq('org_id',org.id).eq('id',c.id).is('first_response_at',null);if(error)E(error.message);else{N('Primeira resposta registada por '+(user.user?.email||'utilizador autenticado')+'.');await load()}};
 const toggle=async(p:any)=>{if(!supabase)return;const {error}=await supabase.from('service_level_policies').update({is_active:!p.is_active,updated_at:new Date().toISOString()}).eq('id',p.id).eq('org_id',org.id);if(error)E(error.message);else load()};
 return <div className="enterprise-page">
  <PageHead eyebrow="ATENDIMENTO E NÍVEIS DE SERVIÇO" title="SLA & Atendimento" description="Define prazos de resposta e resolução por categoria e prioridade. Os novos casos recebem automaticamente a data limite." icon={Clock3} action={<button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button>}/>
  <ErrorBox value={error}/><Notice value={notice}/>
  {canEdit&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Nova política de SLA</b><small>Os prazos são definidos em minutos e aplicados aos novos casos.</small></div><Plus/></div>
   <form className="aqua-platform-form" onSubmit={save}><div className="formgrid">
    <label>Categoria<select value={form.category} onChange={e=>F((v:any)=>({...v,category:e.target.value}))}>{['billing','water_quality','supply','meter','connection','complaint','other'].map(x=><option key={x} value={x}>{x.replaceAll('_',' ')}</option>)}</select></label>
    <label>Prioridade<select value={form.priority} onChange={e=>F((v:any)=>({...v,priority:e.target.value}))}>{['low','normal','high','urgent'].map(x=><option key={x}>{x}</option>)}</select></label>
    <label>Primeira resposta (minutos)<input required type="number" min="1" max="525600" value={form.first_response_minutes} onChange={e=>F((v:any)=>({...v,first_response_minutes:e.target.value}))}/></label>
    <label>Resolução (minutos)<input required type="number" min="1" max="525600" value={form.resolution_minutes} onChange={e=>F((v:any)=>({...v,resolution_minutes:e.target.value}))}/></label>
   </div><div className="exp-form-actions"><button className="primary" disabled={busy}>Guardar política</button></div></form>
  </div>}
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Políticas configuradas</b><small>{policies.length} política(s)</small></div><ShieldCheck/></div>
   {loading?<Empty>A carregar políticas…</Empty>:policies.length?<div className="tablewrap"><table><thead><tr><th>Categoria</th><th>Prioridade</th><th>1.ª resposta</th><th>Resolução</th><th>Estado</th><th></th></tr></thead><tbody>{policies.map(p=><tr key={p.id}><td>{p.category}</td><td>{p.priority}</td><td>{p.first_response_minutes} min</td><td>{p.resolution_minutes} min</td><td>{p.is_active?'Activa':'Pausada'}</td><td>{canEdit&&<button className="secondary" onClick={()=>void toggle(p)}>{p.is_active?'Pausar':'Activar'}</button>}</td></tr>)}</tbody></table></div>:<Empty>Ainda não existem políticas. Cria uma para iniciar a gestão de SLA.</Empty>}
  </div>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Casos em aberto</b><small>Casos ordenados pelo prazo limite.</small></div><AlertTriangle/></div>
   {loading?<Empty>A carregar casos…</Empty>:cases.length?<div className="tablewrap"><table><thead><tr><th>Protocolo</th><th>Assunto</th><th>Prioridade</th><th>Estado</th><th>Prazo 1.ª resposta</th><th>Prazo de resolução</th><th>SLA</th><th>Acção</th></tr></thead><tbody>{cases.map(c=>{const late=c.due_at&&new Date(c.due_at).getTime()<Date.now();return <tr key={c.id}><td>{c.case_number}</td><td>{c.subject}</td><td>{c.priority}</td><td>{c.status}</td><td>{c.first_response_at?dateTime(c.first_response_at):dateTime(c.first_response_due_at)}</td><td>{dateTime(c.due_at)}</td><td><span className={'exp-pill '+(late?'warn':'good')}>{!c.due_at?'Sem prazo':late?'Resolução atrasada':'Dentro do prazo'}</span>{!c.first_response_at&&c.first_response_due_at&&new Date(c.first_response_due_at).getTime()<Date.now()&&<small>1.ª resposta atrasada</small>}</td><td>{!c.first_response_at&&(canEdit||role==='customer_service')?<button className="secondary" onClick={()=>void markFirstResponse(c)}>Marcar resposta</button>:'—'}</td></tr>})}</tbody></table></div>:<Empty>Não existem casos em aberto.</Empty>}
  </div>
 </div>;
}

export function AquaReportsAutomationWorkspace({org,role}:{org:Org;role:string}){
 const canEdit=['owner','admin','manager'].includes(role);
 const [reports,R]=useState<any[]>([]),[runs,U]=useState<any[]>([]),[rules,G]=useState<any[]>([]),[assets,A]=useState<any[]>([]),[loading,L]=useState(true),[busy,B]=useState(false),[error,E]=useState(''),[notice,N]=useState('');
 const [f,F]=useState<any>({name:'',report_key:'billing',frequency:'monthly',recipient_email:'',next_run_at:new Date(Date.now()+3600000).toISOString().slice(0,16)});
 const [rule,Q]=useState<any>({name:'',trigger_key:'case_overdue',action_key:'create_in_app_alert',recipient:'',subject:'',body:'',asset_id:'',priority:'normal'});
 const load=useCallback(async()=>{if(!supabase)return;L(true);E('');const [a,b,c,d]=await Promise.all([
  supabase.from('scheduled_reports').select('*').eq('org_id',org.id).order('next_run_at'),
  supabase.from('report_runs').select('*').eq('org_id',org.id).order('created_at',{ascending:false}).limit(50),
  supabase.from('automation_rules').select('*').eq('org_id',org.id).order('created_at',{ascending:false}),
  supabase.from('assets').select('id,name,asset_type').eq('org_id',org.id).order('name')
 ]);const err=a.error||b.error||c.error||d.error;if(err)E(err.message);R(a.data||[]);U(b.data||[]);G(c.data||[]);A(d.data||[]);L(false)},[org.id]);
 useEffect(()=>{void load()},[load]);
 const addReport=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;B(true);E('');N('');const {data:user}=await supabase.auth.getUser();
  const {error}=await supabase.from('scheduled_reports').insert({org_id:org.id,name:f.name.trim(),report_key:f.report_key,frequency:f.frequency,recipient_email:f.recipient_email.trim()||null,next_run_at:new Date(f.next_run_at).toISOString(),created_by:user.user?.id||null});
  B(false);if(error)E(error.message);else{N('Agendamento guardado. A execução automática requer o worker agendado e as credenciais de envio configuradas.');F((v:any)=>({...v,name:'',recipient_email:''}));await load()}
 };
 const addRule=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;B(true);E('');const {data:user}=await supabase.auth.getUser();
  const config:any={};if(rule.recipient.trim())config.recipient=rule.recipient.trim();if(rule.subject.trim())config.subject=rule.subject.trim();if(rule.body.trim())config.body=rule.body.trim();if(rule.asset_id)config.asset_id=rule.asset_id;if(rule.priority)config.priority=rule.priority;
  const {error}=await supabase.from('automation_rules').insert({org_id:org.id,name:rule.name.trim(),trigger_key:rule.trigger_key,action_key:rule.action_key,config,created_by:user.user?.id||null,is_active:false});
  B(false);if(error)E(error.message);else{N('Regra criada desligada. Activa-a depois de validar a configuração da automação.');Q({name:'',trigger_key:'case_overdue',action_key:'create_in_app_alert',recipient:'',subject:'',body:'',asset_id:'',priority:'normal'});await load()}
 };
 const toggleRule=async(x:any)=>{if(!supabase)return;const {error}=await supabase.from('automation_rules').update({is_active:!x.is_active,updated_at:new Date().toISOString()}).eq('org_id',org.id).eq('id',x.id);if(error)E(error.message);else load()};
 const processQueue=async()=>{if(!supabase)return;B(true);E('');N('');const {data,error}=await supabase.functions.invoke('aquagest-job-runner',{body:{org_id:org.id,action:'process'}});B(false);if(error){E(error.message);return}const count=Number(data?.processed_reports||0),automation=data?.automation;N(count+' relatório(s) processado(s). '+Number(automation?.completed||0)+' automação(ões) executada(s).'+(Number(data?.enqueued_reports||0)?' '+data.enqueued_reports+' relatório(s) agendado(s) adicionado(s) à fila.':''));await load()};
 const downloadReport=async(run:any)=>{if(!supabase)return;B(true);E('');const {data,error}=await supabase.functions.invoke('aquagest-job-runner',{body:{org_id:org.id,action:'download',run_id:run.id}});B(false);if(error||!data?.url){E(error?.message||'Não foi possível gerar a ligação de transferência.');return}const link=document.createElement('a');link.href=data.url;link.rel='noopener noreferrer';link.target='_blank';document.body.appendChild(link);link.click();link.remove()};
 const queueRule=async(key:string)=>{if(!supabase)return;B(true);const {data,error}=await supabase.rpc('enqueue_aquagest_automation_event',{p_org_id:org.id,p_trigger_key:key,p_payload:{source:'manual',requested_at:new Date().toISOString()}});B(false);if(error)E(error.message);else{N(String(data||0)+' execução(ões) colocada(s) na fila.');await load()}};
 return <div className="enterprise-page">
  <PageHead eyebrow="AUTOMAÇÃO E DISTRIBUIÇÃO" title="Relatórios programados" description="Configura relatórios recorrentes e regras de automação com fila auditável de execuções." icon={CalendarClock} action={<><button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button><button className="secondary" onClick={()=>csvDownload('aquagest-agendamentos.csv',reports)}><Download size={15}/> Exportar agenda</button></>}/>
  <ErrorBox value={error}/><Notice value={notice}/>
  {canEdit&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Novo relatório programado</b><small>Escolhe o conjunto de dados, a frequência e o destinatário. A fila será processada por um worker.</small></div><Plus/></div>
   <form className="aqua-platform-form" onSubmit={addReport}><div className="formgrid">
    <label>Nome<input required maxLength={120} value={f.name} onChange={e=>F((v:any)=>({...v,name:e.target.value}))}/></label>
    <label>Relatório<select value={f.report_key} onChange={e=>F((v:any)=>({...v,report_key:e.target.value}))}>{[['billing','Facturação'],['payments','Pagamentos'],['customers','Consumidores'],['readings','Leituras'],['water_balance','Balanço hídrico'],['maintenance','Manutenção'],['quality','Qualidade da água'],['inventory','Inventário'],['service_desk','Atendimento'],['fleet','Frota']].map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
    <label>Frequência<select value={f.frequency} onChange={e=>F((v:any)=>({...v,frequency:e.target.value}))}><option value="daily">Diário</option><option value="weekly">Semanal</option><option value="monthly">Mensal</option></select></label>
    <label>Primeira execução<input required type="datetime-local" value={f.next_run_at} onChange={e=>F((v:any)=>({...v,next_run_at:e.target.value}))}/></label>
    <label>Email de destino<input type="email" value={f.recipient_email} onChange={e=>F((v:any)=>({...v,recipient_email:e.target.value}))}/></label>
   </div><div className="exp-form-actions"><button className="primary" disabled={busy}>Guardar agendamento</button></div></form>
  </div>}
  {canEdit&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Nova regra de automação</b><small>As regras são criadas desactivadas para evitar acções acidentais.</small></div><Activity/></div>
   <form className="aqua-platform-form" onSubmit={addRule}><div className="formgrid">
    <label>Nome<input required value={rule.name} onChange={e=>Q((v:any)=>({...v,name:e.target.value}))}/></label>
    <label>Evento<select value={rule.trigger_key} onChange={e=>Q((v:any)=>({...v,trigger_key:e.target.value}))}>{[['quality_non_compliant','Qualidade fora dos limites'],['case_overdue','Caso de atendimento atrasado'],['work_order_overdue','Ordem de trabalho atrasada'],['invoice_overdue','Factura em atraso'],['reservoir_low','Nível de reservatório baixo'],['stock_below_minimum','Stock abaixo do mínimo'],['vehicle_service_due','Revisão de viatura próxima']].map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
    <label>Acção<select value={rule.action_key} onChange={e=>Q((v:any)=>({...v,action_key:e.target.value}))}>{[['create_in_app_alert','Criar alerta na aplicação'],['queue_email','Colocar email na fila'],['queue_sms','Colocar SMS na fila'],['create_work_order','Criar ordem de trabalho']].map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
    {(rule.action_key==='queue_email'||rule.action_key==='queue_sms')&&<label>{rule.action_key==='queue_email'?'Email de destino':'Número de telefone'}<input required type={rule.action_key==='queue_email'?'email':'tel'} value={rule.recipient} onChange={e=>Q((v:any)=>({...v,recipient:e.target.value}))}/></label>}
    {rule.action_key==='queue_email'&&<label>Assunto do email<input value={rule.subject} onChange={e=>Q((v:any)=>({...v,subject:e.target.value}))}/></label>}
    {rule.action_key==='create_work_order'&&<label>Activo para a ordem correctiva<select required value={rule.asset_id} onChange={e=>Q((v:any)=>({...v,asset_id:e.target.value}))}><option value="">Seleccionar activo…</option>{assets.map(x=><option key={x.id} value={x.id}>{x.name} · {x.asset_type}</option>)}</select></label>}
    {rule.action_key==='create_work_order'&&<label>Prioridade da ordem<select value={rule.priority} onChange={e=>Q((v:any)=>({...v,priority:e.target.value}))}>{['low','normal','high','urgent'].map(x=><option key={x}>{x}</option>)}</select></label>}
    <label>Mensagem / descrição (opcional)<textarea rows={3} maxLength={2000} value={rule.body} onChange={e=>Q((v:any)=>({...v,body:e.target.value}))}/></label>
   </div><div className="exp-form-actions"><button className="primary" disabled={busy||(rule.action_key==='create_work_order'&&!rule.asset_id)}>Criar regra</button></div></form>
  </div>}
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Agendamentos</b><small>{reports.length} relatório(s) programado(s)</small></div><button className="primary" onClick={processQueue} disabled={busy||!canEdit}>Executar fila agora</button></div>
   {loading?<Empty>A carregar agendamentos…</Empty>:reports.length?<div className="tablewrap"><table><thead><tr><th>Nome</th><th>Tipo</th><th>Frequência</th><th>Próxima execução</th><th>Estado</th></tr></thead><tbody>{reports.map(x=><tr key={x.id}><td>{x.name}</td><td>{x.report_key}</td><td>{x.frequency}</td><td>{dateTime(x.next_run_at)}</td><td>{x.is_active?'Activo':'Pausado'}</td></tr>)}</tbody></table></div>:<Empty>Sem relatórios programados.</Empty>}
  </div>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Regras e execuções</b><small>Fila auditável por evento e acção.</small></div><Activity/></div>
   {rules.length?<div className="tablewrap"><table><thead><tr><th>Regra</th><th>Evento</th><th>Acção</th><th>Estado</th><th>Controlo</th></tr></thead><tbody>{rules.map(x=><tr key={x.id}><td>{x.name}</td><td>{x.trigger_key}</td><td>{x.action_key}</td><td>{x.is_active?'Activa':'Desactivada'}</td><td><button className="secondary" onClick={()=>void toggleRule(x)} disabled={!canEdit}>{x.is_active?'Desactivar':'Activar'}</button> <button className="secondary" onClick={()=>void queueRule(x.trigger_key)} disabled={!canEdit||!x.is_active}>Enfileirar</button></td></tr>)}</tbody></table></div>:<Empty>Sem regras configuradas.</Empty>}
  </div>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Histórico de execução</b><small>{runs.length} execução(ões) recentes</small></div><Clock3/></div>
   {runs.length?<div className="tablewrap"><table><thead><tr><th>Data</th><th>Tipo</th><th>Estado</th><th>Resultado / erro</th><th>Ficheiro</th></tr></thead><tbody>{runs.map(x=><tr key={x.id}><td>{dateTime(x.created_at)}</td><td>{x.report_key||x.trigger_key}</td><td>{x.status}</td><td>{x.error_message||x.file_path||'Aguardando worker'}</td><td>{x.file_path&&x.status==='completed'?<button className="secondary" disabled={busy} onClick={()=>void downloadReport(x)}>Transferir CSV</button>:'—'}</td></tr>)}</tbody></table></div>:<Empty>Sem execuções registadas.</Empty>}
  </div>
  <div className="panel exp-panel"><p className="form-hint">Nota operacional: a aplicação já guarda os agendamentos e coloca execuções na fila. Para envio automático de PDF/email/SMS, é necessário activar um worker agendado e configurar SMTP ou o fornecedor de mensagens. Nenhum envio é simulado.</p></div>
 </div>;
}

export function AquaFleetMaintenanceWorkspace({org,role}:{org:Org;role:string}){
 const canEdit=['owner','admin','manager','technician'].includes(role);
 const [vehicles,V]=useState<any[]>([]),[records,R]=useState<any[]>([]),[loading,L]=useState(true),[busy,B]=useState(false),[error,E]=useState(''),[notice,N]=useState('');
 const [f,F]=useState<any>({vehicle_id:'',service_type:'preventive',description:'',service_date:new Date().toISOString().slice(0,10),odometer_km:'',next_service_date:'',cost:'0',notes:''});
 const load=useCallback(async()=>{if(!supabase)return;L(true);E('');const [a,b]=await Promise.all([
  supabase.from('fleet_vehicles').select('id,vehicle_code,registration_number,make,model,odometer_km,next_service_date,status').eq('org_id',org.id).order('registration_number'),
  supabase.from('fleet_maintenance_records').select('id,vehicle_id,service_type,description,service_date,odometer_km,next_service_date,cost,notes,fleet_vehicles(registration_number,vehicle_code)').eq('org_id',org.id).order('service_date',{ascending:false}).limit(100)
 ]);const err=a.error||b.error;if(err)E(err.message);V(a.data||[]);R(b.data||[]);if(a.data?.[0])F((x:any)=>x.vehicle_id?x:{...x,vehicle_id:a.data[0].id});L(false)},[org.id]);
 useEffect(()=>{void load()},[load]);
 const save=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;B(true);E('');N('');
  const {data:user}=await supabase.auth.getUser();
  const {error}=await supabase.from('fleet_maintenance_records').insert({org_id:org.id,vehicle_id:f.vehicle_id,service_type:f.service_type,description:f.description.trim(),service_date:f.service_date,odometer_km:nullableNumber(f.odometer_km),next_service_date:f.next_service_date||null,cost:Number(f.cost)||0,notes:f.notes.trim()||null,created_by:user.user?.id||null});
  if(error){B(false);E(error.message);return}
  const updates:any={};if(f.next_service_date)updates.next_service_date=f.next_service_date;if(f.odometer_km.trim())updates.odometer_km=Number(f.odometer_km);
  if(Object.keys(updates).length){const result=await supabase.from('fleet_vehicles').update(updates).eq('id',f.vehicle_id).eq('org_id',org.id);if(result.error)E('Registo criado, mas a viatura não foi actualizada: '+result.error.message)}
  B(false);N('Manutenção registada e histórico actualizado.');F((x:any)=>({...x,description:'',odometer_km:'',next_service_date:'',cost:'0',notes:''}));await load();
 };
 const due=vehicles.filter(x=>x.next_service_date&&new Date(x.next_service_date+'T23:59:59').getTime()<=Date.now()+30*86400000);
 return <div className="enterprise-page">
  <PageHead eyebrow="GESTÃO DE ACTIVOS MÓVEIS" title="Manutenção de frota" description="Regista serviços, quilometragem, despesas e próximas revisões das viaturas." icon={Truck} action={<button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button>}/>
  <ErrorBox value={error}/><Notice value={notice}/>
  <div className="exp-kpis"><div className="metric"><span>Viaturas registadas</span><b>{vehicles.length}</b></div><div className="metric"><span>Serviços registados</span><b>{records.length}</b></div><div className="metric"><span>Revisões até 30 dias</span><b>{due.length}</b></div><div className="metric"><span>Despesa registada</span><b>{money(records.reduce((sum,x)=>sum+Number(x.cost||0),0))}</b></div></div>
  {canEdit&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Registar manutenção</b><small>O odómetro e a próxima revisão actualizam a ficha da viatura.</small></div><Plus/></div>
   <form className="aqua-platform-form" onSubmit={save}><div className="formgrid">
    <label>Viatura<select required value={f.vehicle_id} onChange={e=>F((v:any)=>({...v,vehicle_id:e.target.value}))}><option value="">Seleccionar viatura…</option>{vehicles.map(x=><option key={x.id} value={x.id}>{x.registration_number} · {x.vehicle_code}</option>)}</select></label>
    <label>Tipo de serviço<select value={f.service_type} onChange={e=>F((v:any)=>({...v,service_type:e.target.value}))}>{[['preventive','Preventiva'],['repair','Reparação'],['inspection','Inspecção'],['tyres','Pneus'],['oil','Óleo'],['other','Outro']].map(([v,l])=><option key={v} value={v}>{l}</option>)}</select></label>
    <label>Descrição<input required value={f.description} onChange={e=>F((v:any)=>({...v,description:e.target.value}))}/></label>
    <label>Data do serviço<input type="date" required value={f.service_date} onChange={e=>F((v:any)=>({...v,service_date:e.target.value}))}/></label>
    <label>Quilometragem actual<input type="number" min="0" step="0.01" value={f.odometer_km} onChange={e=>F((v:any)=>({...v,odometer_km:e.target.value}))}/></label>
    <label>Próxima revisão<input type="date" min={f.service_date} value={f.next_service_date} onChange={e=>F((v:any)=>({...v,next_service_date:e.target.value}))}/></label>
    <label>Custo (MT)<input type="number" min="0" step="0.01" value={f.cost} onChange={e=>F((v:any)=>({...v,cost:e.target.value}))}/></label>
    <label>Notas<input value={f.notes} onChange={e=>F((v:any)=>({...v,notes:e.target.value}))}/></label>
   </div><div className="exp-form-actions"><button className="primary" disabled={busy||!vehicles.length}>Guardar manutenção</button></div>{!vehicles.length&&<p className="form-hint">Regista primeiro uma viatura no módulo Frota & Campo.</p>}</form>
  </div>}
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Próximas revisões</b><small>Viaturas com manutenção prevista nos próximos 30 dias ou em atraso.</small></div><AlertTriangle/></div>
   {due.length?<div className="tablewrap"><table><thead><tr><th>Matrícula</th><th>Viatura</th><th>Odómetro</th><th>Próxima revisão</th><th>Estado</th></tr></thead><tbody>{due.map(x=><tr key={x.id}><td>{x.registration_number}</td><td>{x.make} {x.model}</td><td>{Number(x.odometer_km||0).toLocaleString('pt-MZ')} km</td><td>{dateOnly(x.next_service_date)}</td><td><span className={'exp-pill '+(new Date(x.next_service_date+'T23:59:59').getTime()<Date.now()?'warn':'')}>{new Date(x.next_service_date+'T23:59:59').getTime()<Date.now()?'Em atraso':'Próxima'}</span></td></tr>)}</tbody></table></div>:<Empty>Não existem revisões previstas para os próximos 30 dias.</Empty>}
  </div>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Histórico de manutenção</b><small>{records.length} registo(s)</small></div><button className="secondary" onClick={()=>csvDownload('aquagest-manutencao-frota.csv',records.map(x=>({viatura:x.fleet_vehicles?.registration_number,tipo:x.service_type,descricao:x.description,data:x.service_date,quilometragem:x.odometer_km,custo:x.cost,proxima_revisao:x.next_service_date})))}><Download size={15}/> CSV</button></div>
   {loading?<Empty>A carregar histórico…</Empty>:records.length?<div className="tablewrap"><table><thead><tr><th>Viatura</th><th>Serviço</th><th>Descrição</th><th>Data</th><th>Km</th><th>Custo</th><th>Próxima revisão</th></tr></thead><tbody>{records.map(x=><tr key={x.id}><td>{x.fleet_vehicles?.registration_number||'—'}</td><td>{x.service_type}</td><td>{x.description}</td><td>{dateOnly(x.service_date)}</td><td>{x.odometer_km??'—'}</td><td>{money(x.cost)}</td><td>{dateOnly(x.next_service_date)}</td></tr>)}</tbody></table></div>:<Empty>Sem serviços de manutenção registados.</Empty>}
  </div>
 </div>;
}

export function AquaWaterBalanceWorkspace({org}:{org:Org}){
 const [rows,R]=useState<any[]>([]),[loading,L]=useState(true),[error,E]=useState('');
 const load=useCallback(async()=>{if(!supabase)return;L(true);E('');const since=new Date(Date.now()-30*86400000).toISOString().slice(0,10);const {data,error}=await supabase.from('v_water_balance_daily').select('day,produced_m3,consumption_m3,estimated_unbilled_m3,estimated_loss_pct').eq('org_id',org.id).gte('day',since).order('day',{ascending:false}).limit(60);if(error)E(error.message);R(data||[]);L(false)},[org.id]);
 useEffect(()=>{void load()},[load]);
 const totals=useMemo(()=>rows.reduce((a,x)=>({produced:a.produced+Number(x.produced_m3||0),consumption:a.consumption+Number(x.consumption_m3||0),unbilled:a.unbilled+Number(x.estimated_unbilled_m3||0)}),{produced:0,consumption:0,unbilled:0}),[rows]);
 const loss=totals.produced>0?Math.max(0,(totals.produced-totals.consumption)/totals.produced*100):null;
 return <div className="enterprise-page"><PageHead eyebrow="EFICIÊNCIA HÍDRICA" title="Balanço hídrico" description="Compara produção diária registada com leituras de consumo aprovadas. A diferença é indicativa e depende da cobertura dos contadores." icon={Droplets} action={<button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button>}/><ErrorBox value={error}/>
  <div className="exp-kpis"><div className="metric"><span>Produção registada</span><b>{totals.produced.toLocaleString('pt-MZ')} m³</b></div><div className="metric"><span>Consumo aprovado</span><b>{totals.consumption.toLocaleString('pt-MZ')} m³</b></div><div className="metric"><span>Diferença estimada</span><b>{totals.unbilled.toLocaleString('pt-MZ')} m³</b></div><div className="metric"><span>Perdas estimadas</span><b>{loss===null?'Sem dados':loss.toFixed(2)+'%'}</b></div></div>
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Histórico diário</b><small>Últimos 30 dias com registos de produção ou leituras aprovadas.</small></div><button className="secondary" onClick={()=>csvDownload('aquagest-balanco-hidrico.csv',rows)}><Download size={15}/> CSV</button></div>{loading?<Empty>A calcular balanço…</Empty>:rows.length?<div className="tablewrap"><table><thead><tr><th>Dia</th><th>Produção (m³)</th><th>Consumo (m³)</th><th>Diferença (m³)</th><th>Perda estimada</th></tr></thead><tbody>{rows.map(x=><tr key={x.day}><td>{dateOnly(x.day)}</td><td>{Number(x.produced_m3).toLocaleString('pt-MZ')}</td><td>{Number(x.consumption_m3).toLocaleString('pt-MZ')}</td><td>{Number(x.estimated_unbilled_m3).toLocaleString('pt-MZ')}</td><td>{x.estimated_loss_pct===null?'—':Number(x.estimated_loss_pct).toFixed(2)+'%'}</td></tr>)}</tbody></table></div>:<Empty>Não há dados suficientes. Regista produção e leituras aprovadas.</Empty>}</div>
 </div>;
}


export function AquaAssetInspectionsWorkspace({org,role}:{org:Org;role:string}){
 const canEdit=['owner','admin','manager','technician'].includes(role);
 const [assets,A]=useState<any[]>([]),[rows,R]=useState<any[]>([]),[orders,O]=useState<any[]>([]),[loading,L]=useState(true),[busy,B]=useState(false),[error,E]=useState(''),[notice,N]=useState('');
 const [f,F]=useState<any>({asset_id:'',inspection_type:'rotina',inspected_at:new Date().toISOString().slice(0,16),condition:'good',findings:'',corrective_work_order_id:''});
 const load=useCallback(async()=>{
  if(!supabase)return;L(true);E('');
  const [a,b,c]=await Promise.all([
   supabase.from('assets').select('id,name,asset_type,status,location_description').eq('org_id',org.id).order('name'),
   supabase.from('asset_inspections').select('id,asset_id,inspection_type,inspected_at,condition,findings,corrective_work_order_id,assets(name,asset_type),work_orders(code,title)').eq('org_id',org.id).order('inspected_at',{ascending:false}).limit(150),
   supabase.from('work_orders').select('id,code,title').eq('org_id',org.id).in('status',['open','assigned','in_progress']).order('created_at',{ascending:false}).limit(100)
  ]);
  const err=a.error||b.error||c.error;if(err)E(err.message);
  A(a.data||[]);R(b.data||[]);O(c.data||[]);
  if(a.data?.[0])F((v:any)=>v.asset_id?v:{...v,asset_id:a.data[0].id});
  L(false);
 },[org.id]);
 useEffect(()=>{void load()},[load]);
 const save=async(e:FormEvent)=>{e.preventDefault();if(!supabase)return;B(true);E('');N('');
  const {data:user}=await supabase.auth.getUser();
  const {error}=await supabase.from('asset_inspections').insert({
   org_id:org.id,asset_id:f.asset_id,inspection_type:f.inspection_type.trim(),
   inspected_at:new Date(f.inspected_at).toISOString(),condition:f.condition,
   findings:f.findings.trim()||null,corrective_work_order_id:f.corrective_work_order_id||null,
   inspected_by:user.user?.id||null
  });
  B(false);if(error){E(error.message);return}
  N('Inspecção registada no histórico do activo.');
  F((v:any)=>({...v,inspection_type:'rotina',condition:'good',findings:'',corrective_work_order_id:''}));
  await load();
 };
 const critical=rows.filter(x=>x.condition==='critical'||x.condition==='poor');
 return <div className="enterprise-page">
  <PageHead eyebrow="INTEGRIDADE DOS ACTIVOS" title="Inspecções de activos" description="Regista o estado dos equipamentos, os achados técnicos e a ordem correctiva associada." icon={ShieldCheck} action={<button className="secondary" onClick={load} disabled={loading}><RefreshCw size={15}/> Actualizar</button>}/>
  <ErrorBox value={error}/><Notice value={notice}/>
  <div className="exp-kpis"><div className="metric"><span>Activos registados</span><b>{assets.length}</b></div><div className="metric"><span>Inspecções registadas</span><b>{rows.length}</b></div><div className="metric"><span>Com atenção técnica</span><b>{critical.length}</b></div><div className="metric"><span>Ordens correctivas ligadas</span><b>{rows.filter(x=>x.corrective_work_order_id).length}</b></div></div>
  {canEdit&&<div className="panel exp-panel"><div className="exp-panel-head"><div><b>Nova inspecção</b><small>Regista apenas observações verificadas no local.</small></div><Plus/></div>
   <form className="aqua-platform-form" onSubmit={save}><div className="formgrid">
    <label>Activo<select required value={f.asset_id} onChange={e=>F((v:any)=>({...v,asset_id:e.target.value}))}><option value="">Seleccionar activo…</option>{assets.map(x=><option key={x.id} value={x.id}>{x.name} · {x.asset_type}</option>)}</select></label>
    <label>Tipo de inspecção<input required maxLength={100} value={f.inspection_type} onChange={e=>F((v:any)=>({...v,inspection_type:e.target.value}))}/></label>
    <label>Data e hora<input required type="datetime-local" value={f.inspected_at} onChange={e=>F((v:any)=>({...v,inspected_at:e.target.value}))}/></label>
    <label>Condição<select value={f.condition} onChange={e=>F((v:any)=>({...v,condition:e.target.value}))}><option value="good">Bom</option><option value="watch">A vigiar</option><option value="poor">Deficiente</option><option value="critical">Crítico</option></select></label>
    <label>Ordem correctiva (opcional)<select value={f.corrective_work_order_id} onChange={e=>F((v:any)=>({...v,corrective_work_order_id:e.target.value}))}><option value="">Sem ordem associada</option>{orders.map(x=><option key={x.id} value={x.id}>{x.code} · {x.title}</option>)}</select></label>
    <label>Constatações<textarea rows={3} maxLength={5000} value={f.findings} onChange={e=>F((v:any)=>({...v,findings:e.target.value}))}/></label>
   </div><div className="exp-form-actions"><button className="primary" disabled={busy||!assets.length}>Guardar inspecção</button></div>{!assets.length&&<p className="form-hint">Regista primeiro os activos no módulo Infraestrutura.</p>}</form>
  </div>}
  <div className="panel exp-panel"><div className="exp-panel-head"><div><b>Histórico de inspecções</b><small>{rows.length} registo(s), do mais recente para o mais antigo.</small></div><button className="secondary" onClick={()=>csvDownload('aquagest-inspeccoes-activos.csv',rows.map(x=>({activo:x.assets?.name,tipo:x.inspection_type,data:x.inspected_at,condicao:x.condition,constatacoes:x.findings,ordem:x.work_orders?.code})))}><Download size={15}/> CSV</button></div>
   {loading?<Empty>A carregar histórico…</Empty>:rows.length?<div className="tablewrap"><table><thead><tr><th>Activo</th><th>Tipo</th><th>Data</th><th>Condição</th><th>Constatações</th><th>Ordem correctiva</th></tr></thead><tbody>{rows.map(x=><tr key={x.id}><td><b>{x.assets?.name||'—'}</b><small>{x.assets?.asset_type||''}</small></td><td>{x.inspection_type}</td><td>{dateTime(x.inspected_at)}</td><td><span className={'exp-pill '+(x.condition==='critical'||x.condition==='poor'?'warn':x.condition==='good'?'good':'')}>{x.condition}</span></td><td>{x.findings||'—'}</td><td>{x.work_orders?.code||'—'}</td></tr>)}</tbody></table></div>:<Empty>Sem inspecções registadas.</Empty>}
  </div>
 </div>;
}
