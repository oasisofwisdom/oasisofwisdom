import {SITE} from './config';
export type DeepKind='audio'|'video'|'devotional'|'bible'|'event'|'pdf';
export function appLink(kind:DeepKind,params:Record<string,string|number>){const q=new URLSearchParams({kind});Object.entries(params).forEach(([k,v])=>q.set(k,String(v)));return SITE+'/app/open?'+q.toString()}
