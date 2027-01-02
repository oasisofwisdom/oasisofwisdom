import React from 'react';
import {useLocalSearchParams} from 'expo-router';
import {useAppTheme} from '../components/appearance';
import {Screen,Title} from '../components/ui';
import {DailyVerseDetail} from '../components/daily-verse';
export default function DailyVerseScreen(){useAppTheme();const p=useLocalSearchParams<{day?:string}>();return <Screen refreshable={false}><Title>Verse of the day</Title><DailyVerseDetail day={p.day}/></Screen>}
