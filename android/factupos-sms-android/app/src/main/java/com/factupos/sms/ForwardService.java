package com.factupos.sms;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.net.ConnectivityManager;
import android.net.Network;
import android.os.Build;
import android.os.IBinder;

/**
 * Servicio foreground: no hace el envío (eso lo hace SmsReceiver), pero mantiene el
 * proceso "vivo" y visible para que Android no lo suspenda (optimización de batería).
 */
public class ForwardService extends Service {
    private boolean revisandoVersion = false;

    private static final String CH = "factupossms";

    private ConnectivityManager.NetworkCallback alVolverLaRed;

    @Override
    public void onCreate() {
        super.onCreate();
        Notification n = buildNotification();
        startForeground(1, n);
        vigilarConexion();
    }

    /** Cuando vuelve la conexión, manda lo que no se había podido cargar (#1307). */
    private void vigilarConexion() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N) return;
        try {
            ConnectivityManager cm = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
            if (cm == null) return;
            alVolverLaRed = new ConnectivityManager.NetworkCallback() {
                @Override
                public void onAvailable(Network network) {
                    // unos segundos de gracia: la red avisa que está antes de que ya navegue
                    Aviso.reintentarEnFondo(getApplicationContext(), 5000);
                }
            };
            cm.registerDefaultNetworkCallback(alVolverLaRed);
        } catch (Exception e) {
            alVolverLaRed = null;
        }
    }

    @Override
    public void onDestroy() {
        if (alVolverLaRed != null) {
            try {
                ((ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE)).unregisterNetworkCallback(alVolverLaRed);
            } catch (Exception ignored) { }
        }
        super.onDestroy();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        // #4163: con la app cerrada, revisa cada hora si hay versión nueva y la instala sola (como Print y GPS).
        if (!revisandoVersion) {
            revisandoVersion = true;
            final android.os.Handler h = new android.os.Handler(android.os.Looper.getMainLooper());
            h.post(new Runnable() {
                @Override public void run() {
                    Actualizar.revisar(ForwardService.this, false);
                    h.postDelayed(this, 60L * 60 * 1000);
                }
            });
        }
        return START_STICKY;
    }

    private Notification buildNotification() {
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            NotificationChannel ch = new NotificationChannel(CH, "FactuPOS SMS", NotificationManager.IMPORTANCE_LOW);
            nm.createNotificationChannel(ch);
        }
        Notification.Builder b = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                ? new Notification.Builder(this, CH)
                : new Notification.Builder(this);
        return b.setContentTitle("FactuPOS SMS activo")
                .setContentText("Capturando SMS de SINPE")
                .setSmallIcon(android.R.drawable.sym_def_app_icon)
                .setOngoing(true)
                .build();
    }

    public static void start(Context ctx) {
        Intent i = new Intent(ctx, ForwardService.class);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            ctx.startForegroundService(i);
        } else {
            ctx.startService(i);
        }
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
