package com.factupos.wifi;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.IBinder;

import rikka.shizuku.Shizuku;

/**
 * FactuPOS Wi-Fi 1.0.2 (#4129): mientras la Zona Wi-Fi está encendida, anota en el Registro los equipos que se conectan
 * aunque la app esté cerrada (aviso fijo en la barra con cuántos hay y lo que llevan de subida/bajada).
 * Se apaga solo cuando la Zona Wi-Fi lleva dos vueltas apagada o cuando Shizuku se cae.
 */
public class MonitorService extends Service {

    static final String CANAL = "zona";
    static final int AVISO = 4130;
    static final long CADA_MS = 15000;

    static volatile boolean corriendo = false;

    private HandlerThread hilo;
    private Handler h;
    private volatile IServicioShell servicio;
    private Shizuku.UserServiceArgs args;
    private int apagadas = 0;

    static void arrancar(Context c) {
        if (corriendo) return;
        try { c.startForegroundService(new Intent(c, MonitorService.class)); } catch (Throwable ignored) { }
    }

    private final ServiceConnection conexion = new ServiceConnection() {
        @Override public void onServiceConnected(ComponentName n, IBinder b) {
            if (b != null && b.pingBinder()) servicio = IServicioShell.Stub.asInterface(b);
        }
        @Override public void onServiceDisconnected(ComponentName n) { servicio = null; }
    };

    @Override
    public void onCreate() {
        super.onCreate();
        corriendo = true;
        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        nm.createNotificationChannel(new NotificationChannel(CANAL, "Zona Wi-Fi encendida", NotificationManager.IMPORTANCE_LOW));
        Notification n = aviso("Zona Wi-Fi encendida", "Anotando los equipos que se conectan");
        if (Build.VERSION.SDK_INT >= 34) startForeground(AVISO, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
        else startForeground(AVISO, n);
        args = new Shizuku.UserServiceArgs(new ComponentName(getPackageName(), ServicioShell.class.getName()))
                .daemon(false).processNameSuffix("servicio").debuggable(false).version((int) Actualizar.instalada(this));
        try {
            if (Shizuku.pingBinder() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED)
                Shizuku.bindUserService(args, conexion);
        } catch (Throwable ignored) { }
        hilo = new HandlerThread("monitor");
        hilo.start();
        h = new Handler(hilo.getLooper());
        h.postDelayed(vuelta, 3000);
    }

    private final Runnable vuelta = new Runnable() {
        @Override public void run() {
            boolean vivo = false;
            try { vivo = Shizuku.pingBinder(); } catch (Throwable ignored) { }
            if (!vivo) { stopSelf(); return; }
            Actualizar.revisar(MonitorService.this, false);   // 1.0.3: también con la app cerrada (cada 6 h)
            IServicioShell s = servicio;
            if (s == null) {
                try { Shizuku.bindUserService(args, conexion); } catch (Throwable ignored) { }
            } else {
                try {
                    Registro.Lectura l = Registro.Lectura.de(s.estado());
                    Registro.anotar(MonitorService.this, l);
                    if (!l.encendida()) {
                        if (++apagadas >= 2) { stopSelf(); return; }
                    } else {
                        apagadas = 0;
                        ((NotificationManager) getSystemService(NOTIFICATION_SERVICE)).notify(AVISO, aviso(
                                "Zona Wi-Fi encendida · " + l.clientes.size() + (l.clientes.size() == 1 ? " equipo" : " equipos"),
                                "↓ " + Registro.bytes(l.tx) + " bajada · ↑ " + Registro.bytes(l.rx) + " subida"));
                    }
                } catch (Throwable ignored) { }
            }
            h.postDelayed(this, CADA_MS);
        }
    };

    private Notification aviso(String titulo, String texto) {
        PendingIntent abrir = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        return new Notification.Builder(this, CANAL).setSmallIcon(R.drawable.ic_wifi)
                .setContentTitle(titulo).setContentText(texto).setContentIntent(abrir).setOngoing(true).build();
    }

    @Override
    public int onStartCommand(Intent i, int flags, int id) { return START_STICKY; }

    @Override
    public void onDestroy() {
        corriendo = false;
        if (h != null) h.removeCallbacksAndMessages(null);
        if (hilo != null) hilo.quitSafely();
        try { Shizuku.unbindUserService(args, conexion, false); } catch (Throwable ignored) { }
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent i) { return null; }
}
