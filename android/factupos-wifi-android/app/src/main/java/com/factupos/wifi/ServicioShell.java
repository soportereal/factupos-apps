package com.factupos.wifi;

import android.os.Binder;
import android.os.Build;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.lang.reflect.Field;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/**
 * FactuPOS Wi-Fi (#4129) — corre en un proceso APARTE que Shizuku arranca con la identidad «shell» (uid 2000), la misma
 * de la depuración USB. Esa identidad SÍ tiene los permisos de sistema que una app común no tiene:
 *   · NETWORK_SETTINGS   → poner nombre y clave a la Zona Wi-Fi (IWifiManager.setSoftApConfiguration)
 *   · TETHER_PRIVILEGED  → encenderla y apagarla como «compartir internet» (ITetheringConnector.startTethering)
 * Al encenderla por el camino de «tethering», Android hace el DHCP y el NAT hacia los datos móviles: los equipos se
 * conectan con la clave y navegan sin configurar nada.
 *
 * Todo va por reflexión contra las interfaces internas de Android (cambian de una versión a otra): cada método se busca
 * por NOMBRE y sus argumentos se arman por TIPO, para que sirva de Android 11 en adelante. En este proceso no corren las
 * restricciones de API ocultas de las apps.
 * El paquete que se declara es com.android.shell porque es el que corresponde al uid 2000.
 */
public class ServicioShell extends IServicioShell.Stub {

    static final String PAQUETE_SHELL = "com.android.shell";
    static final int TIPO_WIFI = 0;              // TetheringManager.TETHERING_WIFI
    static final int ALCANCE_GLOBAL = 1;         // TetheringManager.CONNECTIVITY_SCOPE_GLOBAL (Android 13+)
    static final int SEGURIDAD_WPA2 = 1;         // SoftApConfiguration.SECURITY_TYPE_WPA2_PSK
    static final int DUPLICADO = 18;             // TetheringManager.TETHER_ERROR_DUPLICATE_REQUEST (Android 15+)

    public ServicioShell() { }

    @Override
    public void destroy() {
        System.exit(0);
    }

    @Override
    public String encender(String nombre, String clave) {
        try {
            configurar(nombre, clave);
        } catch (Throwable t) {
            return "No se pudo poner el nombre y la clave: " + causa(t);
        }
        try {
            int r = tethering(true);
            if (r == DUPLICADO) {
                // 1.0.1 (#4129, Honor): ya había otro pedido de compartir por Wi-Fi (de Ajustes u otro). Se apaga lo
                // que haya y se vuelve a pedir, una sola vez.
                tethering(false);
                Thread.sleep(2500);
                r = tethering(true);
            }
            return r == 0 ? "OK" : "Android no dejó encender la Zona Wi-Fi: " + error(r);
        } catch (Throwable t) {
            return "No se pudo encender la Zona Wi-Fi: " + causa(t);
        }
    }

    @Override
    public String apagar() {
        try {
            int r = tethering(false);
            return r == 0 ? "OK" : "Android no dejó apagar la Zona Wi-Fi: " + error(r);
        } catch (Throwable t) {
            return "No se pudo apagar la Zona Wi-Fi: " + causa(t);
        }
    }

    @Override
    public String ejecutar(String comando) {
        try {
            Process p = new ProcessBuilder("sh", "-c", comando).redirectErrorStream(true).start();
            String salida = leer(p.getInputStream());
            p.waitFor(10, TimeUnit.SECONDS);
            return salida;
        } catch (Throwable t) {
            return "ERROR: " + causa(t);
        }
    }

    @Override
    public String diagnostico() {
        StringBuilder s = new StringBuilder();
        s.append("Equipo: ").append(Build.MANUFACTURER).append(' ').append(Build.MODEL)
         .append(" · Android ").append(Build.VERSION.RELEASE).append(" (SDK ").append(Build.VERSION.SDK_INT).append(")\n");
        s.append("uid del servicio: ").append(android.os.Process.myUid()).append(" (2000 = shell)\n\n");
        s.append("── Servicios ──\n").append(ejecutar("service list | grep -i -E 'tether|wifi'")).append('\n');
        s.append("── Métodos de la Zona Wi-Fi ──\n");
        try {
            Object wifi = servicio("wifi", "android.net.wifi.IWifiManager");
            for (Method m : wifi.getClass().getMethods())
                if (m.getName().contains("SoftAp") && (m.getName().startsWith("set") || m.getName().startsWith("get")))
                    s.append(firma(m)).append('\n');
        } catch (Throwable t) { s.append("ERROR: ").append(causa(t)).append('\n'); }
        s.append("\n── Métodos de compartir internet ──\n");
        try {
            Object con = servicio("tethering", "android.net.ITetheringConnector");
            for (Method m : con.getClass().getMethods())
                if (m.getName().endsWith("Tethering")) s.append(firma(m)).append('\n');
        } catch (Throwable t) { s.append("ERROR: ").append(causa(t)).append('\n'); }
        s.append("\n── Interfaces ──\n").append(ejecutar("ip -o -4 addr show"));
        s.append("\n── Vecinos ──\n").append(ejecutar("ip neigh show"));
        s.append("\n── Compartir internet (dumpsys) ──\n").append(recortar(ejecutar("dumpsys tethering"), 3500));
        return s.toString();
    }

    // ───────────────────────────── nombre y clave ─────────────────────────────

    /** Parte de la configuración que ya tiene el teléfono y le cambia solo el nombre, la clave (WPA2) y el apagado solo. */
    private void configurar(String nombre, String clave) throws Exception {
        Object wifi = servicio("wifi", "android.net.wifi.IWifiManager");
        Class<?> cfgCls = Class.forName("android.net.wifi.SoftApConfiguration");
        Class<?> bCls = Class.forName("android.net.wifi.SoftApConfiguration$Builder");

        Object actual = null;
        try { actual = metodo(wifi, "getSoftApConfiguration").invoke(wifi); } catch (Throwable ignored) { }
        Object b = actual != null ? bCls.getConstructor(cfgCls).newInstance(actual) : bCls.getConstructor().newInstance();

        boolean nombrePuesto = false;
        if (Build.VERSION.SDK_INT >= 33) {
            try {
                Class<?> ws = Class.forName("android.net.wifi.WifiSsid");
                Object ssid = ws.getMethod("fromBytes", byte[].class).invoke(null, (Object) nombre.getBytes(StandardCharsets.UTF_8));
                bCls.getMethod("setWifiSsid", ws).invoke(b, ssid);
                nombrePuesto = true;
            } catch (Throwable ignored) { }
        }
        if (!nombrePuesto) bCls.getMethod("setSsid", String.class).invoke(b, nombre);
        bCls.getMethod("setPassphrase", String.class, int.class).invoke(b, clave, SEGURIDAD_WPA2);
        // Que no se apague sola a los minutos sin equipos: el teléfono hace de módem.
        try { bCls.getMethod("setAutoShutdownEnabled", boolean.class).invoke(b, false); } catch (Throwable ignored) { }
        Object cfg = bCls.getMethod("build").invoke(b);

        Method set = metodo(wifi, "setSoftApConfiguration");
        Object r = set.invoke(wifi, argumentos(set, cfg, null));
        if (Boolean.FALSE.equals(r)) throw new IllegalStateException("Android rechazó el nombre o la clave");
    }

    // ───────────────────────────── encender / apagar ─────────────────────────────

    /** Enciende o apaga «compartir internet por Wi-Fi». Devuelve el código de Android (0 = bien, -1 = no contestó). */
    private int tethering(boolean encender) throws Exception {
        Object con = servicio("tethering", "android.net.ITetheringConnector");
        Escucha escucha = new Escucha();
        Object oyente = Class.forName("android.net.IIntResultListener$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, escucha);
        if (encender) {
            Method m = metodo(con, "startTethering");
            m.invoke(con, argumentos(m, solicitud(), oyente));
        } else {
            Method m = metodo(con, "stopTethering");
            m.invoke(con, argumentos(m, null, oyente));
        }
        if (!escucha.listo.await(20, TimeUnit.SECONDS)) return -1;
        return escucha.resultado;
    }

    /** La solicitud de «compartir por Wi-Fi»: sin pedirle permiso al operador ni mostrar pantallas. */
    private static Object solicitud() throws Exception {
        Object p = Class.forName("android.net.TetheringRequestParcel").getConstructor().newInstance();
        poner(p, "tetheringType", TIPO_WIFI);
        poner(p, "exemptFromEntitlementCheck", true);
        poner(p, "showProvisioningUi", false);
        poner(p, "connectivityScope", ALCANCE_GLOBAL);
        return p;
    }

    /** Recibe la respuesta de Android (IIntResultListener.onResult, una sola llamada). */
    static class Escucha extends Binder {
        static final String DESCRIPTOR = "android.net.IIntResultListener";
        final CountDownLatch listo = new CountDownLatch(1);
        volatile int resultado = -1;

        Escucha() {
            // Sin dueño local: asInterface arma un Proxy que, al llegar al sistema, vuelve a llamar a este Binder.
            attachInterface(null, DESCRIPTOR);
        }

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
            if (code == IBinder.FIRST_CALL_TRANSACTION) {
                data.enforceInterface(DESCRIPTOR);
                resultado = data.readInt();
                listo.countDown();
                return true;
            }
            return super.onTransact(code, data, reply, flags);
        }
    }

    // ───────────────────────────── utilidades ─────────────────────────────

    private static Object servicio(String nombre, String interfaz) throws Exception {
        IBinder b = (IBinder) Class.forName("android.os.ServiceManager").getMethod("getService", String.class).invoke(null, nombre);
        if (b == null) throw new IllegalStateException("el teléfono no tiene el servicio «" + nombre + "»");
        return Class.forName(interfaz + "$Stub").getMethod("asInterface", IBinder.class).invoke(null, b);
    }

    private static Method metodo(Object o, String nombre) {
        for (Method m : o.getClass().getMethods()) if (m.getName().equals(nombre)) return m;
        throw new IllegalStateException("esta versión de Android no tiene «" + nombre + "»");
    }

    /**
     * Arma los argumentos por TIPO: el objeto principal donde calza, el primer texto = paquete shell, los demás textos
     * null (la «attribution tag» de Android 12+), el oyente donde calza, el número = tipo Wi-Fi.
     */
    private static Object[] argumentos(Method m, Object principal, Object oyente) {
        Class<?>[] tipos = m.getParameterTypes();
        Object[] a = new Object[tipos.length];
        boolean paquetePuesto = false;
        for (int i = 0; i < tipos.length; i++) {
            Class<?> t = tipos[i];
            if (principal != null && t.isInstance(principal)) a[i] = principal;
            else if (oyente != null && t.isInstance(oyente)) a[i] = oyente;
            else if (t == String.class) { a[i] = paquetePuesto ? null : PAQUETE_SHELL; paquetePuesto = true; }
            else if (t == int.class) a[i] = TIPO_WIFI;
            else if (t == boolean.class) a[i] = false;
            else if (t == long.class) a[i] = 0L;
            else a[i] = null;
        }
        return a;
    }

    private static void poner(Object o, String campo, Object valor) {
        try {
            Field f = o.getClass().getField(campo);
            f.set(o, valor);
        } catch (Throwable ignored) { }   // el campo no existe en esta versión de Android
    }

    private static String firma(Method m) {
        StringBuilder s = new StringBuilder(m.getName()).append('(');
        Class<?>[] t = m.getParameterTypes();
        for (int i = 0; i < t.length; i++) s.append(i > 0 ? ", " : "").append(t[i].getSimpleName());
        return s.append(')').toString();
    }

    /** Los códigos de error de TetheringManager (TETHER_ERROR_*), en palabras. 1.0.1: la tabla de la 1.0.0 estaba corrida. */
    static String error(int c) {
        String t;
        switch (c) {
            case -1: t = "no contestó a tiempo"; break;
            case 1: case 4: t = "la Wi-Fi del teléfono no está disponible"; break;
            case 2: t = "el servicio de compartir internet no responde"; break;
            case 3: t = "el teléfono no permite compartir internet"; break;
            case 5: case 6: case 7: case 10: t = "error interno de Android"; break;
            case 8: case 9: t = "no se pudo activar el paso de internet (NAT)"; break;
            case 11: case 13: t = "el operador no autorizó compartir internet"; break;
            case 12: t = "no arrancó el servidor DHCP"; break;
            case 14: case 15: t = "falta el permiso de Shizuku"; break;
            case 16: case 17: t = "Android no reconoce el pedido"; break;
            case DUPLICADO: t = "ya hay otro pedido de compartir internet activo (apague la Zona Wi-Fi en Ajustes y pruebe de nuevo)"; break;
            default: t = "error desconocido";
        }
        return t + " (código " + c + ")";
    }

    private static String causa(Throwable t) {
        while (t.getCause() != null) t = t.getCause();
        String m = t.getMessage();
        return t.getClass().getSimpleName() + (m != null ? ": " + m : "");
    }

    private static String recortar(String s, int max) {
        return s.length() <= max ? s : s.substring(0, max) + "\n…";
    }

    private static String leer(InputStream in) throws Exception {
        try (InputStream i = in; ByteArrayOutputStream o = new ByteArrayOutputStream()) {
            byte[] b = new byte[8192];
            int n;
            while ((n = i.read(b)) > 0) o.write(b, 0, n);
            return o.toString("UTF-8");
        }
    }
}
