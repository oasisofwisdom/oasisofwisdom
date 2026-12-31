import {useCallback,useEffect,useRef,type ComponentRef} from 'react';
import {findNodeHandle,Keyboard,ScrollView,TextInput} from 'react-native';

// Scroll the actual focused note, not the whole media player. Recheck after the keyboard
// animates/resizes the viewport, since Android and iOS report it at different times.
export function useNoteScroll(){
 const scroll=useRef<ComponentRef<typeof ScrollView>>(null),field=useRef<ComponentRef<typeof TextInput>|null>(null),timer=useRef<ReturnType<typeof setTimeout>|undefined>(undefined);
 const reveal=useCallback(()=>{const input=field.current;if(!input?.isFocused())return;const handle=findNodeHandle(input);if(handle!=null)scroll.current?.scrollResponderScrollNativeHandleToKeyboard(handle,18,true)},[]);
 const schedule=useCallback(()=>{clearTimeout(timer.current);timer.current=setTimeout(reveal,180)},[reveal]);
 const focus=useCallback((input:ComponentRef<typeof TextInput>|null)=>{field.current=input;schedule()},[schedule]);
 useEffect(()=>{const show=Keyboard.addListener('keyboardDidShow',schedule);return()=>{show.remove();clearTimeout(timer.current)}},[schedule]);
 return {scroll,focus,schedule};
}
