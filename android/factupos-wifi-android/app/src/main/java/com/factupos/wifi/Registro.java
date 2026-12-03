package com.factupos.wifi;

import android.content.Context;
import android.content.SharedPreferences;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * FactuPOS Wi-Fi 1.0.2 (#4129) — dueño: «que registre los dispositivos que se conecten con su MAC».
 * Cada equipo que se conecta queda anotado por su MAC: IP, nombre (lo pone el usuario), primera y última vez, y
 * cuántas veces se ha conectado. Lo alimentan la pantalla y MonitorService (este, con la app cerrada).
 * Se guarda en el teléfono (SharedPreferences), hasta MAXIMO equipos: si se pasa, sale el que hace más que no viene.
 */
public class Registro {

    static final int MAXIMO = 300;

    /** Lo que se leyó del sistema en una vuelta. */
    static class Lectura {
        int ap = -1;
        long rx, tx;
        List<String> ifaces = new ArrayList<>();
        List<String[]> clientes = new ArrayList<>();   // {mac, ip}
        String error;
        String ipZona;   // 1.1.3: IP del teléfono en la Zona Wi-Fi = servidor del proxy
        ProxyServer.Resumen proxy;   // 1.1.4: el proxy corre en el proceso de shell

        boolean encendida() { return ap == 13 || (ap == -1 && !ifaces.isEmpty()); }

        static Lectura de(String json) {
            Lectura l = new Lectura();
            try {
                JSONObject o = new JSONObject(json);
                l.ap = o.optInt("ap", -1);
                l.rx = o.optLong("rx", 0);
                l.tx = o.optLong("tx", 0);
                l.error = o.optString("error", null);
                l.ipZona = o.optString("ipZona", null);
                l.proxy = ProxyServer.Resumen.de(o.optJSONObject("proxy"));
                JSONArray a = o.optJSONArray("ifaces");
                if (a != null) for (int i = 0; i < a.length(); i++) l.ifaces.add(a.getString(i));
                JSONArray c = o.optJSONArray("clientes");
                if (c != null) for (int i = 0; i < c.length(); i++)
                    l.clientes.add(new String[]{c.getJSONObject(i).optString("mac"), c.getJSONObject(i).optString("ip")});
            } catch (Exception e) {
                l.error = e.getMessage();
            }
            return l;
        }
    }

    /** Un equipo del registro. */
    static class Equipo {
        String mac, ip, nombre;
        long primera, ultima;
        long sube, baja;      // 1.1.0: bytes que pasaron por el proxy de la app (acumulado)
        int veces;
        boolean conectado;
    }

    private static SharedPreferences p(Context c) { return c.getSharedPreferences("registro", Context.MODE_PRIVATE); }

    private static synchronized JSONObject cargar(Context c) {
        try { return new JSONObject(p(c).getString("equipos", "{}")); } catch (Exception e) { return new JSONObject(); }
    }

    /** Anota a los conectados ahora. Un equipo «vuelve» (veces + 1) cuando no estaba en la vuelta anterior. */
    static synchronized void anotar(Context c, Lectura l) {
        if (!l.encendida()) {
            p(c).edit().putString("antes", "[]").apply();
            return;
        }
        JSONObject todos = cargar(c);
        Set<String> antes = new HashSet<>();
        try { JSONArray a = new JSONArray(p(c).getString("antes", "[]")); for (int i = 0; i < a.length(); i++) antes.add(a.getString(i)); }
        catch (Exception ignored) { }
        long ahora = System.currentTimeMillis();
        JSONArray ahoraMacs = new JSONArray();
        try {
            for (String[] cl : l.clientes) {
                String mac = cl[0].toLowerCase(Locale.ROOT);
                if (mac.isEmpty()) continue;
                ahoraMacs.put(mac);
                JSONObject e = todos.optJSONObject(mac);
                if (e == null) { e = new JSONObject(); e.put("primera", ahora); e.put("veces", 0); e.put("nombre", ""); }
                if (!antes.contains(mac)) e.put("veces", e.optInt("veces", 0) + 1);
                if (!cl[1].isEmpty()) e.put("ip", cl[1]);
                e.put("ultima", ahora);
                todos.put(mac, e);
            }
            recortar(todos);
        } catch (Exception ignored) { }
        p(c).edit().putString("equipos", todos.toString()).putString("antes", ahoraMacs.toString()).apply();
    }

    /** Todos los equipos, el más reciente primero; marca los conectados ahora. */
    static synchronized List<Equipo> lista(Context c, Lectura l) {
        Set<String> conectados = new HashSet<>();
        if (l != null && l.encendida()) for (String[] cl : l.clientes) conectados.add(cl[0].toLowerCase(Locale.ROOT));
        JSONObject todos = cargar(c);
        List<Equipo> r = new ArrayList<>();
        Iterator<String> it = todos.keys();
        while (it.hasNext()) {
            String mac = it.next();
            JSONObject o = todos.optJSONObject(mac);
            if (o == null) continue;
            Equipo e = new Equipo();
            e.mac = mac;
            e.ip = o.optString("ip", "");
            e.nombre = o.optString("nombre", "");
            e.primera = o.optLong("primera", 0);
            e.ultima = o.optLong("ultima", 0);
            e.veces = o.optInt("veces", 0);
            e.sube = o.optLong("sube", 0);
            e.baja = o.optLong("baja", 0);
            e.conectado = conectados.contains(mac);
            r.add(e);
        }
        Collections.sort(r, (a, b) -> a.conectado != b.conectado ? (a.conectado ? -1 : 1) : Long.compare(b.ultima, a.ultima));
        return r;
    }

    /**
     * 1.1.0: suma lo que contó el proxy (por IP) al equipo que tiene esa IP (el más reciente, por si una IP se reusó).
     * Si la IP todavía no tiene MAC conocida, se anota aparte como «ip:<IP>» para no perder el consumo.
     */
    static synchronized void sumarTrafico(Context c, java.util.Map<String, long[]> porIp) {
        if (porIp.isEmpty()) return;
        JSONObject todos = cargar(c);
        try {
            for (java.util.Map.Entry<String, long[]> e : porIp.entrySet()) {
                String ip = e.getKey().replace("::ffff:", "");
                String mac = null;
                long mejor = -1;
                Iterator<String> it = todos.keys();
                while (it.hasNext()) {
                    String k = it.next();
                    JSONObject o = todos.getJSONObject(k);
                    if (ip.equals(o.optString("ip")) && o.optLong("ultima", 0) > mejor) { mejor = o.optLong("ultima", 0); mac = k; }
                }
                if (mac == null) mac = "ip:" + ip;
                JSONObject o = todos.optJSONObject(mac);
                if (o == null) {
                    o = new JSONObject();
                    long ahora = System.currentTimeMillis();
                    o.put("ip", ip).put("primera", ahora).put("ultima", ahora).put("veces", 1).put("nombre", "");
                }
                o.put("sube", o.optLong("sube", 0) + e.getValue()[0]);
                o.put("baja", o.optLong("baja", 0) + e.getValue()[1]);
                todos.put(mac, o);
            }
            recortar(todos);
        } catch (Exception ignored) { }
        p(c).edit().putString("equipos", todos.toString()).apply();
    }

    static synchronized void nombrar(Context c, String mac, String nombre) {
        JSONObject todos = cargar(c);
        JSONObject e = todos.optJSONObject(mac);
        if (e == null) return;
        try { e.put("nombre", nombre.trim()); todos.put(mac, e); } catch (Exception ignored) { }
        p(c).edit().putString("equipos", todos.toString()).apply();
    }

    static synchronized String nombre(Context c, String mac) {
        JSONObject e = cargar(c).optJSONObject(mac.toLowerCase(Locale.ROOT));
        return e == null ? "" : e.optString("nombre", "");
    }

    static synchronized void borrar(Context c) {
        p(c).edit().putString("equipos", "{}").putString("antes", "[]").apply();
    }

    private static void recortar(JSONObject todos) throws Exception {
        while (todos.length() > MAXIMO) {
            String viejo = null;
            long min = Long.MAX_VALUE;
            Iterator<String> it = todos.keys();
            while (it.hasNext()) {
                String k = it.next();
                long u = todos.getJSONObject(k).optLong("ultima", 0);
                if (u < min) { min = u; viejo = k; }
            }
            if (viejo == null) return;
            todos.remove(viejo);
        }
    }

    /** 1536000 → «1,5 MB». */
    static String bytes(long b) {
        if (b < 1024) return b + " B";
        if (b < 1024L * 1024) return String.format(Locale.US, "%.0f KB", b / 1024.0);
        if (b < 1024L * 1024 * 1024) return String.format(Locale.US, "%.1f MB", b / 1048576.0).replace('.', ',');
        return String.format(Locale.US, "%.2f GB", b / 1073741824.0).replace('.', ',');
    }
}
