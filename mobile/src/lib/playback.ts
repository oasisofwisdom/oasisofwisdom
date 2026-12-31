import AsyncStorage from '@react-native-async-storage/async-storage';
export const positionKey=(scope:string,id:string)=>'oasis-audio-position-v1:'+encodeURIComponent(scope)+':'+encodeURIComponent(id);
export function resumePosition(seconds:number,duration:number,completed=false){return completed||!Number.isFinite(seconds)||seconds<1||duration>0&&seconds>=Math.max(1,duration-.75)?0:Math.floor(seconds)}
export async function retrievePosition(key:string){try{const n=Number(await AsyncStorage.getItem(key));return Number.isFinite(n)&&n>=0?n:0}catch{return 0}}
export async function storePosition(key:string,seconds:number){try{await AsyncStorage.setItem(key,String(seconds))}catch{/* no network or account data involved */}}
