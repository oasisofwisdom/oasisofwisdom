import {useWindowDimensions,Platform} from 'react-native';
import {useSafeAreaInsets} from 'react-native-safe-area-context';
// All sizes are derived from the live window, including partial fold and split-view.
export function responsiveLayout(width:number,height:number,fontScale:number){
 const compact=width<360 || (width<430 && fontScale>=1.25);
 const wide=width>=680 && fontScale<1.55;
 const padding=compact?12:width>=850?26:20;
 return {width,height,fontScale,compact,wide,padding,columns:wide?2:1,short:height<540,contentWidth:Math.max(0,width-2*padding)};
}
export function useResponsive(){
 const {width,height,fontScale}=useWindowDimensions();const insets=useAdaptiveInsets();
 return {...responsiveLayout(Math.max(0,width-insets.left-insets.right),height,fontScale),insets};
}

// Duo's status/camera rail reserves a large right inset even below the camera.
 // Move that clearance to the top; retain a modest edge margin and the bottom gesture inset.
 export function adaptiveInsets(platform:string,insets:{top:number;right:number;bottom:number;left:number},height:number){
  const rail=platform==='ios'&&insets.right>=54&&insets.right>=insets.left+32;
  return rail?{...insets,right:Math.min(insets.right,16),top:Math.max(insets.top,Math.min(140,Math.max(95,height*.20))),rail:true,railRight:insets.right}:{...insets,rail:false,railRight:insets.right};
 }
 export function useAdaptiveInsets(){const insets=useSafeAreaInsets(),{height}=useWindowDimensions();return adaptiveInsets(Platform.OS,insets,height)}
