package com.factupos.sms;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.graphics.Color;
import android.media.AudioAttributes;
import android.media.AudioManager;
import android.media.Ringtone;
import android.media.RingtoneManager;
import android.media.ToneGenerator;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.os.VibrationEffect;
import android.os.Vibrator;

import org.json.JSONArray;
import org.json.JSONObject;

import java.text.DecimalFormat;
import java.text.DecimalFormatSymbols;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * Lo que ve y oye quien atiende el teléfono cada vez que entra un SMS (#1307):
 * la lista de los últimos mensajes, un aviso en pantalla y un sonido.
 * Lo que no se pudo cargar queda guardado en el teléfono y se vuelve a mandar solo.
 */
public class Aviso {

    static final String KEY_HIST = "historial";
    static final String ENVIANDO = "enviando";
    static final String CARGADO = "cargado";
    static final String FALLO = "fallo";

    private static final String CANAL = "factupossms_mensajes";
    private static final int MAX = 30;
    // Un envío que lleva más de 3 minutos «enviando» se cortó a medias: cuenta como no cargado.
    private static final long ENVIANDO_VENCE_MS = 3 * 60 * 1000L;
    private static final int ID_RESUMEN = 2;   // el 1 es el aviso fijo del servicio
    private static final int ID_PRUEBA = 3;

    private static final Object LOCK = new Object();
    private static final Object LOCK_SONIDO = new Object();
    private static final AtomicBoolean reintentando = new AtomicBoolean(false);
    // Referencias fijas: si el recolector de basura se lleva el reproductor, el sonido se corta.
    private static Ringtone timbre;
    private static ToneGenerator tono;

    // ------------------------------------------------------------------ lista

    /** Arma el registro de un SMS recién llegado, antes de mandarlo. */
    static JSONObject nuevo(String fecha, String origen, String mensaje, int subId, String sim, String empresa) {
        JSONObject it = new JSONObject();
        try {
            it.put("clave", fecha + "|" + origen + "|" + mensaje.hashCode());
            it.put("fecha", fecha);
            it.put("origen", origen);
            it.put("mensaje", mensaje);
            it.put("subId", subId);
            it.put("sim", sim);
            it.put("empresa", empresa);
            it.put("estado", ENVIANDO);
            it.put("t", System.currentTimeMillis());
        } catch (Exception ignored) { }
        return it;
    }

    /** Anota en el registro lo que contestó el servidor. */
    static void aplicar(JSONObject it, Poster.Resultado r) {
        try {
            it.put("estado", r.ok ? CARGADO : FALLO);
            it.put("t", System.currentTimeMillis());
            it.put("id", r.id);
            it.put("monto", r.monto);
            it.put("nombre", r.nombre == null ? "" : r.nombre);
            it.put("empresaOk", r.empresaOk);
            it.put("duplicado", r.duplicado);
            it.put("ruta", r.ruta);
            it.put("error", r.error == null ? "" : r.error);
        } catch (Exception ignored) { }
    }

    /** Guarda un registro: si ya estaba (misma clave) lo reemplaza en su lugar; si es nuevo va primero. */
    static void guardar(Context c, JSONObject it) {
        synchronized (LOCK) {
            List<JSONObject> lista = leer(c);
            String clave = it.optString("clave");
            boolean estaba = false;
            boolean yaCargado = false;
            for (int i = 0; i < lista.size(); i++) {
                if (clave.equals(lista.get(i).optString("clave"))) {
                    yaCargado = CARGADO.equals(lista.get(i).optString("estado"));
                    lista.set(i, it);
                    estaba = true;
                    break;
                }
            }
            if (!estaba) lista.add(0, it);
            if (CARGADO.equals(it.optString("estado")) && !yaCargado) Config.sumarCargado(c);   // #4163
            // Se recorta por lo más viejo, pero nunca se tira un mensaje que todavía no se cargó.
            for (int i = lista.size() - 1; i >= 0 && lista.size() > MAX; i--) {
                if (CARGADO.equals(lista.get(i).optString("estado"))) lista.remove(i);
            }
            JSONArray arr = new JSONArray();
            for (JSONObject o : lista) arr.put(o);
            Config.p(c).edit().putString(KEY_HIST, arr.toString()).apply();
        }
    }

    static List<JSONObject> leer(Context c) {
        List<JSONObject> out = new ArrayList<>();
        try {
            JSONArray arr = new JSONArray(Config.p(c).getString(KEY_HIST, "[]"));
            for (int i = 0; i < arr.length(); i++) out.add(arr.getJSONObject(i));
        } catch (Exception ignored) { }
        return out;
    }

    static boolean esPendiente(JSONObject it) {
        String e = it.optString("estado");
        return FALLO.equals(e)
                || (ENVIANDO.equals(e) && System.currentTimeMillis() - it.optLong("t") > ENVIANDO_VENCE_MS);
    }

    static int pendientes(Context c) {
        int n = 0;
        for (JSONObject it : leer(c)) if (esPendiente(it)) n++;
        return n;
    }

    /** true si entró bien a una empresa que existe. */
    static boolean bien(JSONObject it) {
        return CARGADO.equals(it.optString("estado"))
                && !it.optString("empresa").isEmpty()
                && it.optBoolean("empresaOk", true);
    }

    // -------------------------------------------------------------- reintento

    /** Vuelve a mandar, en segundo plano, lo que no se pudo cargar. Si no hay nada pendiente no hace nada. */
    static void reintentarEnFondo(Context ctx, final long esperaMs) {
        final Context c = ctx.getApplicationContext();
        if (pendientes(c) == 0 || !reintentando.compareAndSet(false, true)) return;
        new Thread(new Runnable() {
            public void run() {
                try {
                    if (esperaMs > 0) Thread.sleep(esperaMs);
                    reintentar(c);
                } catch (InterruptedException ignored) {
                } finally {
                    reintentando.set(false);
                }
            }
        }).start();
    }

    private static void reintentar(Context c) {
        int cargados = 0;
        for (JSONObject it : leer(c)) {
            if (!esPendiente(it)) continue;
            Poster.Resultado r = Poster.post(Config.getToken(c),
                    it.optString("empresa"), it.optString("fecha"), it.optString("origen"),
                    it.optString("mensaje"), it.optInt("subId", -1), it.optString("sim"));
            aplicar(it, r);
            guardar(c, it);
            if (!r.ok) break; // sigue sin conexión: no tiene sentido probar los demás ahora
            cancelar(c, it); // quita el aviso rojo de ese mensaje
            cargados++;
        }
        if (cargados > 0) {
            notificar(c, ID_RESUMEN, true,
                    "✓ Se " + (cargados == 1 ? "cargó 1 mensaje pendiente" : "cargaron " + cargados + " mensajes pendientes"),
                    "Volvió la conexión y se mandaron solos.");
            sonar(c, true);
        }
    }

    // ------------------------------------------------------- aviso y sonido

    /** Aviso en pantalla + sonido para un SMS recién procesado. */
    static void avisar(Context c, JSONObject it) {
        notificar(c, idDe(it), bien(it), titulo(it), detalle(it));
        sonar(c, bien(it));
    }

    /** Botón «Probar aviso y sonido»: no manda nada al sistema. */
    static void probar(Context c) {
        notificar(c, ID_PRUEBA, true, "Prueba · ✓ Pago cargado · ₡1,000",
                "Así se ve y así suena cada mensaje que se carga. Esto es solo una prueba: no se mandó nada al sistema.");
        sonar(c, true);
    }

    static String titulo(JSONObject it) {
        String estado = it.optString("estado");
        if (esPendiente(it)) return "✗ No se pudo cargar el mensaje";
        if (ENVIANDO.equals(estado)) return "… Cargando mensaje";
        if (it.optString("empresa").isEmpty()) return "⚠ Cargado, pero este chip no tiene empresa";
        if (!it.optBoolean("empresaOk", true)) return "⚠ Cargado, pero esa empresa no existe";
        double monto = it.optDouble("monto", -1);
        String base = monto >= 0 ? "✓ Pago cargado · ₡" + formatoMonto(monto) : "✓ Mensaje cargado";
        return it.optBoolean("duplicado") ? base + " (ya estaba)" : base;
    }

    static String detalle(JSONObject it) {
        String estado = it.optString("estado");
        String sim = it.optString("sim").isEmpty() ? "el chip" : it.optString("sim");
        String empresa = it.optString("empresa");
        if (esPendiente(it)) {
            String err = it.optString("error");
            return (err.isEmpty() ? "" : err + ". ")
                    + "Quedó guardado en el teléfono y se vuelve a mandar solo cuando haya conexión.";
        }
        if (ENVIANDO.equals(estado)) return "Mandándolo al sistema…";
        if (empresa.isEmpty()) {
            return "Entró por " + sim + ", que no tiene empresa: no le aparece a nadie. "
                    + "Escriba en la app el nombre de la empresa de ese chip.";
        }
        if (!it.optBoolean("empresaOk", true)) {
            return "Entró por " + sim + " con la empresa «" + empresa + "», que no existe: no le aparece a nadie. "
                    + "Corrija el nombre en la app.";
        }
        String nombre = it.optString("nombre");
        return (nombre.isEmpty() ? "" : "De " + nombre + " · ") + sim + " → " + empresa;
    }

    static String formatoMonto(double m) {
        return new DecimalFormat("#,##0.##", DecimalFormatSymbols.getInstance(Locale.US)).format(m);
    }

    private static int idDe(JSONObject it) {
        return (it.optString("clave").hashCode() & 0x0fffffff) + 100;
    }

    private static void notificar(Context c, int id, boolean bien, String titulo, String texto) {
        try {
            NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm == null) return;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                // IMPORTANCE_HIGH = el aviso baja por encima de la pantalla, no solo queda en la barra.
                NotificationChannel ch = new NotificationChannel(CANAL, "Mensajes cargados", NotificationManager.IMPORTANCE_HIGH);
                ch.setDescription("Aviso cada vez que un SMS se carga (o no) al sistema");
                ch.setSound(null, null);   // el sonido lo pone sonar(), por el canal de alarma
                ch.enableVibration(false); // y la vibración también
                nm.createNotificationChannel(ch);
            }
            Intent abrir = new Intent(c, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            PendingIntent pi = PendingIntent.getActivity(c, 0, abrir,
                    PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
            Notification.Builder b = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                    ? new Notification.Builder(c, CANAL)
                    : new Notification.Builder(c);
            b.setSmallIcon(bien ? android.R.drawable.stat_notify_chat : android.R.drawable.stat_notify_error)
                    .setContentTitle(titulo)
                    .setContentText(texto)
                    .setStyle(new Notification.BigTextStyle().bigText(texto))
                    .setColor(Color.parseColor(bien ? "#16a34a" : "#dc2626"))
                    .setWhen(System.currentTimeMillis())
                    .setShowWhen(true)
                    .setAutoCancel(true)
                    .setContentIntent(pi);
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                b.setPriority(Notification.PRIORITY_HIGH).setVibrate(new long[]{0});
            }
            nm.notify(id, b.build());
        } catch (Exception ignored) { }
    }

    private static void cancelar(Context c, JSONObject it) {
        try {
            NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm != null) nm.cancel(idDe(it));
        } catch (Exception ignored) { }
    }

    /**
     * Suena por el canal de ALARMA: así se oye aunque el teléfono esté en silencio o en vibrar
     * (el de la captura del #1307 estaba en silencio). Bien = el sonido de notificación del
     * teléfono; mal = pitido de error, para distinguirlos sin mirar la pantalla.
     */
    static void sonar(Context ctx, boolean bien) {
        Context c = ctx.getApplicationContext();
        if (!Config.isSonidoActivo(c)) return;
        try {
            synchronized (LOCK_SONIDO) {
                if (bien) {
                    Uri uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION);
                    Ringtone r = uri != null ? RingtoneManager.getRingtone(c, uri) : null;
                    if (r != null) {
                        if (timbre != null) timbre.stop();
                        r.setAudioAttributes(new AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_ALARM)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                .build());
                        timbre = r;
                        r.play();
                    } else {
                        pitar(ToneGenerator.TONE_PROP_ACK, 500);
                    }
                } else {
                    pitar(ToneGenerator.TONE_SUP_ERROR, 1200);
                }
            }
        } catch (Exception ignored) { }
        vibrar(c, bien ? new long[]{0, 250} : new long[]{0, 400, 150, 400});
    }

    private static void pitar(int tipo, int ms) {
        if (tono != null) tono.release();
        final ToneGenerator este = new ToneGenerator(AudioManager.STREAM_ALARM, 100);
        tono = este;
        este.startTone(tipo, ms);
        new Handler(Looper.getMainLooper()).postDelayed(new Runnable() {
            public void run() {
                synchronized (LOCK_SONIDO) {
                    if (tono == este) {
                        tono.release();
                        tono = null;
                    }
                }
            }
        }, ms + 500);
    }

    private static void vibrar(Context c, long[] patron) {
        try {
            Vibrator v = (Vibrator) c.getSystemService(Context.VIBRATOR_SERVICE);
            if (v == null || !v.hasVibrator()) return;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                v.vibrate(VibrationEffect.createWaveform(patron, -1));
            } else {
                v.vibrate(patron, -1);
            }
        } catch (Exception ignored) { }
    }
}
