import React from 'react';
import {Stack} from 'expo-router';
import {StatusBar} from 'expo-status-bar';
import {SafeAreaProvider} from 'react-native-safe-area-context';
import {OasisProvider} from '../lib/state';
import {C} from '../components/ui';
export default function Root(){return <SafeAreaProvider><OasisProvider><StatusBar style="dark"/><Stack screenOptions={{headerTintColor:C.ink,headerStyle:{backgroundColor:C.cream},headerShadowVisible:false,contentStyle:{backgroundColor:C.cream}}}><Stack.Screen name="(tabs)" options={{headerShown:false}}/><Stack.Screen name="inbox" options={{title:'Notifications'}}/><Stack.Screen name="video" options={{title:'Watch'}}/><Stack.Screen name="reader" options={{title:'Devotional'}}/><Stack.Screen name="downloads" options={{title:'My downloads'}}/><Stack.Screen name="checkin" options={{title:'Attendance'}}/></Stack></OasisProvider></SafeAreaProvider>}
