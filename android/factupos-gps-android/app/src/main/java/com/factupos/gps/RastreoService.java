package com.factupos.gps;

import android.Manifest;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.location.Address;
import android.location.Geocoder;
import android.location.Location;
import android.location.LocationListener;
import android.location.LocationManager;
import android.os.BatteryManager;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * El registro del recorrido (#4005). Servicio en PRIMER PLANO (tipo location): sigue con la pantalla apagada y
 * siempre muestra un aviso fijo en la barra (Android lo exige).
 *
 *  · 🔑 Teléfono DE LA EMPRESA: registra SIEMPRE, sin horario ni pausa (dueño, 27-nov-2026). Fin: seguridad del agente.
 *  · Batería: un punto cada 30 o 60 s mientras se mueve; si lleva 5 min QUIETO pide el GPS cada 3 min, hasta que se
 *    vuelva a mover.
 *  · 🔑 Mismo lugar (se movió menos de 5 m o menos que el error de la lectura) = no se guarda (dueño, 27-nov-2026: «si la persona está en el mismo lugar no hace falta registrar…
 *    para que no se llene de registros innecesarios»). Solo un punto cada 15 min que dice «el teléfono sigue encendido»
 *    (seguridad: en el mapa en vivo no queda en gris alguien que solo está quieto).
 *  · Cada punto va primero a la cola del teléfono (Cola) y sale al servidor de a lotes: sin internet se acumula.
 */
public class RastreoService extends Service implements LocationListener {

    static final String CANAL = "rastreo";
    static final String LATIDO = "com.factupos.gps.LATIDO";   // lo manda el Vigia cada 15 min
    static final int NOTIF = 4005;
    static final int MS_QUIETO = 5 * 60 * 1000;         // quieto este tiempo → modo ahorro
    static final int MS_AHORRO = 3 * 60 * 1000;         // en ahorro: el GPS se pide cada 3 min
    static final int MS_LATIDO = 15 * 60 * 1000;        // quieto: un punto cada 15 min («sigue encendido»)
    /** 1.4.1: el Vigia suena cada 15 min y la regla pedía 15 min justos → a las 14:59 se descartaba (hueco de 26 min el
     *  27-nov). Con 13 min de umbral el latido del despertador siempre se guarda. */
    static final int MS_LATIDO_MIN = 13 * 60 * 1000;
    /** Moverse menos que esto = mismo lugar. Dueño: «solo si la persona cambió unos 2 m, 5 m, entonces sí se registra».
     *  Nunca menos que el margen de error de la lectura: quieto, el GPS «tiembla» 5–20 m y eso no es moverse. */
    static final float M_MINIMO = 5f;
    static final float MAX_ACC = 150f;                  // puntos con más error que esto no sirven

    static final float M_LUGAR = 100f;                  // la dirección se vuelve a buscar solo si se movió más que esto

    /** La pantalla se entera de los cambios (sin librerías: un aviso simple). */
    static volatile Runnable alCambiar;

    private LocationManager lm;
    private final Handler h = new Handler(Looper.getMainLooper());
    private boolean pidiendo = false, ahorro = false, enviando = false;
    private Location ultimoGuardado, ultimoLugarEn;
    /** Mientras se busca la dirección de un punto, el envío espera (máx. 15 s): si no, el punto sale sin ella (1.2.0, 27-nov). */
    private volatile long buscandoLugarDesde = 0;
    private String ultimoLugar, ultimoPais;
    private long ultimoGps = 0, quietoDesde = 0;

    static void arrancar(Context c) {
        if (c.checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
            Config.error(c, "Falta el permiso de ubicación");
            return;
        }
        Intent i = new Intent(c, RastreoService.class);
        if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i); else c.startService(i);
    }

    static void parar(Context c) {
        c.stopService(new Intent(c, RastreoService.class));
    }

    static void avisarPantalla() {
        Runnable r = alCambiar;
        if (r != null) new Handler(Looper.getMainLooper()).post(r);
    }

    @Override
    public void onCreate() {
        super.onCreate();
        lm = (LocationManager) getSystemService(LOCATION_SERVICE);
        ultimoGuardado = leerUltimo();                      // 1.4.1: si Android reinició la app, no repite el mismo lugar
        NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
        NotificationChannel ch = new NotificationChannel(CANAL, "Registro del recorrido", NotificationManager.IMPORTANCE_LOW);
        ch.setDescription("Aviso fijo mientras FactuPOS GPS registra la ubicación");
        nm.createNotificationChannel(ch);
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        try {
            mostrar("Iniciando…");
        } catch (Exception e) {                           // Android no deja el aviso de ubicación sin el permiso
            Config.error(this, "Falta el permiso de ubicación");
            stopSelf();
            return START_NOT_STICKY;
        }
        if (!Config.activo(this) || Config.token(this).isEmpty() || !permisoUbicacion()) {
            detener();
            return START_NOT_STICKY;
        }
        Vigia.programar(this);                               // el despertador de 15 min (funciona en reposo profundo)
        if (intent != null && LATIDO.equals(intent.getAction())) latido();
        h.removeCallbacks(tic);
        h.post(tic);
        return START_STICKY;                              // si Android lo cierra, lo vuelve a levantar
    }

    private boolean permisoUbicacion() {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    /** Cada minuto: que el GPS siga pedido (si se apagó la ubicación y se volvió a prender) y ¿hay que mandar? */
    private final Runnable tic = new Runnable() {
        @Override
        public void run() {
            if (!Config.activo(RastreoService.this)) { detener(); return; }
            if (!pidiendo) pedirGps();
            intentarEnviar(false);
            Actualizar.revisar(RastreoService.this, false);   // cada 6 h: ¿hay versión nueva? se instala sola
            refrescarAviso();
            h.postDelayed(this, 60 * 1000);
        }
    };

    private void pedirGps() {
        if (pidiendo || !permisoUbicacion()) return;
        long ms = ahorro ? MS_AHORRO : Config.intervalo(this) * 1000L;
        float dist = 0f;                                 // la decisión de guardar la toma onLocationChanged (latido de 15 min)
        try {
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER))
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, ms, dist, this, Looper.getMainLooper());
            // la red (antenas/wifi) cubre donde el GPS no entra (dentro de un local); vale solo si el GPS no dio nada
            if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER))
                lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, ms, dist, this, Looper.getMainLooper());
            pidiendo = true;
        } catch (SecurityException e) {
            Config.error(this, "Falta el permiso de ubicación");
        }
    }

    /** Latido del Vigia: pide la ubicación de ESTE momento (aunque el GPS «duerma») y manda lo pendiente. */
    private void latido() {
        PowerManager.WakeLock wl = ((PowerManager) getSystemService(POWER_SERVICE)).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "factupos:latido");
        wl.acquire(45 * 1000);
        try {
            if (permisoUbicacion() && Build.VERSION.SDK_INT >= 30) {
                String prov = lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ? LocationManager.GPS_PROVIDER : LocationManager.NETWORK_PROVIDER;
                lm.getCurrentLocation(prov, null, getMainExecutor(), l -> { if (l != null) onLocationChanged(l); intentarEnviar(true); });
            }
        } catch (SecurityException ignored) {
        } finally {
            intentarEnviar(true);
        }
    }

    private void soltarGps() {
        if (!pidiendo) return;
        try { lm.removeUpdates(this); } catch (Exception ignored) { }
        pidiendo = false;
    }

    private void cambiarAhorro(boolean v) {
        if (ahorro == v) return;
        ahorro = v;
        soltarGps();
        pedirGps();
    }

    @Override
    public void onLocationChanged(Location l) {
        long ahora = System.currentTimeMillis();
        boolean esGps = LocationManager.GPS_PROVIDER.equals(l.getProvider());
        if (esGps) ultimoGps = ahora;
        else if (ahora - ultimoGps < 2L * Config.intervalo(this) * 1000L) return;   // hay GPS reciente: la red sobra
        if (l.hasAccuracy() && l.getAccuracy() > MAX_ACC) return;

        if (ultimoGuardado != null) {
            float d = l.distanceTo(ultimoGuardado);
            long dt = l.getTime() - ultimoGuardado.getTime();
            if (dt < Config.intervalo(this) * 800L) return;                           // no más seguido que el intervalo
            // 1.4.1: moverse = más que el error de LAS DOS lecturas juntas (bajo techo el GPS «tiembla» 12–20 m: el
            // 27-nov guardó 3 puntos en 4 min sin moverse con el umbral de una sola lectura). Nunca menos de 5 m.
            float errAhora = l.hasAccuracy() ? l.getAccuracy() : 0f, errAntes = ultimoGuardado.hasAccuracy() ? ultimoGuardado.getAccuracy() : 0f;
            float umbral = Math.max(M_MINIMO, errAhora + errAntes);
            boolean quieto = d < umbral;
            if (quieto) {
                if (quietoDesde == 0) quietoDesde = ahora;
                if (ahora - quietoDesde >= MS_QUIETO) cambiarAhorro(true);
                if (dt < MS_LATIDO_MIN) return;             // mismo lugar: no se guarda (solo el latido de cada ~15 min)
            } else {
                quietoDesde = 0;
                cambiarAhorro(false);
            }
        }
        // Dirección (dueño: «que vaya guardando los nombres de los lugares según el GPS»): cerca del último lugar buscado
        // se repite; si se movió más de 100 m se busca de nuevo en segundo plano y se le pone al punto después.
        boolean cerca = ultimoLugarEn != null && l.distanceTo(ultimoLugarEn) < M_LUGAR;
        long id = Cola.de(this).agregar(l.getTime(), l.getLatitude(), l.getLongitude(),
                l.hasAccuracy() ? l.getAccuracy() : null, l.hasSpeed() ? l.getSpeed() : null, bateria(), cerca ? ultimoLugar : null, cerca ? ultimoPais : null);
        if (!cerca) buscarLugar(id, l);
        ultimoGuardado = l;
        guardarUltimo(l);
        intentarEnviar(false);
        refrescarAviso();
        avisarPantalla();
    }

    /** Calle, barrio y ciudad del punto con el servicio de mapas del teléfono. Sin servicio o sin red: queda sin dirección. */
    private void buscarLugar(final long id, final Location l) {
        if (!Geocoder.isPresent()) return;
        ultimoLugarEn = l;                                   // no se vuelve a pedir para los puntos cercanos mientras busca
        buscandoLugarDesde = System.currentTimeMillis();
        final Context c = getApplicationContext();
        new Thread(() -> {
            try {
                @SuppressWarnings("deprecation")
                java.util.List<Address> r = new Geocoder(c, new java.util.Locale("es", "CR")).getFromLocation(l.getLatitude(), l.getLongitude(), 1);
                String txt = r == null || r.isEmpty() ? "" : texto(r.get(0));
                String pais = r == null || r.isEmpty() ? null : r.get(0).getCountryName();
                if (pais != null && pais.trim().isEmpty()) pais = null;
                ultimoLugar = txt.isEmpty() ? null : txt;    // sin dirección aquí: los cercanos tampoco heredan la de antes
                ultimoPais = pais;
                if (txt.isEmpty() && pais == null) return;
                Cola.de(c).ponerLugar(id, txt.isEmpty() ? null : txt, pais);
            } catch (Exception e) {
                ultimoLugarEn = null;                        // sin red: se intenta con el próximo punto
            } finally {
                buscandoLugarDesde = 0;
                h.post(() -> intentarEnviar(false));        // ya con la dirección puesta
            }
        }).start();
    }

    /** «Calle 33, Barrio Escalante, San José» — lo que haya, sin repetir y en 200 letras. El país va APARTE (1.3.0). */
    static String texto(Address a) {
        String[] partes = {a.getThoroughfare(), a.getSubLocality(), a.getLocality(), a.getSubAdminArea(), a.getAdminArea()};
        StringBuilder b = new StringBuilder();
        java.util.Set<String> ya = new java.util.HashSet<>();
        int n = 0;
        for (String p : partes) {
            if (p == null || p.trim().isEmpty() || !ya.add(p.trim().toLowerCase()) || n == 3) continue;
            if (b.length() > 0) b.append(", ");
            b.append(p.trim());
            n++;
        }
        if (b.length() == 0 && a.getMaxAddressLineIndex() >= 0 && a.getAddressLine(0) != null) b.append(a.getAddressLine(0));
        return b.length() > 200 ? b.substring(0, 200) : b.toString();
    }

    /** El último punto guardado, en el teléfono: sobrevive a que Android cierre y vuelva a abrir la app. */
    private void guardarUltimo(Location l) {
        getSharedPreferences("ultimo", MODE_PRIVATE).edit()
                .putLong("t", l.getTime()).putString("lat", String.valueOf(l.getLatitude())).putString("lon", String.valueOf(l.getLongitude()))
                .putFloat("acc", l.hasAccuracy() ? l.getAccuracy() : 0f).apply();
    }

    private Location leerUltimo() {
        android.content.SharedPreferences p = getSharedPreferences("ultimo", MODE_PRIVATE);
        if (!p.contains("t")) return null;
        Location l = new Location("guardado");
        l.setTime(p.getLong("t", 0));
        l.setLatitude(Double.parseDouble(p.getString("lat", "0")));
        l.setLongitude(Double.parseDouble(p.getString("lon", "0")));
        float acc = p.getFloat("acc", 0f);
        if (acc > 0) l.setAccuracy(acc);
        return l;
    }

    private Integer bateria() {
        try {
            int b = ((BatteryManager) getSystemService(BATTERY_SERVICE)).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);
            return b >= 0 && b <= 100 ? b : null;
        } catch (Exception e) { return null; }
    }

    /** Manda la cola de a lotes de 200. Sin «ahora», espera a juntar 10 puntos o 2 minutos (ahorra batería y datos). */
    void intentarEnviar(boolean ahora) {
        if (enviando) return;
        if (buscandoLugarDesde > 0 && System.currentTimeMillis() - buscandoLugarDesde < 15000) return;   // espera la dirección
        final Context c = this;
        int pend = Cola.de(c).pendientes();
        if (pend == 0) return;
        if (!ahora && pend < 10 && System.currentTimeMillis() - Config.ultimoEnvio(c) < 2 * 60 * 1000) return;
        enviando = true;
        new Thread(() -> {
            PowerManager.WakeLock wl = ((PowerManager) getSystemService(POWER_SERVICE)).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "factupos:gps");
            wl.acquire(60 * 1000);
            try { enviarCola(c); } finally {
                wl.release();
                enviando = false;
                h.post(() -> { refrescarAviso(); avisarPantalla(); });
            }
        }).start();
    }

    /** Manda TODO lo pendiente. Lo usa también el botón «Enviar ahora». → mensaje de error o "" si quedó todo. */
    static String enviarCola(Context c) {
        try {
            for (int vuelta = 0; vuelta < 50; vuelta++) {
                Object[] l = Cola.de(c).lote(200);
                JSONArray puntos = (JSONArray) l[0];
                if (puntos.length() == 0) { Config.error(c, ""); return ""; }
                JSONObject cuerpo = new JSONObject();
                cuerpo.put("accion", "puntos");
                cuerpo.put("puntos", puntos);
                cuerpo.put("diag", Diag.texto(c));              // versión, permisos y pendientes: se ve en Tokens GPS
                Api.Resp r = Api.post(Config.token(c), cuerpo);
                if (r.ok()) {
                    Cola.de(c).borrarHasta((Long) l[1]);
                    Config.ultimoEnvio(c, System.currentTimeMillis());
                    Config.sumarEnviados(c, puntos.length());
                    continue;
                }
                if (r.codigo == 401) {                      // token anulado o usuario inactivo: se deja de registrar
                    Config.error(c, r.error());
                    Config.activo(c, false);
                    parar(c);
                        } else {
                    Config.error(c, r.error() + " — se reintenta solo");
                }
                return r.error();
            }
            return "";
        } catch (Exception e) {
            return e.getMessage() == null ? "Error" : e.getMessage();
        }
    }

    private void refrescarAviso() {
        String txt = "Registrando el recorrido" + (ahorro ? " · quieto, ahorrando batería" : "");
        int pend = Cola.de(this).pendientes();
        if (pend > 0) txt += " · " + pend + " por enviar";
        mostrar(txt);
    }

    private void mostrar(String txt) {
        PendingIntent abrir = PendingIntent.getActivity(this, 0, new Intent(this, MainActivity.class),
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
        Notification n = new Notification.Builder(this, CANAL)
                .setSmallIcon(R.drawable.ic_pin)
                .setContentTitle("FactuPOS GPS · " + Config.usuario(this))
                .setContentText(txt)
                .setOngoing(true)
                .setContentIntent(abrir)
                .build();
        if (Build.VERSION.SDK_INT >= 29) startForeground(NOTIF, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION);
        else startForeground(NOTIF, n);
    }

    private void detener() {
        Vigia.cancelar(this);
        h.removeCallbacks(tic);
        soltarGps();
        stopForeground(STOP_FOREGROUND_REMOVE);
        stopSelf();
        avisarPantalla();
    }

    @Override
    public void onDestroy() {
        h.removeCallbacks(tic);
        soltarGps();
        super.onDestroy();
    }

    // si el agente apaga y vuelve a prender la ubicación del teléfono, se vuelve a pedir
    @Override public void onProviderEnabled(String p) { soltarGps(); pedirGps(); }
    @Override public void onProviderDisabled(String p) { }
    @Override public void onStatusChanged(String p, int s, Bundle b) { }
    @Override public IBinder onBind(Intent i) { return null; }
}
