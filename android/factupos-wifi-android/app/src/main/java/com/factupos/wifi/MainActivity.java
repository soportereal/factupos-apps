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

    private TextView tvShizuku, tvEstado, tvConectados, tvDatos;
    private Button btShizuku, btEncender;
    private EditText etNombre, etClave;
    private LinearLayout lista;

    // ───────────────────────────── ciclo de vida ─────────────────────────────

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(AZUL);
        armar();
        argsServicio = new Shizuku.UserServiceArgs(new ComponentName(getPackageName(), ServicioShell.class.getName()))
                .daemon(false).processNameSuffix("servicio").debuggable(false).version((int) Actualizar.instalada(this));
        Shizuku.addBinderReceivedListenerSticky(alLlegarShizuku);
        Shizuku.addBinderDeadListener(alMorirShizuku);
        Shizuku.addRequestPermissionResultListener(alResponderPermiso);
    }

    @Override
    protected void onResume() {
        super.onResume();
        visible = true;
        Actualizar.revisar(this, true);
        conectarServicio();
        refrescar();
    }

    @Override
    protected void onPause() {
        visible = false;
        ui.removeCallbacks(tic);
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        Shizuku.removeBinderReceivedListener(alLlegarShizuku);
        Shizuku.removeBinderDeadListener(alMorirShizuku);
        Shizuku.removeRequestPermissionResultListener(alResponderPermiso);
        try { if (Shizuku.pingBinder()) Shizuku.unbindUserService(argsServicio, conexion, true); } catch (Throwable ignored) { }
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

        int ap = estadoAp();
        boolean encendida = ap == AP_ENCENDIDA;
        String datos = datosQueComparte();
        if (ap == AP_ENCENDIENDO) tvEstado.setText("Encendiendo…");
        else if (ap == AP_APAGANDO) tvEstado.setText("Apagando…");
        else tvEstado.setText(encendida ? "● Zona Wi-Fi ENCENDIDA" : "○ Zona Wi-Fi apagada");
        tvEstado.setTextColor(encendida ? VERDE : GRIS);
        tvDatos.setText(datos == null ? "⚠ Este teléfono no tiene internet ahora: encienda los datos móviles."
                : "Comparte: " + datos);
        tvDatos.setTextColor(datos == null ? ROJO : GRIS);

        boolean listo = es == EstadoShizuku.LISTO && !ocupado;
        btEncender.setEnabled(listo);
        btEncender.setText(ocupado ? "Un momento…" : encendida ? "Apagar" : "Encender");
        fondoBoton(btEncender, !listo ? GRIS : encendida ? ROJO : VERDE);

        if (encendida && es == EstadoShizuku.LISTO) buscarConectados();
        else pintarConectados(null, encendida ? "Para ver los equipos conectados hace falta Shizuku." : "La Zona Wi-Fi está apagada.");

        if (visible) ui.postDelayed(tic, 4000);
    }

    private void pintarShizuku(int color, String texto, String boton) {
        tvShizuku.setText(texto);
        tvShizuku.setTextColor(color);
        btShizuku.setVisibility(boton == null ? View.GONE : View.VISIBLE);
        if (boton != null) btShizuku.setText(boton);
    }

    /** Lee la tabla de vecinos de las interfaces que comparten (IP + MAC de cada equipo). */
    private void buscarConectados() {
        final List<String> ifaces = interfacesCompartiendo();
        final IServicioShell s = servicio;
        if (s == null) return;
        fondo.execute(() -> {
            List<String[]> equipos = new ArrayList<>();
            try {
                StringBuilder cmd = new StringBuilder();
                if (ifaces.isEmpty()) cmd.append("ip neigh show");
                else for (String f : ifaces) cmd.append("ip neigh show dev ").append(f.replaceAll("[^A-Za-z0-9_.-]", "")).append(';');
                for (String l : s.ejecutar(cmd.toString()).split("\n")) {
                    String[] p = l.trim().split("\\s+");
                    if (p.length < 3 || l.contains("FAILED") || l.contains("INCOMPLETE") || !p[0].contains(".")) continue;
                    String mac = "";
                    for (int i = 0; i < p.length - 1; i++) if (p[i].equals("lladdr")) mac = p[i + 1];
                    if (mac.isEmpty()) continue;
                    if (ifaces.isEmpty() && (l.contains("rmnet") || l.contains("ccmni") || l.contains("dev wlan0 "))) continue;
                    equipos.add(new String[]{p[0], mac});
                }
            } catch (Throwable ignored) { }
            ui.post(() -> pintarConectados(equipos, null));
        });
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
        for (String[] e : equipos) {
            TextView t = texto("📱 " + e[0] + "   ·   " + e[1], 15, TEXTO, false);
            t.setPadding(0, dp(4), 0, dp(4));
            lista.addView(t);
        }
    }

    // ───────────────────────────── acciones ─────────────────────────────

    private void encenderApagar() {
        final IServicioShell s = servicio;
        if (s == null || ocupado) return;
        final boolean encendida = estadoAp() == AP_ENCENDIDA;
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
                if ("OK".equals(res)) aviso(encendida ? "Zona Wi-Fi apagada" : "Zona Wi-Fi encendida: «" + nombre + "»");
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
            d = "FactuPOS Wi-Fi " + version() + "\nEstado Zona Wi-Fi: " + estadoAp() + " · compartiendo por: " + interfacesCompartiendo() + "\n" + d;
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
        cab.addView(texto("FactuPOS Wi-Fi", 22, 0xFFFFFFFF, true));
        cab.addView(texto("Comparte el internet de este teléfono por Wi-Fi", 14, 0xFFDBEAFE, false));
        raiz.addView(cab);

        // 1) Shizuku
        LinearLayout c1 = tarjeta(raiz);
        tvShizuku = texto("", 15, GRIS, false);
        c1.addView(tvShizuku);
        btShizuku = boton("", AZUL);
        btShizuku.setOnClickListener(v -> accionShizuku());
        c1.addView(btShizuku);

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
        btEncender = boton("Encender", VERDE);
        btEncender.setTextSize(18);
        btEncender.setMinHeight(dp(56));
        btEncender.setOnClickListener(v -> encenderApagar());
        c3.addView(btEncender);

        // 4) Conectados
        LinearLayout c4 = tarjeta(raiz);
        tvConectados = texto("Equipos conectados", 16, TEXTO, true);
        c4.addView(tvConectados);
        lista = new LinearLayout(this);
        lista.setOrientation(LinearLayout.VERTICAL);
        lista.setPadding(0, dp(6), 0, 0);
        c4.addView(lista);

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

    private SharedPreferences prefs() { return getSharedPreferences("wifi", MODE_PRIVATE); }

    private String version() {
        try { return getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception e) { return "?"; }
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
