package com.factupos.sms;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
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
 * FactuPOS SMS — se actualiza SOLA, como FactuPOS Print y GPS (#4163, 4-dic-2026; antes, desde #3035, solo ofrecía la
 * versión nueva con un aviso y había que tocar «Actualizar»). Copia del actualizador de Print (guardas para Android viejo).
 *
 *  · Pregunta en el catálogo de FactuPOS Apps (que lee la versión del propio APK publicado) cada hora y al abrir la app.
 *  · Si hay una más nueva, la baja y se la pasa al instalador de Android con USER_ACTION_NOT_REQUIRED: desde Android 12
 *    una app que se actualiza A SÍ MISMA no pide confirmación, si tiene «Instalar apps desconocidas» (pantalla Requisitos)
 *    y el permiso UPDATE_PACKAGES_WITHOUT_USER_ACTION (en el manifiesto).
 *  · Si Android igual pide confirmar, deja un aviso en la barra para tocar y actualizar.
 *  · Después de instalar, BootReceiver (MY_PACKAGE_REPLACED) vuelve a levantar el servicio y Reabrir abre la pantalla.
 *  · 🪤 build.sh sigue escribiendo Factupos-SMS_version.json: lo leen las 1.9 y anteriores para ofrecer esta versión.
 */
public class Actualizar {

    static final String URL_CATALOGO = "https://soportereal.com/descarga/catalogo_android.php";
    static final String ID = "sms";
    static final long CADA_MS = 60L * 60 * 1000;   // #4163: 1 h (antes 6 h): la versión nueva llega antes
    static final String CANAL = "actualizar";
    static final int ICONO = android.R.drawable.stat_sys_download_done, AVISO_ABRIR = 4011;
    private static volatile boolean trabajando = false;

    private static SharedPreferences p(Context c) { return c.getSharedPreferences("actualizar", Context.MODE_PRIVATE); }

    /** ¿Android ya deja que esta app instale? (Instalar apps desconocidas, una vez a mano). */
    static boolean puedeInstalar(Context c) {
        return Build.VERSION.SDK_INT < 26 || c.getPackageManager().canRequestPackageInstalls();
    }

    static Intent pantallaPermiso(Context c) {
        if (Build.VERSION.SDK_INT < 26) return new Intent(android.provider.Settings.ACTION_SECURITY_SETTINGS);
        return new Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + c.getPackageName()));
    }

    /** Revisa si toca (o ya, con forzar) en un hilo de fondo. */
    static void revisar(final Context ctx, boolean forzar) {
        final Context c = ctx.getApplicationContext();
        long ultima = p(c).getLong("ultima", 0);
        if (trabajando || (!forzar && System.currentTimeMillis() - ultima < CADA_MS)) return;
        trabajando = true;
        new Thread(() -> {
            try {
                p(c).edit().putLong("ultima", System.currentTimeMillis()).apply();
                JSONObject app = publicada();
                if (app == null) return;
                if (app.optLong("versionCode", 0) <= instalada(c)) return;
                String url = app.optString("url", "");
                if (!url.startsWith("https://")) return;
                instalar(c, url);
            } catch (Exception ignored) {
            } finally {
                trabajando = false;
            }
        }).start();
    }

    /** Lo que el botón le va contando a la pantalla. */
    interface Aviso { void decir(String texto); }

    /**
     * Botón «Buscar actualización» (#4163): antes abría la página de descargas en el navegador. Ahora revisa YA y,
     * si hay versión nueva, la baja e instala sola, como el chequeo automático; va contando qué pasa.
     */
    static void buscarAhora(final android.app.Activity a, final Aviso aviso) {
        final Context c = a.getApplicationContext();
        if (trabajando) { aviso.decir("Ya se está buscando la actualización…"); return; }
        if (!puedeInstalar(c)) { exigir(a); return; }
        trabajando = true;
        aviso.decir("Buscando actualización…");
        new Thread(() -> {
            String msg;
            try {
                p(c).edit().putLong("ultima", System.currentTimeMillis()).apply();
                final JSONObject app = publicada();
                if (app == null) {
                    msg = "No se pudo consultar si hay versión nueva. Revise el internet e intente de nuevo.";
                } else if (app.optLong("versionCode", 0) <= instalada(c)) {
                    msg = "Ya tiene la última versión (" + nombreVersion(c) + ").";
                } else {
                    String url = app.optString("url", "");
                    if (!url.startsWith("https://")) {
                        msg = "El catálogo no trae la descarga de FactuPOS SMS.";
                    } else {
                        a.runOnUiThread(() -> aviso.decir("Bajando la versión " + app.optString("version", "nueva") + "…"));
                        instalar(c, url);
                        msg = "Instalando la versión " + app.optString("version", "nueva") + ". La app se cierra y se vuelve a abrir sola.";
                    }
                }
            } catch (Exception e) {
                msg = "No se pudo actualizar (" + e.getMessage() + "). Intente de nuevo.";
            } finally {
                trabajando = false;
            }
            final String m = msg;
            a.runOnUiThread(() -> aviso.decir(m));
        }).start();
    }

    static String nombreVersion(Context c) {
        try { return c.getPackageManager().getPackageInfo(c.getPackageName(), 0).versionName; } catch (Exception e) { return ""; }
    }

    static long instalada(Context c) {
        try {
            PackageInfo pi = c.getPackageManager().getPackageInfo(c.getPackageName(), 0);
            return Build.VERSION.SDK_INT >= 28 ? pi.getLongVersionCode() : pi.versionCode;
        } catch (Exception e) { return Long.MAX_VALUE; }
    }

    /** La ficha de FactuPOS SMS en el catálogo de FactuPOS Apps; null si no se pudo preguntar. */
    private static JSONObject publicada() {
        HttpURLConnection c = null;
        try {
            c = (HttpURLConnection) new URL(URL_CATALOGO + "?t=" + System.currentTimeMillis()).openConnection();
            c.setConnectTimeout(12000);
            c.setReadTimeout(20000);
            c.setUseCaches(false);
            if (c.getResponseCode() != 200) return null;
            JSONArray apps = new JSONObject(leer(c.getInputStream())).optJSONArray("apps");
            if (apps == null) return null;
            for (int i = 0; i < apps.length(); i++) if (ID.equals(apps.getJSONObject(i).optString("id"))) return apps.getJSONObject(i);
            return null;
        } catch (Exception e) {
            return null;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    private static void instalar(Context c, String url) throws Exception {
        File apk = new File(c.getCacheDir(), "FactuPOS-SMS-nueva.apk");
        HttpURLConnection conn = (HttpURLConnection) new URL(url + "?t=" + System.currentTimeMillis()).openConnection();
        try {
            conn.setConnectTimeout(15000);
            conn.setReadTimeout(90000);
            conn.setUseCaches(false);
            int code = conn.getResponseCode();
            if (code != 200) throw new Exception("la descarga respondió " + code);
            try (InputStream in = conn.getInputStream(); OutputStream out = new FileOutputStream(apk)) { copiar(in, out); }
        } finally {
            conn.disconnect();
        }
        try {
            PackageInstaller pi = c.getPackageManager().getPackageInstaller();
            PackageInstaller.SessionParams params = new PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL);
            params.setAppPackageName(c.getPackageName());
            if (Build.VERSION.SDK_INT >= 31) params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED);
            int id = pi.createSession(params);
            try (PackageInstaller.Session s = pi.openSession(id)) {
                try (InputStream in = new FileInputStream(apk); OutputStream out = s.openWrite("app.apk", 0, apk.length())) {
                    copiar(in, out);
                    s.fsync(out);
                }
                PendingIntent pend = PendingIntent.getBroadcast(c, id, new Intent(c, Resultado.class),
                        PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_MUTABLE);
                s.commit(pend.getIntentSender());
            }
        } finally {
            apk.delete();
        }
    }

    /** Lo que contesta el instalador: si igual pide confirmación, se deja un aviso en la barra para tocarlo. */
    public static class Resultado extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent intent) {
            int estado = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE);
            if (estado != PackageInstaller.STATUS_PENDING_USER_ACTION) return;   // SUCCESS: ya quedó; el resto: se reintenta en 1 h
            Intent confirmar = intent.getParcelableExtra(Intent.EXTRA_INTENT);
            if (confirmar == null) return;
            confirmar.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
            canal(nm);
            PendingIntent abrir = PendingIntent.getActivity(c, 1, confirmar, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
            Notification n = constructor(c).setSmallIcon(ICONO)
                    .setContentTitle("FactuPOS SMS: versión nueva")
                    .setContentText("Toque para actualizar")
                    .setContentIntent(abrir).setAutoCancel(true).build();
            nm.notify(4008, n);
        }
    }

    // ───────────── Requisito + volver a abrirse (dueño, 3-dic-2026, #4129) ─────────────

    /** «Mostrar sobre otras apps»: sin esto Android no deja que la app se abra sola desde segundo plano. */
    static boolean puedeAbrirseSola(Context c) {
        return Build.VERSION.SDK_INT < 23 || android.provider.Settings.canDrawOverlays(c);
    }

    /** Los dos permisos que pide la pantalla Requisitos. */
    static boolean requisitosListos(Context c) {
        return puedeInstalar(c) && puedeAbrirseSola(c);
    }

    /** Desde onResume de cada pantalla: si falta un permiso, tapa la app con la pantalla Requisitos. */
    static boolean exigir(android.app.Activity a) {
        if (requisitosListos(a)) return false;
        a.startActivity(new Intent(a, Requisitos.class));
        return true;
    }

    /**
     * true en onResume, false en onPause. Al actualizarse, Android MATA el proceso sin pasar por onPause: si estaba
     * abierta, queda en true y alActualizarse() la vuelve a abrir.
     */
    static void marcarAbierta(Context c, boolean abierta) {
        p(c).edit().putBoolean("abierta", abierta).commit();
    }

    /** Lo llama el receptor de MY_PACKAGE_REPLACED: la vuelve a abrir si estaba abierta (o deja un aviso para tocar). */
    static void alActualizarse(Context ctx) {
        Context c = ctx.getApplicationContext();
        if (!p(c).getBoolean("abierta", false)) return;
        Intent abrir = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (abrir == null) return;
        abrir.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        if (puedeAbrirseSola(c)) {
            try { c.startActivity(abrir); return; } catch (Exception ignored) { }
        }
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        canal(nm);
        PendingIntent pi = PendingIntent.getActivity(c, 2, abrir, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        nm.notify(AVISO_ABRIR, constructor(c).setSmallIcon(ICONO)
                .setContentTitle("FactuPOS SMS se actualizó").setContentText("Toque para abrirla de nuevo")
                .setContentIntent(pi).setAutoCancel(true).build());
    }

    /** Receptor de MY_PACKAGE_REPLACED (en el manifiesto de la versión catálogo). */
    public static class Reabrir extends BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent i) {
            if (Intent.ACTION_MY_PACKAGE_REPLACED.equals(i.getAction())) alActualizarse(c);
        }
    }

    /** Android 8+ pide canal de avisos; los Sunmi viejos (7.1) no lo tienen. */
    private static void canal(NotificationManager nm) {
        if (Build.VERSION.SDK_INT >= 26) nm.createNotificationChannel(new NotificationChannel(CANAL, "Versión nueva", NotificationManager.IMPORTANCE_HIGH));
    }

    @SuppressWarnings("deprecation")
    private static Notification.Builder constructor(Context c) {
        return Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CANAL) : new Notification.Builder(c);
    }

    private static void copiar(InputStream in, OutputStream out) throws Exception {
        byte[] b = new byte[16384];
        int n;
        while ((n = in.read(b)) > 0) out.write(b, 0, n);
    }

    private static String leer(InputStream in) throws Exception {
        try (InputStream i = in; ByteArrayOutputStream o = new ByteArrayOutputStream()) { copiar(i, o); return o.toString("UTF-8"); }
    }
}
