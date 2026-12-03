package com.factupos.app;

import android.content.Context;
import android.content.SharedPreferences;
import android.net.Uri;
import android.webkit.JavascriptInterface;

/**
 * #4091 — UNA sola lista de accesos en el telefono, sin importar el dominio.
 *
 * La app abre factupos.com y de ahi la mandan a invefacon.com o invefacon.net segun el
 * proveedor de internet que este vivo (wifi o datos). El localStorage de la web es POR
 * DOMINIO: cada aterrizaje veia otro cajon y «Tus accesos» aparecia y desaparecia.
 *
 * Aca la lista vive en un archivo de la app (SharedPreferences), uno solo para todos los
 * dominios. La clave guardada NO sale del telefono (regla del #1151): nada va al servidor.
 *
 * Seguridad: la web lo ve como window.FactuPOSAccesos. Solo responde si la pagina principal
 * es de un dominio de la casa Y es una pantalla de acceso (login / mis accesos): asi ninguna
 * otra pagina —ni un iframe de afuera dentro de otra pantalla— puede leer las claves.
 */
public class AccesosPuente {

    /** Solo estas llaves se guardan aca; cualquier otra se ignora. */
    private static final String[] LLAVES = { "factupos_recordados", "factupos_emails" };

    /** Pantallas de la web que pueden usar el puente (ruta de la pagina principal). */
    private static final String[] RUTAS = { "/modules/acceso/login/", "/mis-accesos.php" };

    private final SharedPreferences archivo;
    private final MainActivity actividad;

    AccesosPuente(MainActivity actividad) {
        this.actividad = actividad;
        this.archivo = actividad.getSharedPreferences("accesos_guardados", Context.MODE_PRIVATE);
    }

    private static boolean llaveValida(String llave) {
        if (llave == null) return false;
        for (String l : LLAVES) if (l.equals(llave)) return true;
        return false;
    }

    /** La pagina principal es de la casa y es una pantalla de acceso. */
    private boolean paginaPermitida() {
        String url = actividad.urlPrincipal();
        if (url == null) return false;
        Uri u = Uri.parse(url);
        if (!"https".equals(u.getScheme())) return false;
        if (!actividad.esDominioPropio(u.getHost())) return false;
        String ruta = u.getPath() == null ? "" : u.getPath();
        for (String r : RUTAS) if (ruta.startsWith(r)) return true;
        return false;
    }

    /** Devuelve el JSON guardado, "" si no hay nada, o null si no esta permitido. */
    @JavascriptInterface
    public String leer(String llave) {
        if (!llaveValida(llave) || !paginaPermitida()) return null;
        return archivo.getString(llave, "");
    }

    @JavascriptInterface
    public boolean guardar(String llave, String valor) {
        if (!llaveValida(llave) || !paginaPermitida()) return false;
        if (valor == null || valor.length() > 200000) return false;
        return archivo.edit().putString(llave, valor).commit();
    }

    /** Version del puente: la web lo usa para saber que existe. */
    @JavascriptInterface
    public int version() {
        return 1;
    }
}
