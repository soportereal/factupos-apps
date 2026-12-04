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
    private android.os.PowerManager.WakeLock despierto;
    private android.net.wifi.WifiManager.WifiLock wifiDespierto;
    // 1.1.8 (#4162): prueba de que anda con la PANTALLA BLOQUEADA (lo que atendió el proxy mientras estuvo bloqueada)
    private long bloqPedidos0 = -1, bloqBaja0, bloqDesde;

    static void detener(Context c) {
        c.stopService(new Intent(c, MonitorService.class));
    }

    static void arrancar(Context c) {
        if (corriendo) return;
        try { c.startForegroundService(new Intent(c, MonitorService.class)); } catch (Throwable ignored) { }
    }

    private final ServiceConnection conexion = new ServiceConnection() {
        @Override public void onServiceConnected(ComponentName n, IBinder b) {
            if (b != null && b.pingBinder()) {
                servicio = IServicioShell.Stub.asInterface(b);
                ProxyServer.obtener().detener();   // 1.1.4: suelta el puerto para el de shell
                try { servicio.proxy(false); } catch (Throwable ignored) { }
            }
        }
        @Override public void onServiceDisconnected(ComponentName n) { servicio = null; }
    };

    @Override
    public void onCreate() {
        super.onCreate();
        corriendo = true;
        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        nm.createNotificationChannel(new NotificationChannel(CANAL, "Zona Wi-Fi encendida", NotificationManager.IMPORTANCE_LOW));
        Notification n = aviso("Zona Wi-Fi encendida", "Proxy en el puerto " + ProxyServer.PUERTO + " · anotando los equipos");
        if (Build.VERSION.SDK_INT >= 34) startForeground(AVISO, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE);
        else startForeground(AVISO, n);
        args = new Shizuku.UserServiceArgs(new ComponentName(getPackageName(), ServicioShell.class.getName()))
                .daemon(true).processNameSuffix("servicio").debuggable(false).version((int) Actualizar.instalada(this));
        try {
            if (Shizuku.pingBinder() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED)
                Shizuku.bindUserService(args, conexion);
        } catch (Throwable ignored) { }
        // 1.1.0: el proxy por el que pasa TODO el internet de los equipos (#4129) + que el teléfono no se duerma.
        // 1.1.4: el proxy corre en el proceso de shell (ver ServicioShell.proxy); el de la app solo si Shizuku no está.
        try {
            android.os.PowerManager pm = (android.os.PowerManager) getSystemService(POWER_SERVICE);
            despierto = pm.newWakeLock(android.os.PowerManager.PARTIAL_WAKE_LOCK, "factupos-wifi:proxy");
            despierto.acquire();
            android.net.wifi.WifiManager wm = (android.net.wifi.WifiManager) getApplicationContext().getSystemService(WIFI_SERVICE);
            wifiDespierto = wm.createWifiLock(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF, "factupos-wifi:proxy");
            wifiDespierto.acquire();
        } catch (Throwable ignored) { }
        hilo = new HandlerThread("monitor");
        hilo.start();
        h = new Handler(hilo.getLooper());
        h.postDelayed(vuelta, 3000);
    }

    private final Runnable vuelta = new Runnable() {
        @Override public void run() {
            ProxyServer px = ProxyServer.obtener();   // el de la app: solo de respaldo si Shizuku no está
            Registro.sumarTrafico(MonitorService.this, px.recoger());
            IServicioShell sh = servicio;
            ProxyServer.Resumen rs = null;
            if (sh != null) {
                try {
                    // 1.1.4: el proxy de verdad corre en el proceso de shell (el Honor no deja entrar a la app)
                    if (px.corriendo()) px.detener();
                    rs = ProxyServer.Resumen.de(new org.json.JSONObject(sh.proxy(true)));
                    Registro.sumarTrafico(MonitorService.this, rs.porIp);
                } catch (Throwable ignored) { }
            } else if (!px.corriendo()) px.iniciar();
            anotarBloqueo(rs != null ? rs.recibidas : px.recibidas.get(), rs != null ? rs.baja : px.bajadaTotal.get());
            boolean vivo = false;
            try { vivo = Shizuku.pingBinder(); } catch (Throwable ignored) { }
            if (!vivo) { h.postDelayed(this, CADA_MS); return; }   // el proxy sigue andando aunque Shizuku se caiga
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
                                "Proxy " + ProxyServer.PUERTO + " · ↓ " + Registro.bytes(rs != null ? rs.baja : px.bajadaTotal.get())
                                        + " · ↑ " + Registro.bytes(rs != null ? rs.sube : px.subidaTotal.get())));
                    }
                } catch (Throwable ignored) { }
            }
            h.postDelayed(this, CADA_MS);
        }
    };

    /**
     * 1.1.8 (#4162): mientras la pantalla está apagada/bloqueada se va guardando cuántos pedidos atendió el proxy y cuánto
     * bajó; al desbloquear se guarda el cierre. La pantalla de la app lo muestra como prueba («con la pantalla
     * bloqueada atendió N pedidos»). Si el teléfono durmió la vuelta, el cierre al desbloquear igual lo cuenta.
     */
    private void anotarBloqueo(long pedidos, long baja) {
        boolean pantalla = true;
        try { pantalla = ((android.os.PowerManager) getSystemService(POWER_SERVICE)).isInteractive(); } catch (Throwable ignored) { }
        long ahora = System.currentTimeMillis();
        if (!pantalla && bloqPedidos0 < 0) { bloqPedidos0 = pedidos; bloqBaja0 = baja; bloqDesde = ahora; return; }
        if (bloqPedidos0 < 0) return;
        if (pedidos < bloqPedidos0) { bloqPedidos0 = 0; bloqBaja0 = 0; }   // el proxy se reinició: cuenta desde cero
        getSharedPreferences("wifi", MODE_PRIVATE).edit()
                .putLong("bloq_desde", bloqDesde).putLong("bloq_hasta", ahora)
                .putLong("bloq_pedidos", pedidos - bloqPedidos0).putLong("bloq_baja", Math.max(0, baja - bloqBaja0)).apply();
        if (pantalla) bloqPedidos0 = -1;
    }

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
        ProxyServer px = ProxyServer.obtener();
        Registro.sumarTrafico(this, px.recoger());
        px.detener();
        try { if (despierto != null && despierto.isHeld()) despierto.release(); } catch (Throwable ignored) { }
        try { if (wifiDespierto != null && wifiDespierto.isHeld()) wifiDespierto.release(); } catch (Throwable ignored) { }
        if (hilo != null) hilo.quitSafely();
        // 1.1.8: el servicio de shell es «daemon» (sigue vivo si el teléfono cierra la app con la pantalla bloqueada);
        // al apagar la Zona de verdad se cierra también.
        try { Shizuku.unbindUserService(args, conexion, true); } catch (Throwable ignored) { }
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent i) { return null; }
}
