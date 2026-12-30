# shellcheck shell=bash
# Nixpkgs has already removed the startup objects and the libraries
# that conflict with its packages. Drop the remaining static archives
# and the two WebKit plug-in executables before passing on this SDK.
test -f SDKSettings.json
rm usr/lib/*.a usr/lib/swift/*.a System/iOSSupport/usr/lib/swift/*.a \
    System/Library/PrivateFrameworks/EmailCore.framework/Versions/A/PlugIns/EmailCore.wkbundle/Contents/MacOS/EmailCore \
    System/Cryptexes/OS/System/iOSSupport/System/Library/Frameworks/SafariServices.framework/PlugIns/SafariServices.wkbundle/Contents/MacOS/SafariServices
