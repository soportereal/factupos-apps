package com.factupos.gps;

import android.content.Context;
import android.content.SharedPreferences;

/**
 * Lo que la app guarda en el teléfono (#4005).
 * 🔑 Teléfono DE LA EMPRESA (dueño, 27-nov-2026): registra SIEMPRE — sin horario, sin pausa y sin consentimiento.
 *    El fin es la seguridad del agente y saber dónde está para trazar su recorrido.
 */
public class Config {

    /** La API de la app; si la primera no contesta se prueba la segunda (como FactuPOS SMS). */
    static final String[] URLS = {
            "https://invefacon.com/apis/gps/gps_app.php",
            "https://invefacon.net/apis/gps/gps_app.php",
    };

    private static SharedPreferences p(Context c) {
        return c.getSharedPreferences("gps", Context.MODE_PRIVATE);
    }

    static String token(Context c) { return p(c).getString("token", ""); }
    static String empresa(Context c) { return p(c).getString("empresa", ""); }
    static String usuario(Context c) { return p(c).getString("usuario", ""); }
    /** Registrando: queda en true al vincular; solo se apaga si el servidor rechaza el token o se cambia el token. */
    static boolean activo(Context c) { return p(c).getBoolean("activo", false); }
    /** Segundos entre puntos: 30 o 60. */
    static int intervalo(Context c) { return p(c).getInt("intervalo", 60); }
    static long ultimoEnvio(Context c) { return p(c).getLong("ultimo_envio", 0); }
    static String error(Context c) { return p(c).getString("error", ""); }

    static void vincular(Context c, String token, String empresa, String usuario) {
        p(c).edit().putString("token", token).putString("empresa", empresa).putString("usuario", usuario)
                .putBoolean("activo", true).putString("error", "").apply();
    }
    static void desvincular(Context c) {
        p(c).edit().remove("token").remove("empresa").remove("usuario").putBoolean("activo", false).apply();
    }
    static void activo(Context c, boolean v) { p(c).edit().putBoolean("activo", v).apply(); }
    static void intervalo(Context c, int v) { p(c).edit().putInt("intervalo", v).apply(); }
    static void ultimoEnvio(Context c, long v) { p(c).edit().putLong("ultimo_envio", v).apply(); }
    /** #4163: puntos que el servidor aceptó HOY (se reinicia al cambiar el día). Lo muestra «¿Está mandando?». */
    static int enviadosHoy(Context c) {
        return hoy().equals(p(c).getString("env_dia", "")) ? p(c).getInt("env_n", 0) : 0;
    }
    static void sumarEnviados(Context c, int n) {
        p(c).edit().putString("env_dia", hoy()).putInt("env_n", enviadosHoy(c) + n).apply();
    }
    private static String hoy() {
        return new java.text.SimpleDateFormat("yyyyMMdd", java.util.Locale.US).format(new java.util.Date());
    }
    static void error(Context c, String v) { p(c).edit().putString("error", v == null ? "" : v).apply(); }
}
