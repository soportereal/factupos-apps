package com.factupos.gps;

import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.PowerManager;

/** El estado del teléfono que se ve desde FactuPOS (Tokens GPS › Teléfono), para revisar sin preguntarle al agente (1.4.0). */
public class Diag {
    static String texto(Context c) {
        String v = "?";
        try { v = c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName; } catch (Exception ignored) { }
        boolean fondo = Build.VERSION.SDK_INT < 29 || c.checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED;
        boolean bat = ((PowerManager) c.getSystemService(Context.POWER_SERVICE)).isIgnoringBatteryOptimizations(c.getPackageName());
        boolean act = c.getPackageManager().canRequestPackageInstalls();
        return Build.MANUFACTURER + " " + Build.MODEL + " · Android " + Build.VERSION.RELEASE + " · v" + v
                + " · ubicación " + (fondo ? "siempre" : "SOLO EN USO")
                + " · batería " + (bat ? "libre" : "RESTRINGIDA")
                + " · se actualiza " + (act ? "sola" : "NO")
                + " · " + Cola.de(c).pendientes() + " sin enviar";
    }
}
