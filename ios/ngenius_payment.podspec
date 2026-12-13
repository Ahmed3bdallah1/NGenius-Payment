#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint ngenius_payment.podspec` to validate before publishing.
#
Pod::Spec.new do |s|
  s.name             = 'ngenius_payment'
  s.version          = '0.1.0'
  s.summary          = 'N-Genius native card payments for Flutter.'
  s.description      = <<-DESC
N-Genius (Network International) native Android/iOS payment plugin.
                       DESC
  s.homepage         = 'https://github.com/magic-clean/ngenius_payment'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Magic Clean' => 'dev@magicclean.app' }
  s.source           = { :path => '.' }
  s.source_files = 'Classes/**/*'
  s.dependency 'Flutter'
  s.dependency 'NISdk'
  s.frameworks = 'PassKit'
  s.platform = :ios, '15.0'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
