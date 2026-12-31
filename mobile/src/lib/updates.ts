import {Platform} from 'react-native';
import {requireOptionalNativeModule} from 'expo';
import {Directory,File,Paths} from 'expo-file-system';
import {fetch as expoFetch} from 'expo/fetch';
const releaseBase='https://github.com/oasisofwisdom/oasisofwisdom/releases/';
type NativeUpdate={information:()=>Promise<{versionCode:number;version:string;signerSha256:string}>;install:(uri:string,hash:string,code:number)=>Promise<'permission'|'installer'>};
const native=Platform.OS==='android'?requireOptionalNativeModule<NativeUpdate>('OasisUpdate'):null;
export type Update={version:string;versionCode:number;minimumVersionCode:number;notes:string[];url:string;sha256:string;signerSha256:string;size:number;mandatory:boolean};
export async function checkUpdate():Promise<Update|null>{
 if(!native)return null;const installed=await native.information();const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),12000);
 try{const r=await expoFetch(releaseBase+'latest/download/update.json',{signal:controller.signal,headers:{Accept:'application/json'}});if(r.status===404)return null;if(!r.ok)throw Error('The update server is temporarily unavailable.');const x=await r.json() as Update;
 if(!x||!Number.isInteger(x.versionCode)||x.versionCode<=installed.versionCode)return null;
 if(!/^\d+\.\d+\.\d+$/.test(x.version)||!Number.isInteger(x.minimumVersionCode)||!/^https:\/\/github\.com\/oasisofwisdom\/oasisofwisdom\/releases\/download\/my-oasis-v\d+\.\d+\.\d+\/My-Oasis\.apk$/.test(x.url)||!/^[0-9a-f]{64}$/i.test(x.sha256)||!/^[0-9a-f]{64}$/i.test(x.signerSha256)||!Number.isInteger(x.size)||x.size<1000000||x.size>100*1024*1024)throw Error('The release is not valid.');
 // Do not require or offer an update that cannot replace this installed signing identity.
 if(installed.signerSha256.toLowerCase()!==x.signerSha256.toLowerCase())return null;
 return {...x,notes:Array.isArray(x.notes)?x.notes.slice(0,10).map(n=>String(n).slice(0,300)):[],mandatory:installed.versionCode<x.minimumVersionCode};
 }finally{clearTimeout(timer)}
}
export async function downloadUpdate(update:Update){if(!native)throw Error('Android updates are available on the installed app.');const directory=new Directory(Paths.cache,'oasis-updates');if(!directory.exists)directory.create({idempotent:true,intermediates:true});const f=new File(directory,'my-oasis-'+update.versionCode+'.apk');if(!f.exists||f.size!==update.size){if(f.exists)f.delete();try{await File.downloadFileAsync(update.url,f,{idempotent:true});if(f.size!==update.size)throw Error('The update download is incomplete.')}catch(e){if(f.exists)f.delete();throw e}}
 try{return await native.install(f.uri,update.sha256,update.versionCode)}catch(e){if(f.exists)f.delete();throw e}
}
