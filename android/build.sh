#!/bin/bash
# Builds the Hush Android app. Run: bash /downloads/hush-android/build.sh
set -e
export JAVA_HOME=/tmp/toolchain/jdk-17.0.21.1+2
export ANDROID_HOME=/tmp/toolchain/android-sdk
export ANDROID_SDK_ROOT=/tmp/toolchain/android-sdk
export GRADLE_USER_HOME=/tmp/gradle-home
export PATH="$JAVA_HOME/bin:$PATH"
cd /downloads/hush-android
exec /tmp/toolchain/gradle-8.7/bin/gradle --no-daemon "$@"
