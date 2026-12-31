# shellcheck shell=bash
# Nixpkgs has already removed the startup objects and the libraries
# that conflict with its packages. Drop the remaining archives, the
# compiled Core Image shaders and the two WebKit plug-in executables.
test -f SDKSettings.json
rm usr/lib/*.a usr/lib/swift/*.a System/iOSSupport/usr/lib/swift/*.a \
    System/Library/Frameworks/CoreImage.framework/CoreImage.metallib \
    System/Library/Frameworks/CoreImage.framework/Versions/A/CoreImage.metallib \
    System/Library/PrivateFrameworks/EmailCore.framework/Versions/A/PlugIns/EmailCore.wkbundle/Contents/MacOS/EmailCore \
    System/Cryptexes/OS/System/iOSSupport/System/Library/Frameworks/SafariServices.framework/PlugIns/SafariServices.wkbundle/Contents/MacOS/SafariServices
