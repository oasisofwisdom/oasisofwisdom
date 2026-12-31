import React from 'react';
import {Platform} from 'react-native';
import {requireOptionalNativeModule} from 'expo';
import NativePDFReader,{type PDFNativeModule} from '../components/pdf-native-reader';
import PDFWebReader from '../components/pdf-web-reader';
const renderer=(Platform.OS==='android'||Platform.OS==='ios')?requireOptionalNativeModule<PDFNativeModule>('OasisPdf'):null;
export default function PDFReader(){return renderer?<NativePDFReader renderer={renderer}/>:<PDFWebReader/>}
