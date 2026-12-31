import {Platform} from 'react-native';
import {rpc} from './api';
const version='1.9.3';
let enabled=false;
const recent=new Map<string,number>();
export function setMetricConsent(value:boolean){enabled=value}
export function appMetric(event:string){if(!enabled)return;const now=Date.now();if(now-(recent.get(event)||0)<8000)return;recent.set(event,now);void rpc('oasis_app_metrics',{action:'record',payload:{client:Platform.OS==='android'?'android':Platform.OS==='ios'?'ios':'pwa',version,event}}).catch(()=>{})}
