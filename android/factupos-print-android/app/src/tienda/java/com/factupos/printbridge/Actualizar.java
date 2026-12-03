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
}
