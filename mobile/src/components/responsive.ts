import {useWindowDimensions} from 'react-native';
// All sizes are derived from the live window, including partial fold and split-view.
export function responsiveLayout(width:number,height:number,fontScale:number){
 const compact=width<360 || (width<430 && fontScale>=1.25);
 const wide=width>=680 && fontScale<1.55;
 const padding=compact?12:width>=850?26:20;
 return {width,height,fontScale,compact,wide,padding,columns:wide?2:1,short:height<540,contentWidth:Math.max(0,width-2*padding)};
}
export function useResponsive(){
 const {width,height,fontScale}=useWindowDimensions();
 return responsiveLayout(width,height,fontScale);
}
