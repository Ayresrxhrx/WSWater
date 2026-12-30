import {Component,useEffect,useState} from 'react';
import type {ErrorInfo,ReactNode} from 'react';
import {AlertTriangle,Cloud,CloudOff,RefreshCw} from 'lucide-react';

type BoundaryState={failed:boolean;message:string};
export class AppErrorBoundary extends Component<{children:ReactNode},{failed:boolean;message:string}>{
 state:BoundaryState={failed:false,message:''};
 static getDerivedStateFromError(error:unknown):BoundaryState{return{failed:true,message:error instanceof Error?error.message:'Ocorreu um erro inesperado.'}}
 componentDidCatch(error:Error,info:ErrorInfo){console.error('AquaGest UI error',error,info.componentStack)}
 render(){if(this.state.failed)return <main className="ag-crash"><div className="ag-crash-card"><span><AlertTriangle size={22}/></span><small>AQUAGEST · RECUPERAÇÃO</small><h1>Não foi possível apresentar esta página.</h1><p>Ocorreu um erro inesperado na interface. Os dados já guardados no servidor não são apagados por este erro.</p><details><summary>Detalhes técnicos</summary><code>{this.state.message}</code></details><button className="primary" onClick={()=>window.location.reload()}><RefreshCw size={15}/> Recarregar aplicação</button></div></main>;return this.props.children}
}

export function NetworkStatus(){const [online,setOnline]=useState(()=>navigator.onLine);useEffect(()=>{const on=()=>setOnline(true),off=()=>setOnline(false);window.addEventListener('online',on);window.addEventListener('offline',off);return()=>{window.removeEventListener('online',on);window.removeEventListener('offline',off)}},[]);return online?null:<div className="ag-network" role="status"><CloudOff size={16}/><span><b>Sem ligação à internet</b> — os dados online podem não actualizar. As leituras offline continuam disponíveis.</span></div>}
