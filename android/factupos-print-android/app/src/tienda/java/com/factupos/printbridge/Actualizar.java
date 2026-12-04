package com.factupos.printbridge;

import android.app.Activity;
import android.content.Context;

/**
 * FactuPOS Print — versión TIENDA (Play Store). Google PROHÍBE que una app de la tienda se actualice por fuera de ella
 * (política «Device and Network Abuse»): acá no hay actualizador, ni requisito, ni permiso de instalar. La actualiza la
 * Play Store. Misma forma que src/catalogo/Actualizar.java para que el código común no sepa cuál es (#4129).
 */
public class Actualizar {
    static void revisar(Context c, boolean forzar) { }
    static boolean exigir(Activity a) { return false; }
    static void marcarAbierta(Context c, boolean abierta) { }
    interface Aviso { void decir(String texto); }
    /** Botón «Buscar actualización»: en la versión tienda la actualiza la Play Store. */
    static void buscarAhora(Activity a, Aviso aviso) {
        aviso.decir("Esta versión la actualiza la Play Store.");
        try {
            a.startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW,
                android.net.Uri.parse("market://details?id=" + a.getPackageName())));
        } catch (Exception ignored) { }
    }
}
