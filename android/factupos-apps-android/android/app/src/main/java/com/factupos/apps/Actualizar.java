package com.factupos.apps;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageInstaller;
import android.net.Uri;
import android.os.Build;

import org.json.JSONArray;
import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;

/**
 * FactuPOS Apps (#5050) — se actualiza SOLA (#4129). Sale del de FactuPOS PDF:
 *  · cuando la lista trae una versión más nueva de esta app, la BAJA sin instalarla: Android cierra la app al
 *    actualizarla y podría estar bajando o instalando otra;
 *  · se instala al SALIR (Android 12 o más nuevo, no pregunta). En Android viejo siempre hay que confirmar: ahí queda el
 *    botón «Actualizar» de su propio renglón en la lista.
 */
public class Actualizar {

    static final String ID = "apps";
    static final long CADA_MS = 60L * 60 * 1000;
    private static volatile boolean trabajando = false;

    private static SharedPreferences p(Context c) { return c.getSharedPreferences("actualizar", Context.MODE_PRIVATE); }
    private static File apk(Context c) { return new File(c.getFilesDir(), "nueva.apk"); }

    /** ¿Android ya deja que esta app instale? (Instalar apps desconocidas, una vez a mano). */
    static boolean puedeInstalar(Context c) {
        return Build.VERSION.SDK_INT < 26 || c.getPackageManager().canRequestPackageInstalls();
    }

    static Intent pantallaPermiso(Context c) {
        return new Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + c.getPackageName()));
    }

    /**
     * La lista trae la versión [codigo] de esta app: si es más nueva se baja en un hilo de fondo. Sin poder instalar sola
     * no baja nada. Si la misma falló hace menos de una hora no se insiste: son 50 MB.
     */
    static void revisar(Context ctx, final long codigo) {
        final Context c = ctx.getApplicationContext();
        if (!sinPreguntar(c) || trabajando || codigo <= instalada(c) || (lista(c) && p(c).getLong("bajada", 0) == codigo)) return;
        if (p(c).getLong("intento", 0) == codigo && System.currentTimeMillis() - p(c).getLong("ultima", 0) < CADA_MS) return;
        trabajando = true;
        p(c).edit().putLong("intento", codigo).putLong("ultima", System.currentTimeMillis()).apply();
        new Thread(() -> {
            try {
                JSONObject app = publicada();
                if (app == null) return;                                   // sin internet: se intenta la próxima vez que abra
                long v = app.optLong("versionCode", 0);
                String url = app.optString("url", "");
                if (v > instalada(c) && !(lista(c) && p(c).getLong("bajada", 0) == v)) {
                    if (!bajar(c, url)) return;
                    p(c).edit().putLong("bajada", v).commit();
                }
            } catch (Exception ignored) {
            } finally {
                trabajando = false;
            }
        }).start();
    }

    /** ¿Hay una versión más nueva ya bajada? La que quedó vieja (ya se instaló) se borra. */
    static boolean lista(Context c) {
        if (!apk(c).exists()) return false;
        if (p(c).getLong("bajada", 0) > instalada(c)) return true;
        apk(c).delete();
        return false;
    }

    /** ¿Se puede instalar sin preguntar? Desde Android 12, si la app ya tiene el permiso. */
    static boolean sinPreguntar(Context c) { return Build.VERSION.SDK_INT >= 31 && puedeInstalar(c); }

    static void instalar(Context ctx) {
        final Context c = ctx.getApplicationContext();
        if (trabajando || !lista(c)) return;
        trabajando = true;
        new Thread(() -> {
            try {
                File f = apk(c);
                PackageInstaller pi = c.getPackageManager().getPackageInstaller();
                PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
                params.setAppPackageName(c.getPackageName());
                if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
                int id = pi.createSession(params);
                try (PackageInstaller.Session s = pi.openSession(id)) {
                    try (InputStream in = new FileInputStream(f); OutputStream out = s.openWrite("app.apk", 0, f.length())) {
                        copiar(in, out);
                        s.fsync(out);
                    }
                    // Android 12+ exige decir si el aviso se puede modificar: el instalador le agrega el resultado.
                    int marcas = PendingIntent.FLAG_UPDATE_CURRENT | (Build.VERSION.SDK_INT >= 31 ? PendingIntent.FLAG_MUTABLE : 0);
                    s.commit(PendingIntent.getBroadcast(c, id, new Intent(c, Resultado.class), marcas).getIntentSender());
                }
            } catch (Exception ignored) {
            } finally {
                trabajando = false;
            }
        }).start();
    }

    /** Lo que contesta el instalador. Si pide confirmar no se muestra nada: queda el botón «Actualizar» de la lista. */
    public static class Resultado extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent intent) {
            int estado = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
            if (estado == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                try { c.getPackageManager().getPackageInstaller().abandonSession(intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)); } catch (Exception ignored) { }
            } else if (estado != PackageInstaller.STATUS_SUCCESS && estado != PackageInstaller.STATUS_FAILURE_ABORTED) {
                apk(c).delete();                                           // no sirvió (cortada o dañada): se vuelve a bajar
            }
        }
    }

    static long instalada(Context c) {
        try {
            PackageInfo pi = c.getPackageManager().getPackageInfo(c.getPackageName(), 0);
            return Build.VERSION.SDK_INT >= 28 ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Exception e) { return Long.MAX_VALUE; }
    }

    /** La ficha de esta app en el catálogo de FactuPOS Apps; null si no se pudo preguntar. No se manda ningún dato. */
    private static JSONObject publicada() throws Exception {
        HttpURLConnection c = abrir(BuildConfig.CATALOGO);
        try {
            if (c.getResponseCode() != 200) return null;
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            try (InputStream in = c.getInputStream()) { copiar(in, o); }
            JSONArray apps = new JSONObject(o.toString("UTF-8")).optJSONArray("apps");
            for (int i = 0; apps != null && i < apps.length(); i++) if (ID.equals(apps.getJSONObject(i).optString("id"))) return apps.getJSONObject(i);
            return null;
        } finally {
            c.disconnect();
        }
    }

    private static boolean bajar(Context c, String url) throws Exception {
        if (!url.startsWith("https://") && !BuildConfig.CATALOGO.startsWith("http://")) return false;
        File tmp = new File(c.getFilesDir(), "bajando.apk");
        HttpURLConnection conn = abrir(url);
        try {
            if (conn.getResponseCode() != 200) return false;
            long espera = conn.getContentLength();
            try (InputStream in = conn.getInputStream(); OutputStream out = new FileOutputStream(tmp)) { copiar(in, out); }
            return (espera < 0 || tmp.length() == espera) && tmp.renameTo(apk(c));
        } finally {
            conn.disconnect();
            tmp.delete();
        }
    }

    private static HttpURLConnection abrir(String url) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url + "?t=" + System.currentTimeMillis()).openConnection();
        c.setConnectTimeout(12000);
        c.setReadTimeout(60000);
        c.setUseCaches(false);
        return c;
    }

    private static void copiar(InputStream in, OutputStream out) throws Exception {
        byte[] b = new byte[16384];
        int n;
        while ((n = in.read(b)) > 0) out.write(b, 0, n);
    }
}
