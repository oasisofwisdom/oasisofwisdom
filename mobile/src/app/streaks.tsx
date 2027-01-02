import React from 'react';
import {useAppTheme} from '../components/appearance';
import {Screen,Title,Txt,C} from '../components/ui';
import {DailyEngagement} from '../components/daily-engagement';
export default function Streaks(){useAppTheme();return <Screen refreshable={false}><Title>My streaks</Title><Txt color={C.muted}>Build your daily rhythm.</Txt><DailyEngagement/></Screen>}
