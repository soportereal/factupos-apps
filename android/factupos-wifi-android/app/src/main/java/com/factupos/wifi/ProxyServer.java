package com.factupos.wifi;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;

/**
 * FactuPOS Wi-Fi 1.1.0 (#4129) — el PROXY. Dueño (3-dic-2026): *«la idea es que obligatoriamente todas las peticiones y
 * todos los datos pasen por la aplicación que está compartiendo internet»* · *«todas las peticiones deben aparecer como si
 * ocurrieran en el mismo teléfono, no externo»*.
 *
 * Proxy HTTP en el puerto 8282 de todas las interfaces del teléfono. Cada equipo lo anota UNA vez en su Wi-Fi
 * (Proxy › Manual › 192.168.43.1 : 8282). La app abre la conexión de salida ella misma, así que para el operador es
 * tráfico del propio teléfono (no «compartir internet»), y los nombres los resuelve el teléfono.
 *   · CONNECT host:puerto → túnel (HTTPS y cualquier otro protocolo que el equipo mande por el proxy).
 *   · GET/POST http://…   → se reenvía al servidor con la ruta relativa y «Connection: close».
 * Cuenta los bytes por IP del equipo (subida = equipo → internet, bajada = internet → equipo); MonitorService los
 * pasa cada 15 s al Registro, que los guarda por MAC.
 */
public class ProxyServer {

    static final int PUERTO = 8282;
    static final int MAX_CABECERA = 64 * 1024;

    private static ProxyServer unico;

    /** Bytes por IP desde la última vez que se recogieron: {subida, bajada}. */
    private final ConcurrentHashMap<String, long[]> pendiente = new ConcurrentHashMap<>();
    final AtomicInteger abiertas = new AtomicInteger();
    /** 1.1.2: cuántas conexiones de OTROS equipos llegaron y de quién fue la última — dice si el equipo llega a la app. */
    final AtomicLong recibidas = new AtomicLong();
    volatile String ultimoEquipo = "";
    volatile long ultimaVez = 0;
    final AtomicLong subidaTotal = new AtomicLong(), bajadaTotal = new AtomicLong();
    private volatile ServerSocket ss;
    private volatile boolean vivo;
    private ExecutorService hilos;
    volatile String error;

    static synchronized ProxyServer obtener() {
        if (unico == null) unico = new ProxyServer();
        return unico;
    }

    boolean corriendo() { return vivo && ss != null && !ss.isClosed(); }

    synchronized void iniciar() {
        if (vivo) return;
        vivo = true;
        error = null;
        hilos = Executors.newCachedThreadPool();
        Thread t = new Thread(this::aceptar, "proxy");
        t.setDaemon(true);
        t.start();
    }

    synchronized void detener() {
        vivo = false;
        try { if (ss != null) ss.close(); } catch (IOException ignored) { }
        ss = null;
        if (hilos != null) hilos.shutdownNow();
    }

    /** Lo acumulado por IP desde la última llamada (y lo deja en cero). */
    Map<String, long[]> recoger() {
        Map<String, long[]> r = new HashMap<>();
        for (String ip : pendiente.keySet()) {
            long[] v = pendiente.remove(ip);
            if (v != null) synchronized (v) { r.put(ip, new long[]{v[0], v[1]}); }
        }
        return r;
    }

    /** 1.1.4: totales para la pantalla (y, con recoger, los bytes por IP desde la última vez). */
    org.json.JSONObject resumen(boolean recoger) {
        org.json.JSONObject o = new org.json.JSONObject();
        try {
            o.put("corriendo", corriendo()).put("error", error == null ? "" : error)
             .put("abiertas", abiertas.get()).put("recibidas", recibidas.get())
             .put("ultimo", ultimoEquipo).put("ultimaVez", ultimaVez)
             .put("sube", subidaTotal.get()).put("baja", bajadaTotal.get());
            if (recoger) {
                org.json.JSONObject por = new org.json.JSONObject();
                for (Map.Entry<String, long[]> e : recoger().entrySet())
                    por.put(e.getKey(), new org.json.JSONArray().put(e.getValue()[0]).put(e.getValue()[1]));
                o.put("porIp", por);
            }
        } catch (Exception ignored) { }
        return o;
    }

    /** 1.1.4: lo mismo leído del otro proceso (el de shell), para la pantalla y el monitor. */
    static class Resumen {
        boolean corriendo, nombreAnda; String error = "", ultimo = "", nombre = ""; long abiertas, recibidas, ultimaVez, sube, baja;
        Map<String, long[]> porIp = new HashMap<>();

        static Resumen de(org.json.JSONObject o) {
            Resumen r = new Resumen();
            if (o == null) return null;
            r.corriendo = o.optBoolean("corriendo"); r.error = o.optString("error", "");
            r.abiertas = o.optLong("abiertas"); r.recibidas = o.optLong("recibidas");
            r.ultimo = o.optString("ultimo", ""); r.ultimaVez = o.optLong("ultimaVez");
            r.sube = o.optLong("sube"); r.baja = o.optLong("baja");
            r.nombre = o.optString("nombre", ""); r.nombreAnda = o.optBoolean("nombreAnda");
            org.json.JSONObject p = o.optJSONObject("porIp");
            if (p != null) {
                java.util.Iterator<String> it = p.keys();
                while (it.hasNext()) {
                    String ip = it.next();
                    org.json.JSONArray a = p.optJSONArray(ip);
                    if (a != null) r.porIp.put(ip, new long[]{a.optLong(0), a.optLong(1)});
                }
            }
            return r;
        }
    }

    private void aceptar() {
        while (vivo) {
            try {
                ServerSocket s = new ServerSocket();
                s.setReuseAddress(true);
                s.bind(new InetSocketAddress(PUERTO), 200);
                ss = s;
                error = null;
                while (vivo) {
                    final Socket c = s.accept();
                    hilos.execute(() -> atender(c));
                }
            } catch (Throwable t) {
                if (!vivo) return;
                error = t.getMessage();
                try { Thread.sleep(3000); } catch (InterruptedException e) { return; }   // reintenta (puerto ocupado, etc.)
            }
        }
    }

    private void atender(Socket c) {
        String ip = c.getInetAddress().getHostAddress();
        abiertas.incrementAndGet();
        if (!c.getInetAddress().isLoopbackAddress() && !ip.equals(c.getLocalAddress().getHostAddress())) {
            recibidas.incrementAndGet();
            ultimoEquipo = ip.replace("::ffff:", "");
            ultimaVez = System.currentTimeMillis();
        }
        Socket s = null;
        try {
            c.setSoTimeout(30000);
            c.setTcpNoDelay(true);
            InputStream in = c.getInputStream();
            OutputStream out = c.getOutputStream();
            String linea = leerLinea(in);
            if (linea == null || linea.isEmpty()) return;
            List<String> cab = new ArrayList<>();
            int largo = linea.length();
            String l;
            while ((l = leerLinea(in)) != null && !l.isEmpty()) {
                cab.add(l);
                largo += l.length() + 2;
                if (largo > MAX_CABECERA) return;
            }
            contar(ip, largo + 4, 0);
            String[] p = linea.split(" ");
            if (p.length < 3) { responder(out, 400, "Pedido mal formado"); return; }
            String metodo = p[0].toUpperCase(Locale.ROOT);

            if (metodo.equals("CONNECT")) {
                String[] hp = hostPuerto(p[1], 443);
                s = conectar(hp[0], Integer.parseInt(hp[1]));
                if (s == null) { responder(out, 502, "No se pudo llegar a " + p[1]); return; }
                byte[] ok = "HTTP/1.1 200 Connection established\r\n\r\n".getBytes(StandardCharsets.ISO_8859_1);
                out.write(ok);
                out.flush();
                contar(ip, 0, ok.length);
            } else {
                // http://host[:puerto]/ruta  →  ruta relativa al servidor
                String url = p[1];
                // 1.1.1: configuración AUTOMÁTICA — el equipo pide http://<teléfono>:8282/proxy.pac (o wpad.dat)
                if (url.startsWith("/")) { pac(out, c); return; }
                if (!url.regionMatches(true, 0, "http://", 0, 7)) { responder(out, 400, "Solo proxy HTTP"); return; }
                String resto = url.substring(7);
                int barra = resto.indexOf('/');
                String autoridad = barra < 0 ? resto : resto.substring(0, barra);
                String ruta = barra < 0 ? "/" : resto.substring(barra);
                String[] hp = hostPuerto(autoridad, 80);
                s = conectar(hp[0], Integer.parseInt(hp[1]));
                if (s == null) { responder(out, 502, "No se pudo llegar a " + autoridad); return; }
                StringBuilder req = new StringBuilder(p[0]).append(' ').append(ruta).append(' ').append(p[2]).append("\r\n");
                for (String h : cab) {
                    String n = h.toLowerCase(Locale.ROOT);
                    if (n.startsWith("proxy-") || n.startsWith("connection:") || n.startsWith("keep-alive:")) continue;
                    req.append(h).append("\r\n");
                }
                req.append("Connection: close\r\n\r\n");
                s.getOutputStream().write(req.toString().getBytes(StandardCharsets.ISO_8859_1));
            }

            // De acá en adelante, bytes en las dos direcciones hasta que uno de los dos cierre.
            c.setSoTimeout(0);
            final Socket fs = s;
            hilos.execute(() -> tubo(in, fs, ip, true, c));
            tubo(s.getInputStream(), c, ip, false, s);
        } catch (Throwable ignored) {
        } finally {
            cerrar(c);
            cerrar(s);
            abiertas.decrementAndGet();
        }
    }

    /** Copia de «desde» al socket «hacia»; al terminar cierra «otro» para que la otra dirección también termine. */
    private void tubo(InputStream desde, Socket hacia, String ip, boolean subida, Socket otro) {
        byte[] b = new byte[16384];
        try {
            OutputStream o = hacia.getOutputStream();
            int n;
            while ((n = desde.read(b)) > 0) {
                o.write(b, 0, n);
                if (subida) contar(ip, n, 0); else contar(ip, 0, n);
            }
        } catch (Throwable ignored) {
        } finally {
            cerrar(hacia);
            cerrar(otro);
        }
    }

    private void contar(String ip, long sube, long baja) {
        long[] v = pendiente.computeIfAbsent(ip, k -> new long[2]);
        synchronized (v) { v[0] += sube; v[1] += baja; }
        if (sube > 0) subidaTotal.addAndGet(sube);
        if (baja > 0) bajadaTotal.addAndGet(baja);
    }

    /** La conexión de salida la abre el TELÉFONO, por su red (datos móviles): sale como tráfico propio. */
    private static Socket conectar(String host, int puerto) {
        try {
            Socket s = new Socket();
            s.connect(new InetSocketAddress(host, puerto), 15000);
            s.setTcpNoDelay(true);
            s.setKeepAlive(true);
            return s;
        } catch (Throwable t) {
            return null;
        }
    }

    /** «host:443», «[2001:db8::1]:443» o «host» → {host, puerto}. */
    static String[] hostPuerto(String s, int defecto) {
        if (s.startsWith("[")) {
            int f = s.indexOf(']');
            String h = s.substring(1, f);
            String pu = s.length() > f + 2 && s.charAt(f + 1) == ':' ? s.substring(f + 2) : String.valueOf(defecto);
            return new String[]{h, pu};
        }
        int d = s.lastIndexOf(':');
        if (d > 0 && s.indexOf(':') == d) return new String[]{s.substring(0, d), s.substring(d + 1)};
        return new String[]{s, String.valueOf(defecto)};
    }

    /**
     * 1.1.1 (#4129): archivo PAC para «Configurar proxy › Automático» (iPhone) / «Proxy › Configuración automática»
     * (Android). Dice «todo por este proxy», con la IP por la que el equipo llegó (sirve aunque la IP no sea la fija).
     * Sin DIRECT: en modo «solo red local» no hay salida directa, y la regla del dueño es que TODO pase por la app.
     */
    private static void pac(OutputStream out, Socket c) {
        try {
            String ip = c.getLocalAddress().getHostAddress().replace("::ffff:", "");
            if (ip.contains(":")) ip = "[" + ip + "]";
            byte[] cuerpo = ("function FindProxyForURL(url, host) {\n  return \"PROXY " + ip + ":" + PUERTO + "\";\n}\n")
                    .getBytes(StandardCharsets.UTF_8);
            String r = "HTTP/1.1 200 OK\r\nContent-Type: application/x-ns-proxy-autoconfig\r\nContent-Length: " + cuerpo.length
                    + "\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n";
            out.write(r.getBytes(StandardCharsets.ISO_8859_1));
            out.write(cuerpo);
            out.flush();
        } catch (Throwable ignored) { }
    }

    private static void responder(OutputStream out, int codigo, String texto) {
        try {
            byte[] cuerpo = texto.getBytes(StandardCharsets.UTF_8);
            String r = "HTTP/1.1 " + codigo + " " + (codigo == 400 ? "Bad Request" : "Bad Gateway") + "\r\n"
                    + "Content-Type: text/plain; charset=utf-8\r\nContent-Length: " + cuerpo.length + "\r\nConnection: close\r\n\r\n";
            out.write(r.getBytes(StandardCharsets.ISO_8859_1));
            out.write(cuerpo);
            out.flush();
        } catch (Throwable ignored) { }
    }

    /** Lee una línea terminada en \n (sin \r), byte por byte para no comerse lo que viene después. */
    private static String leerLinea(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream(128);
        int c;
        while ((c = in.read()) != -1) {
            if (c == '\n') break;
            if (c != '\r') b.write(c);
            if (b.size() > 16384) return null;
        }
        if (c == -1 && b.size() == 0) return null;
        return b.toString("ISO-8859-1");
    }

    private static void cerrar(Socket s) {
        try { if (s != null) s.close(); } catch (Throwable ignored) { }
    }
}
