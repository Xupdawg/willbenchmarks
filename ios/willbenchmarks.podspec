Pod::Spec.new do |s|
  s.name = 'willbenchmarks'
  s.version = '0.1.0'
  s.summary = 'Opt-in local performance profiling for Will.'
  s.description = 'iOS process footprint, CPU time, thermal state and foreground lifecycle checkpoints.'
  s.homepage = 'https://github.com/Xupdawg/willbenchmarks'
  s.license = { :type => 'Proprietary' }
  s.author = { 'Will' => 'https://github.com/Xupdawg' }
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*.{h,m,c}'
  s.public_header_files = 'Classes/WillbenchmarksPlugin.h'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.requires_arc = true
  s.resource_bundles = { 'willbenchmarks_privacy' => ['PrivacyInfo.xcprivacy'] }
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
