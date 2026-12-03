#!/bin/bash
# App FactuPOS (#1523, #4091, #4129): compila FIRMADA con la llave de la casa las DOS versiones y deja la de catálogo publicada.
#   · catalogo → APK para FactuPOS Apps (se actualiza sola)      → software/factupos-app/android/FactuPOS-App-<ver>.apk
#   · tienda   → AAB para la Play Store (SIN actualizador)        → software/factupos-app/android/FactuPOS-App-<ver>.aab
# Después: cambiar 'archivo' de la entrada «factupos» en soportereal.com/descarga/catalogo_android.php y borrar los de la versión anterior.
set -e
export JAVA_HOME=/home/factupos/jdk-17.0.12
export ANDROID_HOME=/home/factupos/android-sdk
export PATH="$JAVA_HOME/bin:$PATH"
S=/var/www/_proyectos/factupos/secretos/factupos-app-android
export ANDROID_KEYSTORE_PATH=$S/factupos-app.jks ANDROID_KEY_ALIAS=factuposapp
export ANDROID_KEYSTORE_PASSWORD=$(tr -d '\n' < $S/clave.txt)
export ANDROID_KEY_PASSWORD=$ANDROID_KEYSTORE_PASSWORD

cd /var/www/_proyectos/apps/android/factupos-app
./gradlew --no-daemon assembleCatalogoRelease bundleTiendaRelease

VNAME=$(grep -oP 'versionName\s+"\K[^"]+' app/build.gradle)
D=/var/www/soportereal.com/software/factupos-app/android
cp app/build/outputs/apk/catalogo/release/app-catalogo-release.apk "$D/FactuPOS-App-$VNAME.apk"
cp app/build/outputs/bundle/tiendaRelease/app-tienda-release.aab "$D/FactuPOS-App-$VNAME.aab"
chmod 644 "$D/FactuPOS-App-$VNAME".*
echo "OK - App FactuPOS $VNAME: APK (catálogo) y AAB (tienda) en $D"
