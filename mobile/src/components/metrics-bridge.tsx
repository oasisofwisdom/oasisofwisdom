import React,{useEffect} from 'react';
import {usePathname} from 'expo-router';
import {useOasis} from '../lib/state';
import {appMetric,setMetricConsent} from '../lib/metrics';
export function MetricsBridge(){const a=useOasis(),path=usePathname();useEffect(()=>{setMetricConsent(a.analytics);if(a.analytics)appMetric('launch')},[a.analytics]);useEffect(()=>{if(a.analytics){const page:Record<string,string>={'/':'home','/media':'media','/word':'grow','/events':'events','/profile':'profile','/search':'search','/notes':'notes','/bible':'bible'};if(page[path])appMetric(page[path])}},[path,a.analytics]);return null}
export class AppErrorBoundary extends React.Component<{children:React.ReactNode},{failed:boolean}>{state={failed:false};static getDerivedStateFromError(){return {failed:true}}componentDidCatch(){appMetric('js_error')}render(){if(this.state.failed)return <Fallback retry={()=>this.setState({failed:false})}/>;return this.props.children}}
import {View,Text,Pressable} from 'react-native';
function Fallback({retry}:{retry:()=>void}){return <View style={{flex:1,padding:25,justifyContent:'center',backgroundColor:'#16332D',gap:16}}><Text style={{color:'#fff',fontSize:25,fontWeight:'700'}}>My Oasis needs to restart this screen.</Text><Pressable onPress={retry} style={{padding:15,backgroundColor:'#D8BA80',borderRadius:12}}><Text style={{fontWeight:'700'}}>Try again</Text></Pressable></View>}
