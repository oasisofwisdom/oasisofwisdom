import React,{createContext,useContext,useEffect,useState} from 'react';
import {useColorScheme} from 'react-native';
import AsyncStorage from '@react-native-async-storage/async-storage';
export type AppearancePreference='system'|'light'|'dark';
const dark={ink:'#F6F7F2',dark:'#426B48',deep:'#13251B',gold:'#DBB97C',accent:'#C8E7AC',cream:'#101512',paper:'#1A211C',muted:'#A6B3A8',line:'#303B32',light:'#26352A',red:'#FF9D94',onAccent:'#102016'};
const light={ink:'#18382B',dark:'#28563C',deep:'#214530',gold:'#8D6328',accent:'#306B46',cream:'#F6F3EB',paper:'#FFFFFF',muted:'#54665A',line:'#D9E2D7',light:'#E8F0E4',red:'#A62B2B',onAccent:'#FFFFFF'};
export const C={...dark};
const ThemeContext=createContext({preference:'dark' as AppearancePreference,resolved:'dark' as 'light'|'dark',setPreference:(_p:AppearancePreference)=>{}});
export function useAppTheme(){return useContext(ThemeContext)}
export function AppearanceProvider({children}:{children:React.ReactNode}){
 const system=useColorScheme(),[preference,update]=useState<AppearancePreference>('dark');
 useEffect(()=>{let live=true;void AsyncStorage.getItem('oasis-appearance-v1').then(v=>{if(live&&['system','light','dark'].includes(v||''))update(v as AppearancePreference)}).catch(()=>{});return()=>{live=false}},[]);
 const resolved=preference==='system'?(system==='light'?'light':'dark'):preference;
 Object.assign(C,resolved==='light'?light:dark);
 const setPreference=(p:AppearancePreference)=>{update(p);void AsyncStorage.setItem('oasis-appearance-v1',p).catch(()=>{})};
 return <ThemeContext.Provider value={{preference,resolved,setPreference}}>{children}</ThemeContext.Provider>
}
