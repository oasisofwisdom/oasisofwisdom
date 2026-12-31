import {useCallback,useEffect,useRef,useState} from 'react';
import AsyncStorage from '@react-native-async-storage/async-storage';
type Keys=Record<string,boolean>;
const read=async(scope:string):Promise<Keys>=>{try{return JSON.parse(await AsyncStorage.getItem('oasis-played-v1:'+scope)||'{}')}catch{return {}}};
export function usePlayed(scope:string){
 const [history,setHistory]=useState<{scope:string;keys:Keys}>({scope:'',keys:{}}),queue=useRef(Promise.resolve()),current=useRef(scope);
 useEffect(()=>{current.current=scope;let active=true;queue.current=queue.current.catch(()=>{}).then(async()=>{const keys=await read(scope);if(active)setHistory({scope,keys})});return()=>{active=false}},[scope]);
 const markPlayed=useCallback((kind:'audio'|'video',id:string)=>{if(!id)return;const key=kind+':'+id;queue.current=queue.current.catch(()=>{}).then(async()=>{const keys=await read(scope);if(!keys[key]){keys[key]=true;await AsyncStorage.setItem('oasis-played-v1:'+scope,JSON.stringify(keys))}if(current.current===scope)setHistory({scope,keys})})},[scope]);
 return {played:history.scope===scope?history.keys:{},markPlayed};
}
