#!/bin/sh
set -eu
cd "$(dirname "$0")"

# Honor Android Studio's local.properties and the standard SDK environment variables.
if [ -z "${ANDROID_HOME:-}" ] && [ ! -f local.properties ]; then
    export ANDROID_HOME="${ANDROID_SDK_ROOT:-$HOME/Android/Sdk}"
fi

test -s mobile/assets/pantry/index.html || {
    echo "Die lokale Startseite mobile/assets/pantry/index.html fehlt." >&2
    exit 1
}
./gradlew --console=plain :app:assembleDebug "$@"
mkdir -p dist
cp app/build/outputs/apk/debug/app-debug.apk dist/rescue27.apk
echo "Installierbare Debug-APK: $PWD/dist/rescue27.apk"
