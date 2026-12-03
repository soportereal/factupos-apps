package com.factupos.gps;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.PowerManager;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONObject;

import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * FactuPOS GPS (#4005). Dos pantallas, según el estado:
 *   1) sin token  → pegar el token de agente (FactuPOS › Configuración › Tokens › Tokens GPS) y vincular: arranca SOLA;
 *   2) la principal → estado, permisos, cada cuánto y lo pendiente de enviar.
 * 🔑 Teléfono DE LA EMPRESA (dueño, 27-nov-2026): registra SIEMPRE — sin horario, sin pausa y sin pantalla de
 *    consentimiento. El fin es la seguridad del agente y saber dónde está para trazar su recorrido.
 * Toda la pantalla se arma en código (sin librerías), como FactuPOS SMS.
 */
public class MainActivity extends Activity {

    static final int AZUL = 0xFF1A4D80, VERDE = 0xFF16A34A, AMBAR = 0xFFB45309, GRIS = 0xFF64748B, ROJO = 0xFFDC2626, FONDO = 0xFFEEF3FA;
    static final int PIDE_UBICACION = 1, PIDE_NOTIF = 2, PIDE_FONDO = 3;

    private LinearLayout raiz;
    private boolean ocupado = false;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(AZUL);
        ScrollView sv = new ScrollView(this);
        sv.setFitsSystemWindows(true);          // targetSdk 35 dibuja de borde a borde: que no quede bajo la barra
        sv.setBackgroundColor(FONDO);
        raiz = new LinearLayout(this);
        raiz.setOrientation(LinearLayout.VERTICAL);
        sv.addView(raiz);
        setContentView(sv);
    }

    @Override
    protected void onResume() {
        super.onResume();
        Actualizar.marcarAbierta(this, true);              // #4129: si se actualiza estando abierta, se vuelve a abrir
        if (Actualizar.exigir(this)) return;               // #4129: requisito — sin permiso para actualizarse sola no se usa
        RastreoService.alCambiar = this::pintar;
        // Si Android no lo dejó arrancar al encender el teléfono, al abrir la app se reanuda.
        if (Config.activo(this) && tienePermiso()) RastreoService.arrancar(this);
        if (!Config.token(this).isEmpty()) Actualizar.revisar(this, true);   // al abrir: ¿hay versión nueva?
        pintar();
    }

    @Override
    protected void onPause() {
        Actualizar.marcarAbierta(this, false);
        RastreoService.alCambiar = null;
        super.onPause();
    }

    // ───────────────────────────── pantallas ─────────────────────────────

    void pintar() {
        raiz.removeAllViews();
        encabezado();
        if (Config.token(this).isEmpty()) pantallaToken();
        else pantallaPrincipal();
    }

    private void encabezado() {
        LinearLayout h = new LinearLayout(this);
        h.setOrientation(LinearLayout.HORIZONTAL);
        h.setGravity(Gravity.CENTER_VERTICAL);
        h.setBackgroundColor(AZUL);
        h.setPadding(dp(16), dp(14), dp(16), dp(14));
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.logo_factupos);
        logo.setAdjustViewBounds(true);
        h.addView(logo, new LinearLayout.LayoutParams(dp(110), dp(36)));
        String ver = "";
        try { ver = "  v" + getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) { }
        TextView t = texto("GPS" + ver, 20, Color.WHITE, true);   // dueño 3-dic (#4129): la versión al lado del título
        t.setPadding(dp(10), 0, 0, 0);
        h.addView(t);
        raiz.addView(h);
    }

    private void pantallaToken() {
        LinearLayout c = tarjeta();
        c.addView(texto("Vincular este teléfono", 18, AZUL, true));
        c.addView(espacio(6));
        c.addView(texto("Pida a la empresa su token de agente (FactuPOS › Configuración › Tokens › Tokens GPS), cópielo y péguelo aquí.", 14, GRIS, false));
        c.addView(espacio(12));
        final EditText et = new EditText(this);
        et.setHint("ag1.…");
        et.setTypeface(Typeface.MONOSPACE);
        et.setTextSize(13);
        et.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        c.addView(et);
        c.addView(espacio(8));
        c.addView(boton("Pegar el token copiado", GRIS, v -> {
            ClipboardManager cm = (ClipboardManager) getSystemService(CLIPBOARD_SERVICE);
            ClipData cd = cm.getPrimaryClip();
            if (cd != null && cd.getItemCount() > 0 && cd.getItemAt(0).getText() != null) et.setText(cd.getItemAt(0).getText().toString().trim());
            else aviso("No hay nada copiado");
        }));
        c.addView(espacio(8));
        c.addView(boton("Vincular", AZUL, v -> vincular(et.getText().toString().trim().replaceAll("\\s+", ""))));
        error(c);
    }

    private void vincular(final String token) {
        if (!token.matches("ag1\\.[0-9a-f]{64}")) { aviso("Ese no parece un token de agente: empieza con ag1. y tiene 68 letras y números"); return; }
        if (ocupado) return;
        ocupado = true;
        aviso("Comprobando el token…");
        new Thread(() -> {
            JSONObject j = new JSONObject();
            try {
                j.put("accion", "vincular");
                j.put("equipo", Build.MANUFACTURER + " " + Build.MODEL + " · Android " + Build.VERSION.RELEASE);
            } catch (Exception ignored) { }
            final Api.Resp r = Api.post(token, j);
            runOnUiThread(() -> {
                ocupado = false;
                if (!r.ok()) { Config.error(this, r.error()); pintar(); return; }
                Config.vincular(this, token, r.json.optString("empresa_nombre"), r.json.optString("usuario_nombre"));
                Cola.de(this).vaciar();
                activar();                                 // arranca sola: pide los permisos y empieza a registrar
            });
        }).start();
    }

    private void pantallaPrincipal() {
        LinearLayout q = tarjeta();
        q.addView(texto(Config.usuario(this), 18, AZUL, true));
        q.addView(texto(Config.empresa(this), 14, GRIS, false));
        q.addView(espacio(12));
        String estado; int color;
        if (!Config.activo(this)) { estado = "DETENIDO · el token fue rechazado"; color = ROJO; }
        else if (!tienePermiso()) { estado = "FALTA EL PERMISO DE UBICACIÓN"; color = ROJO; }
        else { estado = "REGISTRANDO EL RECORRIDO"; color = VERDE; }
        TextView e = texto(estado, 16, Color.WHITE, true);
        e.setGravity(Gravity.CENTER);
        e.setPadding(dp(10), dp(12), dp(10), dp(12));
        e.setBackground(redondo(color));
        q.addView(e);
        if (!Config.activo(this)) {
            q.addView(espacio(8));
            q.addView(boton("Volver a intentar", AZUL, v -> { Config.activo(this, true); activar(); }));
        }
        error(q);

        permisos();
        fabricante();

        LinearLayout hz = tarjeta();
        hz.addView(texto("Cada cuánto se toma la ubicación", 16, AZUL, true));
        hz.addView(espacio(6));
        LinearLayout iv = new LinearLayout(this);
        int it = Config.intervalo(this);
        iv.addView(boton("30 segundos", it == 30 ? AZUL : 0xFFCBD5E1, v -> intervalo(30)), new LinearLayout.LayoutParams(0, dp(44), 1f));
        iv.addView(espacio(8));
        iv.addView(boton("60 segundos", it == 60 ? AZUL : 0xFFCBD5E1, v -> intervalo(60)), new LinearLayout.LayoutParams(0, dp(44), 1f));
        hz.addView(iv);
        hz.addView(espacio(6));
        hz.addView(texto("Solo guarda un punto nuevo si se movió más de 5 metros. En el mismo lugar guarda uno cada 15 minutos para saber que el teléfono sigue encendido.", 12, GRIS, false));

        LinearLayout en = tarjeta();
        int pend = Cola.de(this).pendientes();
        long ult = Config.ultimoEnvio(this);
        en.addView(texto("Envíos", 16, AZUL, true));
        en.addView(texto((pend == 0 ? "Todo enviado" : pend + " puntos guardados en el teléfono por enviar")
                + (ult > 0 ? " · último envío " + new SimpleDateFormat("d/M HH:mm", Locale.US).format(new Date(ult)) : ""), 14, GRIS, false));
        if (pend > 0) {
            en.addView(espacio(8));
            en.addView(boton("Enviar ahora", AZUL, v -> {
                if (ocupado) return;
                ocupado = true;
                aviso("Enviando…");
                new Thread(() -> {
                    final String err = RastreoService.enviarCola(this);
                    runOnUiThread(() -> { ocupado = false; aviso(err.isEmpty() ? "Enviado" : err); pintar(); });
                }).start();
            }));
        }
        en.addView(espacio(16));
        en.addView(boton("Cambiar el token", 0xFF94A3B8, v -> cambiarToken()));

        // Dueño (27-nov-2026): «debería ser ocultar porque la aplicación debe estar abierta siempre»
        LinearLayout oc = tarjeta();
        oc.addView(boton("Ocultar", AZUL, v -> ocultar()));
        oc.addView(espacio(4));
        oc.addView(texto("Quita esta pantalla de la vista. FactuPOS GPS sigue registrando por detrás (el aviso queda en la barra).", 12, GRIS, false));
        raiz.addView(espacio(24));
    }

    /** Lo que Android necesita para registrar con la pantalla apagada; cada cosa con su botón. */
    private void permisos() {
        boolean fondo = Build.VERSION.SDK_INT < 29 || checkSelfPermission(Manifest.permission.ACCESS_BACKGROUND_LOCATION) == PackageManager.PERMISSION_GRANTED;
        boolean notif = Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED;
        boolean bat = ((PowerManager) getSystemService(POWER_SERVICE)).isIgnoringBatteryOptimizations(getPackageName());
        boolean act = Actualizar.puedeInstalar(this);
        if (tienePermiso() && fondo && notif && bat && act) return;
        LinearLayout p = tarjeta();
        p.addView(texto("Para que funcione siempre y se actualice sola", 16, AMBAR, true));
        if (!tienePermiso()) { p.addView(espacio(8)); p.addView(boton("Permitir la ubicación", AMBAR, v -> pedirUbicacion())); }
        else if (!fondo) {
            p.addView(texto("En la pantalla que se abre, escoja «Permitir todo el tiempo».", 13, GRIS, false));
            p.addView(espacio(8));
            p.addView(boton("Ubicación: permitir todo el tiempo", AMBAR, v -> {
                if (Build.VERSION.SDK_INT >= 30) abrirAjustesApp();
                else requestPermissions(new String[]{Manifest.permission.ACCESS_BACKGROUND_LOCATION}, PIDE_FONDO);
            }));
        }
        if (!notif) { p.addView(espacio(8)); p.addView(boton("Permitir el aviso en la barra", AMBAR, v -> requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, PIDE_NOTIF))); }
        if (!bat) {
            p.addView(espacio(8));
            p.addView(boton("Que el ahorro de batería no la cierre", AMBAR, v -> {
                try {
                    startActivity(new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:" + getPackageName())));
                } catch (Exception e) { abrirAjustesApp(); }
            }));
        }
        if (!act) {
            p.addView(espacio(8));
            p.addView(texto("Para que se actualice sola: en la pantalla que se abre, active «Permitir de esta fuente».", 13, GRIS, false));
            p.addView(espacio(4));
            p.addView(boton("Que se actualice sola", AMBAR, v -> startActivity(Actualizar.pantallaPermiso(this))));
        }
    }

    /**
     * HONOR / Huawei / Xiaomi y parecidos cierran las apps por su cuenta aunque Android las deje (pasó el 27-nov-2026 con el
     * HONOR del dueño: 37 min sin registrar). Su ajuste propio no se puede revisar desde la app: se explica y se abre.
     */
    private void fabricante() {
        String f = Build.MANUFACTURER.toLowerCase(java.util.Locale.ROOT);
        boolean honor = f.contains("honor"), huawei = f.contains("huawei");
        boolean otro = f.contains("xiaomi") || f.contains("redmi") || f.contains("poco") || f.contains("oppo") || f.contains("vivo") || f.contains("realme") || f.contains("oneplus") || f.contains("samsung");
        if (!(honor || huawei || otro) || getSharedPreferences("gps", MODE_PRIVATE).getBoolean("fabricante_ok", false)) return;
        LinearLayout p = tarjeta();
        p.addView(texto("Para que " + Build.MANUFACTURER + " no la cierre", 16, AMBAR, true));
        p.addView(espacio(4));
        p.addView(texto(honor || huawei
                ? "En la pantalla que se abre busque FactuPOS GPS, apague «Gestionar automáticamente» y active las tres: Inicio automático, Inicio secundario y Ejecutar en segundo plano."
                : "En la pantalla que se abre, en Batería, escoja «Sin restricciones» (o «No optimizar») para FactuPOS GPS.", 13, GRIS, false));
        p.addView(espacio(8));
        p.addView(boton("Abrir el ajuste del teléfono", AMBAR, v -> {
            String[][] pantallas = {
                    {"com.hihonor.systemmanager", "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity"},
                    {"com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"},
                    {"com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"},
            };
            if (honor || huawei) for (String[] x : pantallas) {
                try { startActivity(new Intent().setComponent(new android.content.ComponentName(x[0], x[1]))); return; } catch (Exception ignored) { }
            }
            abrirAjustesApp();
        }));
        p.addView(espacio(6));
        p.addView(boton("Ya lo hice", GRIS, v -> { getSharedPreferences("gps", MODE_PRIVATE).edit().putBoolean("fabricante_ok", true).apply(); pintar(); }));
    }

    // ───────────────────────────── acciones ─────────────────────────────

    private boolean tienePermiso() {
        return checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED;
    }

    private void pedirUbicacion() {
        requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION}, PIDE_UBICACION);
    }

    private void activar() {
        if (!tienePermiso()) { pintar(); pedirUbicacion(); return; }
        if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, PIDE_NOTIF);
        }
        Config.error(this, "");
        RastreoService.arrancar(this);
        pintar();
    }

    @Override
    public void onRequestPermissionsResult(int req, String[] p, int[] r) {
        super.onRequestPermissionsResult(req, p, r);
        if (req == PIDE_UBICACION && tienePermiso()) activar();
        else pintar();
    }

    private void abrirAjustesApp() {
        startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName())));
    }

    private void intervalo(int s) {
        Config.intervalo(this, s);
        RastreoService.parar(this);
        RastreoService.arrancar(this);   // toma el intervalo nuevo
        pintar();
    }

    /** Saca la pantalla de la vista sin cerrar nada: el servicio sigue registrando. */
    private void ocultar() {
        moveTaskToBack(true);
    }

    /** El «atrás» del teléfono también solo oculta: la app debe quedar siempre abierta. */
    @Override
    public void onBackPressed() {
        if (Config.token(this).isEmpty()) { super.onBackPressed(); return; }
        ocultar();
    }

    private void cambiarToken() {
        int pend = Cola.de(this).pendientes();
        new AlertDialog.Builder(this)
                .setTitle("Cambiar el token")
                .setMessage("Este teléfono deja de registrar para " + Config.usuario(this) + "."
                        + (pend > 0 ? "\n\nOjo: hay " + pend + " puntos sin enviar y se van a perder. Mejor primero «Enviar ahora»." : ""))
                .setPositiveButton("Cambiar", (d, w) -> {
                    RastreoService.parar(this);
                    Config.desvincular(this);
                    Cola.de(this).vaciar();
                    pintar();
                })
                .setNegativeButton("Cancelar", null)
                .show();
    }

    // ───────────────────────────── piezas ─────────────────────────────

    private void error(LinearLayout c) {
        String e = Config.error(this);
        if (e.isEmpty()) return;
        c.addView(espacio(10));
        c.addView(texto("⚠ " + e, 14, ROJO, true));
    }

    private LinearLayout tarjeta() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(16), dp(14), dp(16), dp(14));
        GradientDrawable g = new GradientDrawable();
        g.setColor(Color.WHITE);
        g.setCornerRadius(dp(10));
        g.setStroke(dp(1), 0xFFD8E2EE);
        c.setBackground(g);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.setMargins(dp(12), dp(12), dp(12), 0);
        raiz.addView(c, lp);
        return c;
    }

    private TextView texto(String s, int sp, int color, boolean negrita) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        if (negrita) t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }

    private Button boton(String s, int color, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setTextSize(15);
        b.setTextColor(color == 0xFFCBD5E1 ? 0xFF0F2438 : Color.WHITE);
        b.setBackground(redondo(color));
        b.setOnClickListener(l);
        return b;
    }

    private GradientDrawable redondo(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(8));
        return g;
    }

    private View espacio(int d) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(dp(d), dp(d)));
        return v;
    }

    private void aviso(String s) { Toast.makeText(this, s, Toast.LENGTH_LONG).show(); }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
