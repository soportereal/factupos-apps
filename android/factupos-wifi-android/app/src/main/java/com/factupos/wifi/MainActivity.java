package com.factupos.wifi;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.ServiceConnection;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.nio.charset.StandardCharsets;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import rikka.shizuku.Shizuku;

/**
 * FactuPOS Wi-Fi (#4129). Una sola pantalla:
 *   1) Shizuku: si falta instalarlo, iniciarlo o darle permiso, lo dice y da el botón;
 *   2) nombre y clave de la red;
 *   3) Encender / Apagar la Zona Wi-Fi (Android hace el DHCP y el NAT hacia los datos móviles);
 *   4) los equipos conectados.
 * Dueño (3-dic-2026): «los demás teléfonos se pueden conectar a esa señal y obtener internet». El teléfono es un
 * Honor (no se puede rootear), por eso los permisos de sistema los presta Shizuku (decisión del dueño: camino 2A).
 * Toda la pantalla se arma en código (sin librerías), como FactuPOS GPS y FactuPOS SMS.
 */
public class MainActivity extends Activity {

    static final int AZUL = 0xFF1A4D80, VERDE = 0xFF16A34A, AMBAR = 0xFFB45309, GRIS = 0xFF64748B, ROJO = 0xFFDC2626,
            FONDO = 0xFFEEF3FA, TEXTO = 0xFF0F172A;
    static final String SHIZUKU_PAQUETE = "moe.shizuku.privileged.api";
    static final int PIDE_SHIZUKU = 41;
    static final int AP_ENCENDIDA = 13, AP_ENCENDIENDO = 12, AP_APAGANDO = 10;   // WifiManager.WIFI_AP_STATE_*

    private final Handler ui = new Handler(Looper.getMainLooper());
    private final ExecutorService fondo = Executors.newSingleThreadExecutor();
    private volatile IServicioShell servicio;
    private Shizuku.UserServiceArgs argsServicio;
    private boolean ocupado = false, visible = false;

    private TextView tvShizuku, tvEstado, tvConectados, tvDatos, tvTrafico, tvProxy;
    private LinearLayout listaRegistro;
    private volatile Registro.Lectura ultima;      // 1.0.2: lo último leído del sistema por Shizuku
    private Button btShizuku, btEncender, btActualizar;   // 1.0.3: permiso para actualizarse sola
    private EditText etNombre, etClave;
    private LinearLayout lista;

    // ───────────────────────────── ciclo de vida ─────────────────────────────

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(AZUL);
        armar();
        argsServicio = new Shizuku.UserServiceArgs(new ComponentName(getPackageName(), ServicioShell.class.getName()))
                .daemon(true).processNameSuffix("servicio").debuggable(false).version((int) Actualizar.instalada(this));
        Shizuku.addBinderReceivedListenerSticky(alLlegarShizuku);
        Shizuku.addBinderDeadListener(alMorirShizuku);
        Shizuku.addRequestPermissionResultListener(alResponderPermiso);
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
            requestPermissions(new String[]{android.Manifest.permission.POST_NOTIFICATIONS}, 42);
    }

    @Override
    protected void onResume() {
        super.onResume();
        Actualizar.marcarAbierta(this, true);              // #4129: si se actualiza estando abierta, se vuelve a abrir
        if (Actualizar.exigir(this)) return;               // #4129: requisito — sin permiso para actualizarse sola no se usa
        visible = true;
        Actualizar.revisar(this, true);
        conectarServicio();
        refrescar();
    }

    @Override
    protected void onPause() {
        Actualizar.marcarAbierta(this, false);
        visible = false;
        ui.removeCallbacks(tic);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        Shizuku.removeBinderReceivedListener(alLlegarShizuku);
        Shizuku.removeBinderDeadListener(alMorirShizuku);
        Shizuku.removeRequestPermissionResultListener(alResponderPermiso);
        try { if (Shizuku.pingBinder()) Shizuku.unbindUserService(argsServicio, conexion, false); } catch (Throwable ignored) { }
        fondo.shutdownNow();
        super.onDestroy();
    }

    private final Shizuku.OnBinderReceivedListener alLlegarShizuku = () -> ui.post(() -> { conectarServicio(); refrescar(); });
    private final Shizuku.OnBinderDeadListener alMorirShizuku = () -> ui.post(() -> { servicio = null; refrescar(); });
    private final Shizuku.OnRequestPermissionResultListener alResponderPermiso = (codigo, resultado) -> ui.post(() -> { conectarServicio(); refrescar(); });

    private final ServiceConnection conexion = new ServiceConnection() {
        @Override
        public void onServiceConnected(ComponentName n, IBinder b) {
            if (b != null && b.pingBinder()) servicio = IServicioShell.Stub.asInterface(b);
            ui.post(MainActivity.this::refrescar);
        }

        @Override
        public void onServiceDisconnected(ComponentName n) {
            servicio = null;
            ui.post(MainActivity.this::refrescar);
        }
    };

    private final Runnable tic = this::refrescar;

    // ───────────────────────────── Shizuku ─────────────────────────────

    enum EstadoShizuku { SIN_INSTALAR, DETENIDO, SIN_PERMISO, CONECTANDO, LISTO }

    private EstadoShizuku estadoShizuku() {
        boolean instalado;
        try { getPackageManager().getPackageInfo(SHIZUKU_PAQUETE, 0); instalado = true; } catch (Exception e) { instalado = false; }
        boolean vivo = false;
        try { vivo = Shizuku.pingBinder(); } catch (Throwable ignored) { }
        if (!vivo) return instalado ? EstadoShizuku.DETENIDO : EstadoShizuku.SIN_INSTALAR;
        try { if (Shizuku.checkSelfPermission() != PackageManager.PERMISSION_GRANTED) return EstadoShizuku.SIN_PERMISO; }
        catch (Throwable t) { return EstadoShizuku.SIN_PERMISO; }
        return servicio == null ? EstadoShizuku.CONECTANDO : EstadoShizuku.LISTO;
    }

    private void conectarServicio() {
        try {
            if (servicio == null && Shizuku.pingBinder() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED)
                Shizuku.bindUserService(argsServicio, conexion);
        } catch (Throwable ignored) { }
    }

    private void accionShizuku() {
        switch (estadoShizuku()) {
            case SIN_INSTALAR:
                try { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + SHIZUKU_PAQUETE))); }
                catch (Exception e) { startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + SHIZUKU_PAQUETE))); }
                break;
            case DETENIDO:
                Intent i = getPackageManager().getLaunchIntentForPackage(SHIZUKU_PAQUETE);
                if (i != null) startActivity(i);
                break;
            case SIN_PERMISO:
                try { Shizuku.requestPermission(PIDE_SHIZUKU); } catch (Throwable t) { aviso("No se pudo pedir el permiso: " + t.getMessage()); }
                break;
            default:
                conectarServicio();
        }
    }

    // ───────────────────────────── estado de la Zona Wi-Fi ─────────────────────────────

    /** Estado de la Zona Wi-Fi según el aviso «pegajoso» que manda Android (no hace falta permiso). */
    private int estadoAp() {
        Intent i = pegajoso("android.net.wifi.WIFI_AP_STATE_CHANGED");
        return i == null ? -1 : i.getIntExtra("wifi_state", -1);
    }

    /** Las interfaces que están compartiendo internet ahora (ej. «wlan1», «ap0»). */
    private List<String> interfacesCompartiendo() {
        Intent i = pegajoso("android.net.conn.TETHER_STATE_CHANGED");
        ArrayList<String> a = i == null ? null : i.getStringArrayListExtra("tetherArray");
        return a == null ? new ArrayList<>() : a;
    }

    private Intent pegajoso(String accion) {
        try {
            IntentFilter f = new IntentFilter(accion);
            return Build.VERSION.SDK_INT >= 33 ? registerReceiver(null, f, Context.RECEIVER_EXPORTED) : registerReceiver(null, f);
        } catch (Throwable t) { return null; }
    }

    /** Qué internet se está compartiendo (el que usa el propio teléfono). */
    private String datosQueComparte() {
        try {
            ConnectivityManager cm = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);
            Network n = cm.getActiveNetwork();
            NetworkCapabilities c = n == null ? null : cm.getNetworkCapabilities(n);
            if (c == null) return null;
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR)) return "Datos móviles";
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) return "Wi-Fi de otra red";
            if (c.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)) return "Cable de red";
            return "Otra conexión";
        } catch (Throwable t) { return null; }
    }

    // ───────────────────────────── refrescar ─────────────────────────────

    private void refrescar() {
        ui.removeCallbacks(tic);
        EstadoShizuku es = estadoShizuku();
        switch (es) {
            case SIN_INSTALAR:
                pintarShizuku(ROJO, "Falta instalar Shizuku. Es gratis y le presta a esta app los permisos para manejar la Zona Wi-Fi, sin root.", "Instalar Shizuku");
                break;
            case DETENIDO:
                pintarShizuku(AMBAR, "Shizuku está apagado (pasa cada vez que el teléfono se reinicia). Ábralo y toque «Iniciar» en «Iniciar con depuración inalámbrica».", "Abrir Shizuku");
                break;
            case SIN_PERMISO:
                pintarShizuku(AMBAR, "Shizuku está encendido pero esta app todavía no tiene permiso.", "Dar permiso");
                break;
            case CONECTANDO:
                pintarShizuku(GRIS, "Conectando con Shizuku…", null);
                break;
            default:
                pintarShizuku(VERDE, "✓ Shizuku listo", null);
        }

        btActualizar.setVisibility(Actualizar.puedeInstalar(this) ? View.GONE : View.VISIBLE);

        final IServicioShell s = servicio;
        if (s != null && es == EstadoShizuku.LISTO) {
            // 1.0.2: el estado se le PREGUNTA al sistema (el Honor no manda el aviso de Android que leía la 1.0.1)
            fondo.execute(() -> {
                Registro.Lectura l;
                try { l = Registro.Lectura.de(s.estado()); } catch (Throwable t) { l = lecturaAviso(); }
                Registro.anotar(this, l);
                final Registro.Lectura fl = l;
                ui.post(() -> pintar(fl, EstadoShizuku.LISTO));
            });
        } else {
            pintar(lecturaAviso(), es);
        }
        if (visible) ui.postDelayed(tic, 4000);
    }

    /** Sin Shizuku: lo que diga el aviso «pegajoso» de Android (en algunos teléfonos no llega). */
    private Registro.Lectura lecturaAviso() {
        Registro.Lectura l = new Registro.Lectura();
        l.ap = estadoAp();
        l.ifaces = interfacesCompartiendo();
        return l;
    }

    private void pintar(Registro.Lectura l, EstadoShizuku es) {
        ultima = l;
        boolean encendida = l.encendida();
        String datos = datosQueComparte();
        if (l.ap == AP_ENCENDIENDO) tvEstado.setText("Encendiendo…");
        else if (l.ap == AP_APAGANDO) tvEstado.setText("Apagando…");
        else tvEstado.setText(encendida ? "● Zona Wi-Fi ENCENDIDA" : "○ Zona Wi-Fi apagada");
        tvEstado.setTextColor(encendida ? VERDE : GRIS);
        tvDatos.setText(datos == null ? "⚠ Este teléfono no tiene internet ahora: encienda los datos móviles."
                : "Comparte: " + datos);
        tvDatos.setTextColor(datos == null ? ROJO : GRIS);
        ProxyServer px = ProxyServer.obtener();
        // 1.1.4: los números salen del proxy de shell (el de verdad); si no hay, del de la app
        ProxyServer.Resumen rs = l.proxy;
        long baja = rs != null ? rs.baja : px.bajadaTotal.get(), sube = rs != null ? rs.sube : px.subidaTotal.get();
        long abiertas = rs != null ? rs.abiertas : px.abiertas.get(), recibidas = rs != null ? rs.recibidas : px.recibidas.get();
        String ultimo = rs != null ? rs.ultimo : px.ultimoEquipo;
        long ultimaVez = rs != null ? rs.ultimaVez : px.ultimaVez;
        boolean anda = rs != null ? rs.corriendo : px.corriendo();
        String errPx = rs != null ? (rs.error.isEmpty() ? null : rs.error) : px.error;
        tvTrafico.setVisibility(encendida ? View.VISIBLE : View.GONE);
        tvTrafico.setText("Por la app: ↓ Bajada " + Registro.bytes(baja) + "   ·   ↑ Subida " + Registro.bytes(sube)
                + "\nConexiones abiertas: " + abiertas
                + "\nPedidos de otros equipos: " + recibidas
                + (recibidas == 0 ? "  (ningún equipo ha llegado todavía al proxy)"
                   : "  · último: " + ultimo + ", hace " + Math.max(0, (System.currentTimeMillis() - ultimaVez) / 1000) + " s"));
        String ipZona = l.ipZona != null && !l.ipZona.isEmpty() ? l.ipZona : ipDeLaZona(l.ifaces);
        String modo = prefs().getString("modo", "");
        tvProxy.setText(!encendida ? "Al encender la Zona Wi-Fi, acá sale lo que hay que anotar en cada equipo."
                : (anda ? "✓ Proxy andando" + (rs != null ? " (con Shizuku)" : " (solo la app)") : "✗ El proxy no arrancó" + (errPx != null ? ": " + errPx : ""))
                // 1.1.7: con el NOMBRE el equipo sigue andando aunque cambie la IP: la app le dice cuál es (NombreLocal).
                + "\n\nEn CADA equipo, una sola vez, en la red «" + etNombre.getText() + "» (proxy MANUAL):"
                + "\n   Servidor:  " + NombreLocal.NOMBRE
                + "\n   Puerto:    " + ProxyServer.PUERTO
                + "\n   (con el nombre sigue andando aunque cambie la IP: la app le dice dónde está)"
                + (rs != null && !rs.nombre.isEmpty() ? "\n   Nombre: " + (rs.nombreAnda ? "✓ " : "") + rs.nombre : "")
                + "\n\nSi un equipo no encuentra el nombre, con la IP de hoy:"
                + "\n   Servidor:  " + (ipZona == null ? "(la IP del router de esta red)" : ipZona) + "   Puerto: " + ProxyServer.PUERTO
                + "\n\niPhone: Ajustes › Wi-Fi › (i) de la red › Configurar proxy › Manual."
                + "\nAndroid: Wi-Fi › mantener la red › Modificar › Opciones avanzadas › Proxy › Manual (o Configuración automática + URL)."
                + (modo.contains("LOCAL") ? "\n\n🔒 Sin el proxy anotado no hay internet: todo pasa por esta app."
                   : modo.isEmpty() ? "" : "\n\n⚠ Este teléfono no aceptó el modo «solo por la app»: sin el proxy puede haber salida directa.")
                + "\n\n" + textoPantallaBloqueada());
        tvProxy.setTextColor(!encendida ? GRIS : anda ? TEXTO : ROJO);

        boolean listo = es == EstadoShizuku.LISTO && !ocupado;
        btEncender.setEnabled(listo);
        btEncender.setText(ocupado ? "Un momento…" : encendida ? "Apagar" : "Encender");
        fondoBoton(btEncender, !listo ? GRIS : encendida ? ROJO : VERDE);

        if (encendida && es == EstadoShizuku.LISTO) {
            MonitorService.arrancar(this);
            pintarConectados(l.clientes, null);
        } else {
            pintarConectados(null, encendida ? "Para ver los equipos conectados hace falta Shizuku." : "La Zona Wi-Fi está apagada.");
        }
        pintarRegistro(l);
    }

    /** La IPv4 del teléfono en la Zona Wi-Fi (la que se anota como servidor del proxy). */
    static String ipDeLaZona(List<String> ifaces) {
        try {
            for (String n : ifaces) {
                java.net.NetworkInterface ni = java.net.NetworkInterface.getByName(n);
                if (ni == null) continue;
                for (java.net.InterfaceAddress a : ni.getInterfaceAddresses())
                    if (a.getAddress() instanceof java.net.Inet4Address) return a.getAddress().getHostAddress();
            }
        } catch (Throwable ignored) { }
        return null;
    }

    private void pintarShizuku(int color, String texto, String boton) {
        tvShizuku.setText(texto);
        tvShizuku.setTextColor(color);
        btShizuku.setVisibility(boton == null ? View.GONE : View.VISIBLE);
        if (boton != null) btShizuku.setText(boton);
    }

    private void pintarConectados(List<String[]> equipos, String mensaje) {
        lista.removeAllViews();
        if (equipos == null) {
            tvConectados.setText("Equipos conectados");
            lista.addView(texto(mensaje, 14, GRIS, false));
            return;
        }
        tvConectados.setText("Equipos conectados (" + equipos.size() + ")");
        if (equipos.isEmpty()) lista.addView(texto("Todavía no se ha conectado ningún equipo.", 14, GRIS, false));
        for (final String[] e : equipos) {
            String nombre = Registro.nombre(this, e[0]);
            TextView t = texto("📱 " + (nombre.isEmpty() ? "Sin nombre" : nombre) + "\n     MAC " + e[0]
                    + (e[1].isEmpty() ? "" : "   ·   IP " + e[1]), 14, TEXTO, false);
            t.setPadding(0, dp(5), 0, dp(5));
            t.setOnClickListener(v -> ponerNombre(e[0], nombre));
            lista.addView(t);
        }
        lista.addView(texto("Toque un equipo para ponerle nombre.", 12, GRIS, false));
    }

    /** 1.0.2: todos los equipos que se han conectado alguna vez, por MAC. */
    private void pintarRegistro(Registro.Lectura l) {
        listaRegistro.removeAllViews();
        List<Registro.Equipo> eq = Registro.lista(this, l);
        if (eq.isEmpty()) { listaRegistro.addView(texto("Todavía no hay equipos registrados.", 14, GRIS, false)); return; }
        java.text.SimpleDateFormat f = new java.text.SimpleDateFormat("dd/MM/yy HH:mm", java.util.Locale.getDefault());
        for (final Registro.Equipo e : eq) {
            String linea = (e.conectado ? "🟢 " : "⚪ ") + (e.nombre.isEmpty() ? "Sin nombre" : e.nombre)
                    + "\n     MAC " + e.mac + (e.ip.isEmpty() ? "" : "   ·   IP " + e.ip)
                    + "\n     Primera vez " + f.format(new java.util.Date(e.primera))
                    + "   ·   Última " + f.format(new java.util.Date(e.ultima))
                    + "\n     Se ha conectado " + e.veces + (e.veces == 1 ? " vez" : " veces")
                    + "\n     ↓ Bajada " + Registro.bytes(e.baja) + "   ·   ↑ Subida " + Registro.bytes(e.sube);
            TextView t = texto(linea, 13, TEXTO, false);
            t.setPadding(0, dp(6), 0, dp(6));
            t.setOnClickListener(v -> ponerNombre(e.mac, e.nombre));
            listaRegistro.addView(t);
        }
    }

    private void ponerNombre(final String mac, String actual) {
        final EditText et = new EditText(this);
        et.setSingleLine(true);
        et.setText(actual);
        et.setHint("Ej.: Celular de Ana");
        new AlertDialog.Builder(this).setTitle("Nombre del equipo").setMessage("MAC " + mac).setView(et)
                .setPositiveButton("Guardar", (d, w) -> { Registro.nombrar(this, mac, et.getText().toString()); refrescar(); })
                .setNegativeButton("Cancelar", null).show();
    }

    // ───────────────────────────── acciones ─────────────────────────────

    private void encenderApagar() {
        final IServicioShell s = servicio;
        if (s == null || ocupado) return;
        final boolean encendida = ultima != null ? ultima.encendida() : estadoAp() == AP_ENCENDIDA;
        final String nombre = etNombre.getText().toString().trim();
        final String clave = etClave.getText().toString();
        if (!encendida) {
            String problema = validar(nombre, clave);
            if (problema != null) { aviso(problema); return; }
            prefs().edit().putString("nombre", nombre).putString("clave", clave).apply();
        }
        ocupado = true;
        refrescar();
        fondo.execute(() -> {
            String r;
            try { r = encendida ? s.apagar() : s.encender(nombre, clave); }
            catch (Throwable t) { r = "Se perdió la conexión con Shizuku: " + t.getMessage(); }
            final String res = r;
            ui.post(() -> {
                ocupado = false;
                if (res.startsWith("OK")) {
                    if (encendida) {
                        MonitorService.detener(this);
                        aviso("Zona Wi-Fi apagada");
                    } else {
                        prefs().edit().putString("modo", res).apply();
                        MonitorService.arrancar(this);
                        if (res.contains("LOCAL")) aviso("Zona Wi-Fi encendida: «" + nombre + "». Todo pasa por el proxy de la app.");
                        else mostrar("Encendida, pero con salida directa",
                                "Este teléfono no aceptó el modo «solo por la app». Los equipos que NO tengan el proxy anotado "
                                + "pueden intentar navegar directo, sin pasar por la app.\n\nToque «Diagnóstico» y mándelo a soporte.");
                    }
                }
                else mostrar("No se pudo", res + "\n\nSi sigue fallando, toque «Diagnóstico» y mándele el texto a soporte.");
                refrescar();
            });
        });
    }

    static String validar(String nombre, String clave) {
        int bytes = nombre.getBytes(StandardCharsets.UTF_8).length;
        if (bytes == 0) return "Escriba el nombre de la red.";
        if (bytes > 32) return "El nombre de la red es muy largo (máximo 32 letras).";
        if (clave.length() < 8) return "La clave tiene que tener al menos 8 caracteres.";
        if (clave.length() > 63) return "La clave es muy larga (máximo 63 caracteres).";
        for (char c : clave.toCharArray()) if (c < 32 || c > 126) return "La clave solo puede llevar letras sin tilde, números y signos comunes.";
        return null;
    }

    static String claveNueva() {
        String letras = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
        SecureRandom r = new SecureRandom();
        StringBuilder s = new StringBuilder();
        for (int i = 0; i < 10; i++) s.append(letras.charAt(r.nextInt(letras.length())));
        return s.toString();
    }

    /**
     * 1.1.2 (#4129): ¿la app sale a internet? ¿el proxy contesta por la IP de la Zona y llega afuera?
     * Separa «el teléfono le bloquea internet a la app» de «el iPhone no llega al proxy».
     */
    private String pruebaProxy(String ipZona) {
        StringBuilder r = new StringBuilder("── Prueba del proxy ──\n");
        try {
            java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(Actualizar.URL_CATALOGO).openConnection();
            c.setConnectTimeout(10000); c.setReadTimeout(10000);
            r.append("Internet de la app: ").append(c.getResponseCode() == 200 ? "OK" : "FALLA (" + c.getResponseCode() + ")");
            c.disconnect();
        } catch (Throwable t) { r.append("Internet de la app: FALLA (").append(t.getMessage()).append(")"); }
        r.append("\n");
        for (String ip : ipZona == null || ipZona.isEmpty() ? new String[]{"127.0.0.1"} : new String[]{"127.0.0.1", ipZona}) {
            try (java.net.Socket k = new java.net.Socket()) {
                k.connect(new java.net.InetSocketAddress(ip, ProxyServer.PUERTO), 5000);
                k.setSoTimeout(15000);
                k.getOutputStream().write("CONNECT soportereal.com:443 HTTP/1.1\r\nHost: soportereal.com:443\r\n\r\n".getBytes());
                byte[] b = new byte[64];
                int n = k.getInputStream().read(b);
                String l = n > 0 ? new String(b, 0, n).split("\r\n")[0] : "(sin respuesta)";
                r.append("Proxy por ").append(ip).append(": ").append(l.contains(" 200 ") ? "OK" : "FALLA (" + l + ")").append("\n");
            } catch (Throwable t) { r.append("Proxy por ").append(ip).append(": FALLA (").append(t.getMessage()).append(")\n"); }
        }
        try {
            ProxyServer.Resumen rs = ProxyServer.Resumen.de(new org.json.JSONObject(servicio.proxy(false)));
            r.append("Proxy de shell: ").append(rs.corriendo ? "andando" : "NO anda " + rs.error)
             .append(" · pedidos de otros equipos: ").append(rs.recibidas).append(rs.ultimo.isEmpty() ? "" : " · último " + rs.ultimo).append("\n");
        } catch (Throwable t) { r.append("Proxy de shell: ERROR ").append(t.getMessage()).append("\n"); }
        return r.toString();
    }

    private void diagnostico() {
        final IServicioShell s = servicio;
        if (s == null) {
            mostrar("Diagnóstico", "Shizuku no está listo: " + estadoShizuku() + "\nAndroid " + Build.VERSION.RELEASE + " · " + Build.MANUFACTURER + " " + Build.MODEL);
            return;
        }
        aviso("Revisando…");
        fondo.execute(() -> {
            String d;
            try { d = s.diagnostico(); } catch (Throwable t) { d = "ERROR: " + t.getMessage(); }
            String ipZona = null;
            try { ipZona = Registro.Lectura.de(s.estado()).ipZona; } catch (Throwable ignored) { }
            d = "FactuPOS Wi-Fi " + version() + "\nIP de la Zona (servidor del proxy): " + ipZona + "\n" + pruebaProxy(ipZona) + "\nEstado Zona Wi-Fi: " + estadoAp() + " · compartiendo por: " + interfacesCompartiendo() + "\n" + d;
            final String texto = d;
            ui.post(() -> mostrar("Diagnóstico", texto));
        });
    }

    // ───────────────────────────── pantalla ─────────────────────────────

    private void armar() {
        ScrollView sv = new ScrollView(this);
        sv.setFitsSystemWindows(true);          // targetSdk 35 dibuja de borde a borde: que no quede bajo la barra
        sv.setBackgroundColor(FONDO);
        LinearLayout raiz = new LinearLayout(this);
        raiz.setOrientation(LinearLayout.VERTICAL);
        sv.addView(raiz);
        setContentView(sv);

        LinearLayout cab = new LinearLayout(this);
        cab.setOrientation(LinearLayout.VERTICAL);
        cab.setBackgroundColor(AZUL);
        cab.setPadding(dp(20), dp(18), dp(20), dp(18));
        cab.addView(texto("FactuPOS Wi-Fi  v" + version(), 22, 0xFFFFFFFF, true));
        cab.addView(texto("Comparte el internet de este teléfono por Wi-Fi", 14, 0xFFDBEAFE, false));
        raiz.addView(cab);

        // 1) Shizuku
        LinearLayout c1 = tarjeta(raiz);
        tvShizuku = texto("", 15, GRIS, false);
        c1.addView(tvShizuku);
        btShizuku = boton("", AZUL);
        btShizuku.setOnClickListener(v -> accionShizuku());
        c1.addView(btShizuku);

        // 1.0.3: el permiso para que se actualice SOLA (igual que FactuPOS GPS). Se ve solo mientras falte.
        btActualizar = boton("⚠ Permitir que se actualice sola", AMBAR);
        btActualizar.setOnClickListener(v -> {
            try { startActivity(Actualizar.pantallaPermiso(this)); } catch (Exception e) { aviso("Ajustes › Apps › FactuPOS Wi-Fi › Instalar apps desconocidas"); }
        });
        c1.addView(btActualizar);

        // 2) Nombre y clave
        LinearLayout c2 = tarjeta(raiz);
        c2.addView(texto("Nombre de la red", 13, GRIS, true));
        etNombre = campo(prefs().getString("nombre", "FactuPOS Wi-Fi"), false);
        c2.addView(etNombre);
        c2.addView(texto("Clave (mínimo 8 caracteres)", 13, GRIS, true));
        String guardada = prefs().getString("clave", "");
        if (guardada.isEmpty()) { guardada = claveNueva(); prefs().edit().putString("clave", guardada).apply(); }
        etClave = campo(guardada, true);
        c2.addView(etClave);
        LinearLayout fila = new LinearLayout(this);
        fila.setGravity(Gravity.CENTER_VERTICAL);
        CheckBox ver = new CheckBox(this);
        ver.setText("Ver clave");
        ver.setOnCheckedChangeListener((x, si) -> {
            etClave.setInputType(InputType.TYPE_CLASS_TEXT | (si ? InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD : InputType.TYPE_TEXT_VARIATION_PASSWORD));
            etClave.setSelection(etClave.getText().length());
        });
        fila.addView(ver, new LinearLayout.LayoutParams(0, -2, 1));
        Button gen = boton("Clave nueva", GRIS);
        gen.setOnClickListener(v -> { etClave.setText(claveNueva()); ver.setChecked(true); });
        fila.addView(gen);
        c2.addView(fila);
        c2.addView(texto("Si cambia el nombre o la clave con la Zona Wi-Fi encendida: Apagar y volver a Encender.", 12, GRIS, false));

        // 3) Encender / Apagar
        LinearLayout c3 = tarjeta(raiz);
        tvEstado = texto("", 18, GRIS, true);
        c3.addView(tvEstado);
        tvDatos = texto("", 13, GRIS, false);
        c3.addView(tvDatos);
        tvTrafico = texto("", 14, AZUL, true);
        tvTrafico.setVisibility(View.GONE);
        c3.addView(tvTrafico);
                btEncender = boton("Encender", VERDE);
        btEncender.setTextSize(18);
        btEncender.setMinHeight(dp(56));
        btEncender.setOnClickListener(v -> encenderApagar());
        c3.addView(btEncender);

        // 3b) Proxy (1.1.0): lo que hay que anotar en cada equipo
        LinearLayout cP = tarjeta(raiz);
        cP.addView(texto("Proxy de la app", 16, TEXTO, true));
        tvProxy = texto("", 14, GRIS, false);
        tvProxy.setTypeface(android.graphics.Typeface.MONOSPACE);
        cP.addView(tvProxy);

        // 4) Conectados
        LinearLayout c4 = tarjeta(raiz);
        tvConectados = texto("Equipos conectados", 16, TEXTO, true);
        c4.addView(tvConectados);
        lista = new LinearLayout(this);
        lista.setOrientation(LinearLayout.VERTICAL);
        lista.setPadding(0, dp(6), 0, 0);
        c4.addView(lista);

        // 5) Registro de equipos (1.0.2)
        LinearLayout c5 = tarjeta(raiz);
        c5.addView(texto("Registro de equipos", 16, TEXTO, true));
        c5.addView(texto("Todos los que se han conectado, por su MAC. Se anota también con la app cerrada mientras la Zona Wi-Fi esté encendida.", 12, GRIS, false));
        listaRegistro = new LinearLayout(this);
        listaRegistro.setOrientation(LinearLayout.VERTICAL);
        listaRegistro.setPadding(0, dp(6), 0, 0);
        c5.addView(listaRegistro);
        Button borrar = boton("Borrar registro", GRIS);
        borrar.setOnClickListener(v -> new AlertDialog.Builder(this).setTitle("Borrar registro")
                .setMessage("Se borran todos los equipos anotados y sus nombres.")
                .setPositiveButton("Borrar", (d, w) -> { Registro.borrar(this); refrescar(); })
                .setNegativeButton("Cancelar", null).show());
        c5.addView(borrar);

        // Pie
        LinearLayout pie = new LinearLayout(this);
        pie.setGravity(Gravity.CENTER_VERTICAL);
        pie.setPadding(dp(20), dp(8), dp(20), dp(24));
        pie.addView(texto("Versión " + version(), 12, GRIS, false), new LinearLayout.LayoutParams(0, -2, 1));
        Button diag = boton("Diagnóstico", GRIS);
        diag.setOnClickListener(v -> diagnostico());
        pie.addView(diag);
        raiz.addView(pie);
    }

    private LinearLayout tarjeta(LinearLayout raiz) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(16), dp(14), dp(16), dp(14));
        GradientDrawable g = new GradientDrawable();
        g.setColor(0xFFFFFFFF);
        g.setCornerRadius(dp(12));
        c.setBackground(g);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.setMargins(dp(14), dp(12), dp(14), 0);
        raiz.addView(c, lp);
        return c;
    }

    private TextView texto(String s, int sp, int color, boolean negrita) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        if (negrita) t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, dp(2), 0, dp(2));
        return t;
    }

    private EditText campo(String valor, boolean clave) {
        EditText e = new EditText(this);
        e.setSingleLine(true);
        e.setText(valor);
        e.setTextColor(TEXTO);
        e.setInputType(InputType.TYPE_CLASS_TEXT | (clave ? InputType.TYPE_TEXT_VARIATION_PASSWORD : 0));
        return e;
    }

    private Button boton(String s, int color) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setTextColor(0xFFFFFFFF);
        fondoBoton(b, color);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.setMargins(0, dp(8), 0, 0);
        b.setLayoutParams(lp);
        return b;
    }

    private void fondoBoton(Button b, int color) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(8));
        b.setBackground(g);
        b.setPadding(dp(16), dp(8), dp(16), dp(8));
    }

    private void mostrar(String titulo, String texto) {
        new AlertDialog.Builder(this).setTitle(titulo).setMessage(texto)
                .setPositiveButton("Cerrar", null)
                .setNeutralButton("Copiar", (d, w) -> {
                    ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
                    cm.setPrimaryClip(ClipData.newPlainText("FactuPOS Wi-Fi", texto));
                    aviso("Copiado");
                }).show();
    }

    private void aviso(String s) { Toast.makeText(this, s, Toast.LENGTH_LONG).show(); }

    /** 1.1.8 (#4162): ¿sigue andando con la pantalla bloqueada? Ahorro de batería + lo que atendió la última vez bloqueada. */
    private String textoPantallaBloqueada() {
        boolean libre = false;
        try { libre = ((android.os.PowerManager) getSystemService(POWER_SERVICE)).isIgnoringBatteryOptimizations(getPackageName()); }
        catch (Throwable ignored) { }
        StringBuilder t = new StringBuilder("🔒 Pantalla bloqueada: ")
                .append(libre ? "✓ sin ahorro de batería (sigue andando)" : "⚠ el ahorro de batería puede cortarla");
        SharedPreferences p = prefs();
        long hasta = p.getLong("bloq_hasta", 0);
        if (hasta == 0) t.append("\n   Prueba: bloquee este teléfono y navegue un rato desde otro equipo.");
        else {
            java.text.SimpleDateFormat f = new java.text.SimpleDateFormat("d/M HH:mm", java.util.Locale.getDefault());
            t.append("\n   Última vez bloqueada (").append(f.format(new java.util.Date(p.getLong("bloq_desde", hasta))))
             .append(" – ").append(new java.text.SimpleDateFormat("HH:mm", java.util.Locale.getDefault()).format(new java.util.Date(hasta)))
             .append("): ").append(p.getLong("bloq_pedidos", 0)).append(" pedidos atendidos · ↓ ")
             .append(Registro.bytes(p.getLong("bloq_baja", 0)));
        }
        return t.toString();
    }

    private SharedPreferences prefs() { return getSharedPreferences("wifi", MODE_PRIVATE); }

    private String version() {
        try { return getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception e) { return "?"; }
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
