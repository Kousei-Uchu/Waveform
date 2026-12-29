# Uncomment the next line to define a global platform for your project
# platform :ios, '9.0'

source 'https://github.com/CocoaPods/Specs.git'

target 'Waveform-iOS' do
  # Comment the next line if you don't want to use dynamic frameworks
  use_frameworks!

  # Pods for Waveform-iOS

  platform :ios, '18.0'
  pod 'MobileVLCKit', '~>3.3.0'
end

target 'Waveform-macOS' do
  # Comment the next line if you don't want to use dynamic frameworks
  use_frameworks!

  # Pods for Waveform-macOS
  
  platform :macos, '14.0'
  pod 'VLCKit', '~>3.3.0'

end

target 'WaveformWidgets' do
  # Comment the next line if you don't want to use dynamic frameworks
  use_frameworks!

  # Pods for WaveformWidgets
  platform :ios, '18.0'

end

post_install do |installer|
  # The VLC pods declare minimums older than current Xcode can build.
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'
      config.build_settings['MACOSX_DEPLOYMENT_TARGET'] = '14.0'
    end
  end

  vlc_header = File.join(
    installer.sandbox.root,
    'VLCKit/VLCKit.framework/Headers/VLCMediaThumbnailer.h'
  )

  if File.exist?(vlc_header)
    contents = File.read(vlc_header)

    old = <<~HEADER
      #import <Foundation/Foundation.h>
      #if TARGET_OS_IPHONE
      # import <CoreGraphics/CoreGraphics.h>
      #endif
    HEADER

    new = <<~HEADER
      #import <Foundation/Foundation.h>
      #import <CoreGraphics/CoreGraphics.h>
    HEADER

    unless contents.include?(new)
      contents = contents.sub(old, new)
      File.write(vlc_header, contents)
    end
  end
end
