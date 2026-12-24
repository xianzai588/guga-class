# 立绘小咕嘎的运行库。静态库包在独立的动态框架里，主程序去符号时不会丢掉 Dart 要查找的函数。
# 版本、编译和更新方法见 docs/live2d.md。
Pod::Spec.new do |s|
  s.name = 'p2l_runtime'
  s.version = '1.7.0'
  s.summary = 'Prebuilt p2l-runtime for the Live2D companion.'
  s.homepage = 'https://github.com/tsunehimatoi/p2l-runtime'
  s.license = { :type => 'MIT', :file => 'LICENSE' }
  s.author = 'tsunehimatoi'
  s.source = { :path => '.' }
  s.platform = :ios, '13.0'
  s.source_files = 'Classes/*.c'
  s.resources = 'PrivacyInfo.xcprivacy'
  s.preserve_paths = 'lib/**/*', 'exports.txt'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'OTHER_LDFLAGS' => '$(inherited) -force_load "$(PODS_TARGET_SRCROOT)/lib/$(PLATFORM_NAME)/libp2l_runtime.a"',
    'EXPORTED_SYMBOLS_FILE' => '$(PODS_TARGET_SRCROOT)/exports.txt',
  }
end
