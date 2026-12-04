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

    // Paleta 1.5.0 (#4163): la misma de FactuPOS Print 3.9.9 — degradado azul, tarjetas blancas redondeadas.
    static final int AZUL = 0xFF2563EB, VERDE = 0xFF059669, AMBAR = 0xFFB45309, GRIS = 0xFF64748B, ROJO = 0xFFDC2626, FONDO = 0xFFF1F5F9;
    static final int NAVY = 0xFF0F2A4A, NAVY2 = 0xFF1E40AF, TEXTO = 0xFF0F172A, BORDE = 0xFFE2E8F0;
    static final int PIDE_UBICACION = 1, PIDE_NOTIF = 2, PIDE_FONDO = 3;

    private LinearLayout raiz;
    private boolean ocupado = false;
    // «¿Está mandando?» (#4163): se refresca solo cada 20 s sin rearmar la pantalla.
    private LinearLayout cajaVeredicto;
    private View puntoVeredicto;
    private TextView txtVeredicto, txtVeredictoDet, txtUltPunto, txtUltEnvio, txtHoy, txtPend;
    private final android.os.Handler reloj = new android.os.Handler(android.os.Looper.getMainLooper());
    private final Runnable tic = new Runnable() {
        @Override public void run() { refrescarMandando(); reloj.postDelayed(this, 20000); }
    };

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(NAVY);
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
        reloj.removeCallbacks(tic);
        reloj.postDelayed(tic, 20000);
    }

    @Override
    protected void onPause() {
        Actualizar.marcarAbierta(this, false);
        reloj.removeCallbacks(tic);
        RastreoService.alCambiar = null;
        super.onPause();
    }

    // ───────────────────────────── pantallas ─────────────────────────────

    void pintar() {
        raiz.removeAllViews();
        cajaVeredicto = null;
        encabezado();
        if (Config.token(this).isEmpty()) pantallaToken();
        else pantallaPrincipal();
    }

    /** Encabezado con degradado: logo, «GPS», la versión en una pastilla y el ícono ↻ de actualizar (#4163). */
    private void encabezado() {
        LinearLayout h = new LinearLayout(this);
        h.setOrientation(LinearLayout.HORIZONTAL);
        h.setGravity(Gravity.CENTER_VERTICAL);
        GradientDrawable deg = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{NAVY, NAVY2});
        deg.setCornerRadii(new float[]{0, 0, 0, 0, dp(22), dp(22), dp(22), dp(22)});
        h.setBackground(deg);
        h.setPadding(dp(18), dp(16), dp(16), dp(18));

        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        LinearLayout fila = new LinearLayout(this);
        fila.setGravity(Gravity.CENTER_VERTICAL);
        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.logo_factupos);
        logo.setAdjustViewBounds(true);
        fila.addView(logo, new LinearLayout.LayoutParams(dp(110), dp(36)));
        TextView t = texto("GPS", 22, Color.WHITE, true);
        t.setPadding(dp(10), 0, 0, 0);
        fila.addView(t);
        col.addView(fila);
        String ver = "";
        try { ver = "v" + getPackageManager().getPackageInfo(getPackageName(), 0).versionName; } catch (Exception ignored) { }
        TextView pv = texto(ver, 11, 0xFFDBEAFE, true);     // dueño 3-dic (#4129): la versión a la vista
        pv.setPadding(dp(10), dp(4), dp(10), dp(4));
        pv.setBackground(forma(0x26FFFFFF, 20, 0));
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(-2, -2);
        plp.topMargin = dp(8);
        col.addView(pv, plp);
        h.addView(col, new LinearLayout.LayoutParams(0, -2, 1f));

        TextView act = texto("\u21BB\uFE0E", 22, Color.WHITE, false);
        act.setGravity(Gravity.CENTER);
        act.setBackground(conToque(forma(0x26FFFFFF, 14, 0), 0x40FFFFFF));
        act.setContentDescription("Buscar actualización");
        act.setClickable(true);
        act.setOnClickListener(v -> Actualizar.buscarAhora(this, this::aviso));
        h.addView(act, new LinearLayout.LayoutParams(dp(46), dp(46)));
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
        q.addView(texto(Config.usuario(this), 18, TEXTO, true));
        q.addView(texto(Config.empresa(this), 14, GRIS, false));
        if (!Config.activo(this)) {
            q.addView(espacio(10));
            q.addView(boton("Volver a intentar", AZUL, v -> { Config.activo(this, true); activar(); }));
        }

        mandando();
        permisos();
        fabricante();

        LinearLayout hz = tarjeta();
        hz.addView(texto("Cada cuánto se toma la ubicación", 16, TEXTO, true));
        hz.addView(espacio(8));
        LinearLayout iv = new LinearLayout(this);
        iv.setPadding(dp(4), dp(4), dp(4), dp(4));
        iv.setBackground(forma(0xFFF1F5F9, 12, 0));
        int it = Config.intervalo(this);
        iv.addView(segmento("30 segundos", it == 30, v -> intervalo(30)), new LinearLayout.LayoutParams(0, dp(40), 1f));
        iv.addView(segmento("60 segundos", it == 60, v -> intervalo(60)), new LinearLayout.LayoutParams(0, dp(40), 1f));
        hz.addView(iv);
        hz.addView(espacio(8));
        hz.addView(texto("Solo guarda un punto nuevo si se movió más de 5 metros. En el mismo lugar guarda uno cada 15 minutos para saber que el teléfono sigue encendido.", 12, GRIS, false));

        // Dueño (27-nov-2026): «debería ser ocultar porque la aplicación debe estar abierta siempre»
        LinearLayout oc = tarjeta();
        oc.addView(boton("Ocultar", AZUL, v -> ocultar()));
        oc.addView(espacio(6));
        oc.addView(texto("Quita esta pantalla de la vista. FactuPOS GPS sigue registrando por detrás (el aviso queda en la barra).", 12, GRIS, false));
        oc.addView(espacio(14));
        oc.addView(botonBorde("Cambiar el token", GRIS, v -> cambiarToken()));
        raiz.addView(espacio(24));
    }

    /**
     * «¿Está mandando las ubicaciones?» (dueño, 4-dic-2026, #4163: «que se vea si realmente está mandando»). Veredicto en
     * color según el último envío que el SERVIDOR aceptó: quieto, el latido de 15 min igual manda, así que más de 20 min
     * sin envío ya es aviso y más de 45 min es que no está mandando.
     */
    private void mandando() {
        LinearLayout c = tarjeta();
        c.addView(texto("¿Está mandando las ubicaciones?", 16, TEXTO, true));
        c.addView(espacio(10));

        cajaVeredicto = new LinearLayout(this);
        cajaVeredicto.setGravity(Gravity.CENTER_VERTICAL);
        cajaVeredicto.setPadding(dp(14), dp(12), dp(14), dp(12));
        puntoVeredicto = new View(this);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(dp(12), dp(12));
        plp.setMarginEnd(dp(12));
        cajaVeredicto.addView(puntoVeredicto, plp);
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        txtVeredicto = texto("", 16, TEXTO, true);
        txtVeredictoDet = texto("", 13, GRIS, false);
        col.addView(txtVeredicto);
        col.addView(txtVeredictoDet);
        cajaVeredicto.addView(col, new LinearLayout.LayoutParams(0, -2, 1f));
        c.addView(cajaVeredicto);

        c.addView(espacio(8));
        txtUltPunto = dato(c, "Último punto tomado");
        txtUltEnvio = dato(c, "Último envío al servidor");
        txtHoy      = dato(c, "Ubicaciones enviadas hoy");
        txtPend     = dato(c, "Guardadas por enviar");

        if (Cola.de(this).pendientes() > 0) {
            c.addView(espacio(10));
            c.addView(boton("Enviar ahora", AZUL, v -> {
                if (ocupado) return;
                ocupado = true;
                aviso("Enviando…");
                new Thread(() -> {
                    final String err = RastreoService.enviarCola(this);
                    runOnUiThread(() -> { ocupado = false; aviso(err.isEmpty() ? "Enviado" : err); pintar(); });
                }).start();
            }));
        }
        refrescarMandando();
    }

    /** Renglón «rótulo ........ valor» de la tarjeta de envíos; devuelve el TextView del valor. */
    private TextView dato(LinearLayout c, String rotulo) {
        LinearLayout f = new LinearLayout(this);
        f.setGravity(Gravity.CENTER_VERTICAL);
        f.setPadding(0, dp(8), 0, dp(8));
        f.addView(texto(rotulo, 13, GRIS, false), new LinearLayout.LayoutParams(0, -2, 1f));
        TextView v = texto("—", 14, TEXTO, true);
        v.setGravity(Gravity.END);
        f.addView(v);
        c.addView(f);
        View linea = new View(this);
        linea.setBackgroundColor(0xFFF1F5F9);
        c.addView(linea, new LinearLayout.LayoutParams(-1, dp(1)));
        return v;
    }

    /** Vuelve a calcular el veredicto y los datos (cada 20 s y al pintar). */
    private void refrescarMandando() {
        if (cajaVeredicto == null) return;
        long ahora = System.currentTimeMillis();
        long punto = getSharedPreferences("ultimo", MODE_PRIVATE).getLong("t", 0);
        long envio = Config.ultimoEnvio(this);
        int pend = Cola.de(this).pendientes();
        String err = Config.error(this);

        int nivel; String titulo, detalle;                 // nivel: 0 verde · 1 ámbar · 2 rojo
        long min = envio > 0 ? (ahora - envio) / 60000 : -1;
        if (!Config.activo(this))            { nivel = 2; titulo = "No está mandando"; detalle = "El servidor rechazó el token. Toque «Volver a intentar» o cambie el token."; }
        else if (!tienePermiso())            { nivel = 2; titulo = "No está tomando ubicaciones"; detalle = "Falta el permiso de ubicación."; }
        else if (envio == 0)                 { nivel = 1; titulo = "Todavía no ha mandado ninguna"; detalle = pend > 0 ? pend + " guardadas, esperando para enviar." : "Esperando el primer punto."; }
        else if (min <= 20)                  { nivel = 0; titulo = "Sí, está mandando bien"; detalle = "El servidor recibió la última " + hace(envio).toLowerCase(Locale.ROOT) + "."; }
        else if (min <= 45)                  { nivel = 1; titulo = "Hace " + min + " min que no manda"; detalle = pend > 0 ? "Tiene " + pend + " guardadas; se reintenta solo." : "Puede ser que el teléfono esté sin señal."; }
        else                                 { nivel = 2; titulo = "No está mandando"; detalle = "Último envío " + hace(envio).toLowerCase(Locale.ROOT) + "."; }
        if (nivel > 0 && !err.isEmpty()) detalle += "\n⚠ " + err;

        int col  = nivel == 0 ? 0xFF10B981 : nivel == 1 ? 0xFFF59E0B : 0xFFEF4444;
        int bg   = nivel == 0 ? 0xFFECFDF5 : nivel == 1 ? 0xFFFFFBEB : 0xFFFEF2F2;
        int bord = nivel == 0 ? 0xFFA7F3D0 : nivel == 1 ? 0xFFFDE68A : 0xFFFECACA;
        int txt  = nivel == 0 ? 0xFF065F46 : nivel == 1 ? 0xFF92400E : 0xFF991B1B;
        GradientDrawable p = new GradientDrawable();
        p.setShape(GradientDrawable.OVAL);
        p.setColor(col);
        puntoVeredicto.setBackground(p);
        cajaVeredicto.setBackground(forma(bg, 12, bord));
        txtVeredicto.setText(titulo);
        txtVeredicto.setTextColor(txt);
        txtVeredictoDet.setText(detalle);

        txtUltPunto.setText(punto > 0 ? hora(punto) + " · " + hace(punto) : "—");
        txtUltEnvio.setText(envio > 0 ? hora(envio) + " · " + hace(envio) : "Nunca");
        txtHoy.setText(String.valueOf(Config.enviadosHoy(this)));
        txtPend.setText(pend == 0 ? "Ninguna" : String.valueOf(pend));
        txtPend.setTextColor(pend == 0 ? VERDE : pend >= 10 ? AMBAR : TEXTO);
    }

    private String hora(long t) {
        boolean hoy = new SimpleDateFormat("yyyyMMdd", Locale.US).format(new Date(t))
                .equals(new SimpleDateFormat("yyyyMMdd", Locale.US).format(new Date()));
        return new SimpleDateFormat(hoy ? "h:mm a" : "d/M h:mm a", new Locale("es", "CR")).format(new Date(t));
    }

    private String hace(long t) {
        long m = Math.max(0, (System.currentTimeMillis() - t) / 60000);
        if (m < 1) return "Hace un momento";
        if (m < 60) return "Hace " + m + " min";
        long h = m / 60;
        if (h < 24) return "Hace " + h + " h" + (m % 60 > 0 ? " " + (m % 60) + " min" : "");
        return "Hace " + (h / 24) + " días";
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
        c.setBackground(forma(Color.WHITE, 16, BORDE));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.setMargins(dp(16), dp(14), dp(16), 0);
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

    /** Botón plano redondeado, sin la sombra gris de Android y con efecto de toque. */
    private Button boton(String s, int color, View.OnClickListener l) {
        Button b = base(s, l);
        b.setTextColor(Color.WHITE);
        b.setBackground(conToque(forma(color, 12, 0), 0x40FFFFFF));
        return b;
    }

    /** Variante con borde: para lo que no es la acción principal. */
    private Button botonBorde(String s, int color, View.OnClickListener l) {
        Button b = base(s, l);
        b.setTextColor(color);
        b.setBackground(conToque(forma(Color.WHITE, 12, (color & 0x00FFFFFF) | 0x66000000), (color & 0x00FFFFFF) | 0x33000000));
        return b;
    }

    private Button base(String s, View.OnClickListener l) {
        Button b = new Button(this);
        b.setText(s);
        b.setAllCaps(false);
        b.setTextSize(15);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setStateListAnimator(null);
        b.setMinHeight(0); b.setMinimumHeight(0);
        b.setPadding(dp(12), dp(13), dp(12), dp(13));
        b.setOnClickListener(l);
        return b;
    }

    /** Opción de un selector de dos (30 s / 60 s): la elegida, blanca con letra azul. */
    private TextView segmento(String s, boolean elegido, View.OnClickListener l) {
        TextView t = texto(s, 14, elegido ? AZUL : GRIS, elegido);
        t.setGravity(Gravity.CENTER);
        t.setBackground(conToque(forma(elegido ? Color.WHITE : 0x00FFFFFF, 10, elegido ? BORDE : 0), 0x222563EB));
        t.setClickable(true);
        t.setOnClickListener(l);
        return t;
    }

    private GradientDrawable forma(int color, int radio, int borde) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(radio));
        if (borde != 0) g.setStroke(dp(1), borde);
        return g;
    }

    private android.graphics.drawable.Drawable conToque(android.graphics.drawable.Drawable fondo, int toque) {
        return new android.graphics.drawable.RippleDrawable(android.content.res.ColorStateList.valueOf(toque), fondo, null);
    }

    private View espacio(int d) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(dp(d), dp(d)));
        return v;
    }

    private void aviso(String s) { Toast.makeText(this, s, Toast.LENGTH_LONG).show(); }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
