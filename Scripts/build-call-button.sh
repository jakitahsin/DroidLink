#!/bin/zsh
# Builds the small Android helper that presses Answer or Decline, and puts it in the Mac app.
# Needs Android Studio (for Java) and the Android SDK.
set -euo pipefail
root=${0:A:h:h}
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
export JAVA_HOME=${JAVA_HOME:-"/Applications/Android Studio.app/Contents/jbr/Contents/Home"}
tools=($sdk/build-tools/*(On)); platforms=($sdk/platforms/*(On))
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
"$JAVA_HOME/bin/javac" -nowarn --release 11 -cp $platforms[1]/android.jar -d $work $root/Android/CallButton/CallButton.java
$tools[1]/d8 --release --min-api 26 --lib $platforms[1]/android.jar --output $work/call-button.jar $work/*.class
cp $work/call-button.jar $root/macOS/DroidLink/Resources/call-button
echo "Built macOS/DroidLink/Resources/call-button"
