#!/bin/bash
# FactuPOS Wi-Fi (#4129): compila el APK y lo deja en la zona de descargas. Lo reparte FactuPOS Apps
# (soportereal.com/descarga/catalogo_android.php lee la versión del propio APK: no hace falta *_version.json).
set -e
export JAVA_HOME=/home/factupos/jdk-17.0.12
export ANDROID_HOME=/home/factupos/android-sdk
export PATH="$JAVA_HOME/bin:$PATH"

cd /var/www/_proyectos/apps/android/factupos-wifi-android
./gradlew --no-daemon assembleDebug

APK=app/build/outputs/apk/debug/app-debug.apk
DEST=/var/www/soportereal.com/software/factupos-app/android/FactuPOS-WiFi-Android.apk
cp "$APK" "$DEST"
chmod 644 "$DEST"
VNAME=$(grep -oP 'versionName\s+"\K[^"]+' app/build.gradle)
echo "OK - FactuPOS Wi-Fi $VNAME publicado ($(stat -c %s "$APK") bytes)"
