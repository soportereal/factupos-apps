package com.factupos.sms;

import android.content.Context;
import android.database.Cursor;
import android.provider.Telephony;

import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * Botón «Releer SMS del teléfono» (#3035): vuelve a mandar al sistema los SMS que están en el buzón
 * del teléfono en un período. Sirve para los que entraron con el servicio detenido, sin empresa en el
 * chip, antes de instalar la app o cuando el teléfono estaba apagado.
 * No duplica: el servidor reconoce un SMS que ya tenía (empresa + origen + fecha + texto) y contesta
 * «ya estaba» con el mismo Id.
 */
public class Releer {

    // Tope por vuelta: un período largo en un teléfono con mucho tráfico no se queda horas mandando.
    static final int MAX = 300;

    /** Lo que pasó en una relectura, para decírselo a quien apretó el botón. */
    public static class Resultado {
        public int revisados;    // SMS del buzón en el período
        public int nuevos;       // no estaban en el sistema y entraron
        public int yaEstaban;    // el servidor ya los tenía
        public int sinEmpresa;   // entraron por un chip sin empresa: no se mandan (no le aparecerían a nadie)
        public int sinRevisar;   // se cortó la conexión y quedaron sin mandar
        public boolean sinPermiso;
        public boolean tope;     // había más de MAX
    }

    /** Avance, para ir mostrándolo en pantalla. */
    public interface Avance {
        void en(int hechos, int total);
    }

    /** Relee el buzón desde {@code desdeMs}. Corre en el hilo de quien llama: no llamarlo desde la pantalla. */
    static Resultado releer(Context ctx, long desdeMs, Avance avance) {
        Context c = ctx.getApplicationContext();
        Resultado res = new Resultado();
        Cursor cur;
        try {
            cur = c.getContentResolver().query(Telephony.Sms.Inbox.CONTENT_URI,
                    new String[]{Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE,
                            Telephony.Sms.DATE_SENT, Telephony.Sms.SUBSCRIPTION_ID},
                    Telephony.Sms.DATE + " >= ?", new String[]{String.valueOf(desdeMs)},
                    Telephony.Sms.DATE + " ASC");
        } catch (SecurityException e) {
            res.sinPermiso = true;
            return res;
        }
        if (cur == null) return res;

        SimpleDateFormat f = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US);
        String token = Config.getToken(c);
        try {
            int total = cur.getCount();
            if (total > MAX) {
                res.tope = true;
                cur.moveToPosition(total - MAX - 1); // se quedan los MAX más recientes
                total = MAX;
            }
            while (cur.moveToNext()) {
                res.revisados++;
                String origen = cur.getString(0) == null ? "" : cur.getString(0);
                String texto = cur.getString(1) == null ? "" : cur.getString(1);
                // 🪤 La fecha tiene que ser la MISMA que mandó el receptor al llegar el SMS, o el servidor no lo
                // reconoce como repetido: el receptor usa la hora de la central (date_sent), no la de llegada.
                long ts = cur.getLong(3) > 0 ? cur.getLong(3) : cur.getLong(2);
                int subId = cur.isNull(4) ? -1 : cur.getInt(4);
                String fecha = f.format(new Date(ts));

                String empresa = Config.getEmpresaForSlot(c, SmsReceiver.slotForSubId(c, subId));
                if (empresa.isEmpty()) {
                    res.sinEmpresa++;
                } else {
                    String sim = SmsReceiver.describeSim(c, subId);
                    JSONObject item = Aviso.nuevo(fecha, origen, texto, subId, sim, empresa);
                    Poster.Resultado r = Poster.post(token, empresa, fecha, origen, texto, subId, sim);
                    if (!r.ok && !r.contesto) {
                        // Sin conexión: se corta acá, no se anota nada; se puede volver a apretar después.
                        res.revisados--;
                        res.sinRevisar = total - res.revisados;
                        break;
                    }
                    Aviso.aplicar(item, r);
                    Aviso.guardar(c, item);
                    if (r.duplicado) res.yaEstaban++;
                    else if (r.ok) res.nuevos++;
                }
                if (avance != null) avance.en(res.revisados, total);
            }
        } finally {
            cur.close();
        }
        return res;
    }

    /** El resumen que se le muestra a quien apretó el botón. */
    static String resumen(Resultado r) {
        if (r.sinPermiso) return "La app no tiene permiso para leer los SMS. Désele el permiso de SMS y vuelva a intentar.";
        if (r.revisados == 0 && r.sinRevisar == 0) return "No hay mensajes en el teléfono en ese período.";
        StringBuilder s = new StringBuilder();
        s.append("Se revisaron ").append(r.revisados).append(r.revisados == 1 ? " mensaje" : " mensajes").append(".\n\n");
        s.append("✓ Nuevos cargados: ").append(r.nuevos).append("\n");
        s.append("• Ya estaban en el sistema: ").append(r.yaEstaban).append("\n");
        if (r.sinEmpresa > 0) {
            s.append("⚠ De un chip sin empresa (no se mandaron): ").append(r.sinEmpresa).append("\n");
        }
        if (r.sinRevisar > 0) {
            s.append("\n✗ Se cortó la conexión: quedaron ").append(r.sinRevisar)
                    .append(" sin revisar. Vuelva a apretar el botón cuando haya internet.");
        }
        if (r.tope) {
            s.append("\nHabía más de ").append(MAX).append(" mensajes: se revisaron los ").append(MAX).append(" más recientes.");
        }
        return s.toString().trim();
    }
}
