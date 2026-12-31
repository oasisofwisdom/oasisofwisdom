import {useWindowDimensions} from 'react-native';

/** Use the current window, not the device model: foldables and split screen resize live. */
export function useResponsive(){
 const {width,height,fontScale}=useWindowDimensions();
 const compact=width<360 || (width<430 && fontScale>=1.25);
 const wide=width>=720 && fontScale<1.55;
 return {width,height,fontScale,compact,wide,padding:compact?12:wide?26:20,columns:wide?2:1};
}
