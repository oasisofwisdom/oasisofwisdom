Pod::Spec.new do |s|
  s.name = 'OasisPdf'
  s.version = '1.0.0'
  s.summary = 'Local PDF page rendering for My Oasis'
  s.description = 'Renders app-owned PDFs to bounded page images using Apple Core Graphics.'
  s.license = { :type => 'MIT' }
  s.author = 'Oasis of Wisdom Bible Church'
  s.homepage = 'https://www.oowbc.com.ng'
  s.source = { :git => 'https://github.com/oasisofwisdom/oasisofwisdom.git' }
  s.platform = :ios, '16.4'
  s.swift_version = '5.9'
  s.static_framework = true
  s.dependency 'ExpoModulesCore'
  s.frameworks = 'UIKit', 'CoreGraphics', 'CryptoKit'
  s.source_files = '**/*.swift'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
