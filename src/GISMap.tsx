import {useEffect,useRef,useState} from 'react';
import maplibregl from 'maplibre-gl';
import {Map,Layers,LocateFixed,Route,Navigation,RefreshCw} from 'lucide-react';
import {supabase} from './lib/supabase';

type Org={id:string};
type Point={id:string;name:string;kind:string;lat:number;lng:number};
type CustomerPoint={id:string;name:string;code:string;lat:number;lng:number};
type ZoneFeature={id:string;name:string;code:string;geometry:any};
type RouteResult={distance:number;duration:number;geometry:{coordinates:number[][]}};
const safe=(value:unknown)=>String(value??'').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]!));
const validPoint=(lat:number,lng:number)=>Number.isFinite(lat)&&Number.isFinite(lng)&&lat>=-90&&lat<=90&&lng>=-180&&lng<=180;

export default function GISMap({org}:{org:Org}){
 const node=useRef<HTMLDivElement>(null),mapRef=useRef<maplibregl.Map|null>(null);
 const [points,setPoints]=useState<Point[]>([]),[customers,setCustomers]=useState<CustomerPoint[]>([]),[zones,setZones]=useState<ZoneFeature[]>([]),[networkSegments,setNetworkSegments]=useState<any[]>([]);
 const [layers,setLayers]=useState({customers:true,assets:true,zones:true,network:true}),[loading,setLoading]=useState(true),[dataError,setDataError]=useState('');
 const [from,setFrom]=useState(''),[to,setTo]=useState(''),[route,setRoute]=useState<{distance:number;duration:number}|null>(null),[routeBusy,setRouteBusy]=useState(false),[routeError,setRouteError]=useState('');
 const load=async()=>{
  setLoading(true);setDataError('');
  const [c,a,z,n,s]=await Promise.all([
   supabase!.from('customers').select('id,full_name,customer_code,latitude,longitude').eq('org_id',org.id).not('latitude','is',null).not('longitude','is',null),
   supabase!.from('assets').select('id,name,asset_type,latitude,longitude').eq('org_id',org.id).not('latitude','is',null).not('longitude','is',null),
   supabase!.from('supply_zones').select('id,name,zone_code,geometry,status').eq('org_id',org.id).eq('status','active'),
   supabase!.from('network_nodes').select('id,name,node_code,node_type,latitude,longitude,status').eq('org_id',org.id).not('latitude','is',null).not('longitude','is',null),
   supabase!.from('network_segments').select('id,name,segment_code,segment_type,geometry,status').eq('org_id',org.id).not('geometry','is',null)
  ]);
  if(c.error||a.error||z.error||n.error||s.error){setDataError(c.error?.message||a.error?.message||z.error?.message||n.error?.message||s.error?.message||'Não foi possível carregar os elementos GIS.');setLoading(false);return}
  const cs=(c.data||[]).map(x=>({id:x.id,name:x.full_name||'Cliente sem nome',code:x.customer_code||'',lat:Number(x.latitude),lng:Number(x.longitude)})).filter(x=>validPoint(x.lat,x.lng));
  const assets=(a.data||[]).map(x=>({id:x.id,name:x.name||'Activo sem nome',kind:x.asset_type||'asset',lat:Number(x.latitude),lng:Number(x.longitude)})).filter(x=>validPoint(x.lat,x.lng));
  const zs=(z.data||[]).map(x=>({id:x.id,name:x.name||'Zona sem nome',code:x.zone_code||'',geometry:x.geometry})).filter(x=>x.geometry&&['Feature','FeatureCollection','Polygon','MultiPolygon'].includes(x.geometry.type));const ns=(n.data||[]).map(x=>({id:x.id,name:x.name||'Nó de rede',kind:'node',lat:Number(x.latitude),lng:Number(x.longitude)})).filter(x=>validPoint(x.lat,x.lng));const ss=(s.data||[]).filter(x=>x.geometry&&['Feature','FeatureCollection','LineString','MultiLineString'].includes(x.geometry.type)).map(x=>({id:x.id,name:x.name||x.segment_code||'Segmento de rede',geometry:x.geometry}));setCustomers(cs);setZones(zs);setNetworkSegments(ss);setPoints([...cs.map(x=>({id:x.id,name:x.name,kind:'customer',lat:x.lat,lng:x.lng})),...assets,...ns]);setLoading(false);
 };
 useEffect(()=>{void load()},[org.id]);
 useEffect(()=>{
  if(!node.current||mapRef.current)return;
  const map=new maplibregl.Map({container:node.current,style:'https://basemaps.cartocdn.com/gl/positron-gl-style/style.json',center:[35.5,-18.5],zoom:5});
  map.addControl(new maplibregl.NavigationControl(),'top-right');map.addControl(new maplibregl.ScaleControl({unit:'metric'}),'bottom-left');
  map.on('error',event=>{if(event.error)console.warn('AquaGest GIS map error',event.error)});
  mapRef.current=map;
  return()=>{map.remove();mapRef.current=null};
 },[]);
 useEffect(()=>{
  const map=mapRef.current;if(!map)return;
  const draw=()=>{
   map.getContainer().querySelectorAll('.maplibregl-marker').forEach(marker=>marker.remove());
   const visible=points.filter(p=>p.kind==='customer'?layers.customers:p.kind==='node'?layers.network:layers.assets);
   visible.forEach(p=>{const color=p.kind==='customer'?'#1595ae':p.kind==='node'?'#6b58b8':'#d18a3d';new maplibregl.Marker({color}).setLngLat([p.lng,p.lat]).setPopup(new maplibregl.Popup({offset:24}).setHTML('<strong>'+safe(p.name)+'</strong><br/><small>'+safe(p.kind)+'</small>')).addTo(map)});
   const zoneFeatures:any[]=[];if(layers.zones)zones.forEach(z=>{const g=z.geometry?.type==='FeatureCollection'?z.geometry:z.geometry?.type==='Feature'?{type:'FeatureCollection',features:[z.geometry]}:{type:'FeatureCollection',features:[{type:'Feature',properties:{name:z.name,code:z.code},geometry:z.geometry}]};if(g.features)zoneFeatures.push(...g.features.map((f:any)=>({...f,properties:{...(f.properties||{}),name:z.name,code:z.code}})))});
   const segmentFeatures:any[]=[];if(layers.network)networkSegments.forEach(s=>{const g=s.geometry?.type==='FeatureCollection'?s.geometry:s.geometry?.type==='Feature'?{type:'FeatureCollection',features:[s.geometry]}:{type:'FeatureCollection',features:[{type:'Feature',properties:{},geometry:s.geometry}]};if(g.features)segmentFeatures.push(...g.features.map((f:any)=>({...f,properties:{...(f.properties||{}),name:s.name}})))});const segmentCollection={type:'FeatureCollection',features:segmentFeatures};if(map.getSource('network-segments'))(map.getSource('network-segments') as maplibregl.GeoJSONSource).setData(segmentCollection as any);else{map.addSource('network-segments',{type:'geojson',data:segmentCollection as any});map.addLayer({id:'network-segments-line',type:'line',source:'network-segments',paint:{'line-color':'#d18a3d','line-width':3.5,'line-opacity':.9}})}
   const collection={type:'FeatureCollection',features:zoneFeatures};if(map.getSource('supply-zones'))(map.getSource('supply-zones') as maplibregl.GeoJSONSource).setData(collection as any);else{map.addSource('supply-zones',{type:'geojson',data:collection as any});map.addLayer({id:'supply-zones-fill',type:'fill',source:'supply-zones',paint:{'fill-color':'#0c91a5','fill-opacity':.17}});map.addLayer({id:'supply-zones-outline',type:'line',source:'supply-zones',paint:{'line-color':'#087f9b','line-width':2.5}})}
   if(visible.length||zoneFeatures.length||segmentFeatures.length){const bounds=new maplibregl.LngLatBounds();visible.forEach(p=>bounds.extend([p.lng,p.lat]));[...zoneFeatures,...segmentFeatures].forEach((f:any)=>{const walk=(v:any)=>{if(Array.isArray(v)&&typeof v[0]==='number'&&typeof v[1]==='number')bounds.extend([v[0],v[1]]);else if(Array.isArray(v))v.forEach(walk)};walk(f.geometry?.coordinates)});map.fitBounds(bounds,{padding:70,maxZoom:14,duration:500})}
  };
  if(map.isStyleLoaded())draw();else map.once('load',draw);
  return()=>{map.off('load',draw)};
 },[points,layers,zones,networkSegments]);
 useEffect(()=>{
  const map=mapRef.current;if(!map||!from||!to||from===to)return;
  const a=customers.find(x=>x.id===from),b=customers.find(x=>x.id===to);if(!a||!b)return;
  let active=true;const controller=new AbortController();const timeout=window.setTimeout(()=>controller.abort(),15000);
  setRouteBusy(true);setRouteError('');setRoute(null);
  void fetch('https://router.project-osrm.org/route/v1/driving/'+a.lng+','+a.lat+';'+b.lng+','+b.lat+'?overview=full&geometries=geojson&steps=true',{signal:controller.signal})
   .then(response=>{if(!response.ok)throw new Error('Serviço de rotas indisponível (HTTP '+response.status+').');return response.json()})
   .then(data=>{if(!active)return;const r=data.routes?.[0] as RouteResult|undefined;if(!r||!Array.isArray(r.geometry?.coordinates)||!r.geometry.coordinates.length)throw new Error('Não foi encontrada uma rota rodoviária entre os pontos.');
    const draw=()=>{const geo={type:'Feature',properties:{},geometry:r.geometry};if(map.getSource('customer-route'))(map.getSource('customer-route') as maplibregl.GeoJSONSource).setData(geo as any);else{map.addSource('customer-route',{type:'geojson',data:geo as any});map.addLayer({id:'customer-route-line',type:'line',source:'customer-route',paint:{'line-color':'#087f9b','line-width':5,'line-opacity':.9}})};const bounds=new maplibregl.LngLatBounds();r.geometry.coordinates.forEach(p=>bounds.extend([p[0],p[1]]));map.fitBounds(bounds,{padding:80,duration:650})};
    if(map.isStyleLoaded())draw();else map.once('load',draw);setRoute({distance:r.distance,duration:r.duration});
   })
   .catch(error=>{if(active)setRouteError(error?.name==='AbortError'?'O serviço de rotas demorou demasiado. Tenta novamente.':error?.message||'Falha ao calcular o percurso.')})
   .finally(()=>{window.clearTimeout(timeout);if(active)setRouteBusy(false)});
  return()=>{active=false;controller.abort();window.clearTimeout(timeout)};
 },[from,to,customers]);
 const clearRoute=()=>{const map=mapRef.current;if(map?.getLayer('customer-route-line'))map.removeLayer('customer-route-line');if(map?.getSource('customer-route'))map.removeSource('customer-route');setFrom('');setTo('');setRoute(null);setRouteError('')};
 return <><div className="heading"><div><small>SISTEMA DE INFORMAÇÃO GEOGRÁFICA</small><h1>Mapa da rede</h1><p>Clientes, infraestruturas e planeamento de trajectos rodoviários.</p></div><div className="map-count"><Map size={16}/>{points.length} pontos válidos</div></div>
 <div className="gis-controls"><button className={layers.customers?'layer-on':''} onClick={()=>setLayers(v=>({...v,customers:!v.customers}))}><i className="dot customer-dot"/> Clientes ({customers.length})</button><button className={layers.assets?'layer-on':''} onClick={()=>setLayers(v=>({...v,assets:!v.assets}))}><i className="dot asset-dot"/> Infraestruturas ({points.length-customers.length})</button><button className={layers.zones?'layer-on':''} onClick={()=>setLayers(v=>({...v,zones:!v.zones}))}><i className="dot zone-dot"/> Zonas ({zones.length})</button><button className={layers.network?'layer-on':''} onClick={()=>setLayers(v=>({...v,network:!v.network}))}><i className="dot network-dot"/> Rede ({points.filter(p=>p.kind==='node').length+networkSegments.length})</button><span>{loading?'A carregar dados…':dataError?'Falha no carregamento':'Dados sincronizados'}</span><button className="locate" onClick={()=>mapRef.current?.flyTo({center:[35.5,-18.5],zoom:6})}><LocateFixed size={15}/> Visão geral</button><button onClick={()=>void load()} disabled={loading}><RefreshCw size={14}/> Actualizar</button></div>
 {dataError&&<div className="error" role="alert">{dataError}</div>}
 <div className="route-planner"><div className="route-planner-title"><Route size={18}/><div><b>Planeador de trajecto</b><small>Calcula o percurso rodoviário entre dois clientes georreferenciados.</small></div></div><div className="route-fields"><label>Origem<select value={from} onChange={e=>setFrom(e.target.value)}><option value="">Seleccionar cliente de origem</option>{customers.map(c=><option key={c.id} value={c.id}>{c.name} · {c.code}</option>)}</select></label><Navigation size={16}/><label>Destino<select value={to} onChange={e=>setTo(e.target.value)}><option value="">Seleccionar cliente de destino</option>{customers.filter(c=>c.id!==from).map(c=><option key={c.id} value={c.id}>{c.name} · {c.code}</option>)}</select></label><button className="secondary" onClick={clearRoute}>Limpar</button></div>{routeBusy&&<small className="route-info">A calcular percurso rodoviário…</small>}{route&&<div className="route-result"><b>{(route.distance/1000).toFixed(2)} km</b><span>Distância estimada</span><b>{Math.round(route.duration/60)} min</b><span>Tempo estimado</span></div>}{routeError&&<div className="error" role="alert">{routeError}</div>}</div>
 <div className="gis-canvas" ref={node}/><p className="map-foot"><Layers size={14}/> Mapa base CARTO / OpenStreetMap. O trajecto é estimado pelo serviço OSRM e pode variar com trânsito, obras e condições locais.</p></>;
}
