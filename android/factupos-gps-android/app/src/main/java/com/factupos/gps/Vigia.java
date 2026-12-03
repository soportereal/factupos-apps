package com.factupos.gps;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.SystemClock;

/**
 * El DESPERTADOR (#4005, 1.4.0). Pasó el 27-nov-2026: el HONOR del dueño, con la pantalla apagada, dejó la app sin trabajar
 * de 07:05 a 07:42 aunque se movió 2 km — Android la frena por ahorro de batería y el Handler del servicio no corre en
 * reposo profundo. La alarma del sistema SÍ despierta al teléfono (setExactAndAllowWhileIdle): cada 15 min revisa que el
 * registro siga vivo, lo levanta si hace falta y le pide un «latido» (ubicación de ese momento + mandar lo pendiente).
 */
public class Vigia extends BroadcastReceiver {

    static final long CADA_MS = 15L * 60 * 1000;

    static void programar(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        PendingIntent pi = PendingIntent.getBroadcast(c, 4007, new Intent(c, Vigia.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        long cuando = SystemClock.elapsedRealtime() + CADA_MS;
        try {
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms())
                am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, cuando, pi);
            else
                am.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, cuando, pi);
        } catch (Exception e) {
            am.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, cuando, pi);
        }
    }

    static void cancelar(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        am.cancel(PendingIntent.getBroadcast(c, 4007, new Intent(c, Vigia.class), PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
    }

    @Override
    public void onReceive(Context c, Intent i) {
        if (!Config.activo(c) || Config.token(c).isEmpty()) return;
        programar(c);                                          // la siguiente
        try {
            Intent s = new Intent(c, RastreoService.class).setAction(RastreoService.LATIDO);
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(s); else c.startService(s);
        } catch (Exception e) {
            Config.error(c, "Android no dejó despertar el registro: abra FactuPOS GPS");
        }
    }
}
