package com.factupos.wifi;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.DatagramPacket;
import java.net.Inet4Address;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.InterfaceAddress;
import java.net.MulticastSocket;
import java.net.NetworkInterface;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * 1.1.7 (dueño, 3-dic-2026): SERVIDOR DE NOMBRES PROPIO de la app — *«que la aplicación siempre le diga al iPhone cuál
 * es el proxy»* · *«no tiene que ser con la IP… voy a cambiar la IP»*.
 *
 * El iPhone (y Mac, Windows 10+, Android) resuelven los nombres que terminan en «.local» preguntando a TODA la red
 * (mDNS, el mismo sistema de las impresoras y AirPlay: 224.0.0.251, puerto 5353). Esta clase contesta
 * «factupos-wifi.local» con la IP que el teléfono tenga EN ESE MOMENTO en la red por donde llegó la pregunta.
 * Así cada equipo anota UNA vez «Servidor: factupos-wifi.local · Puerto: 8282» y sigue andando aunque la IP cambie.
 *
 * Corre en el proceso de Shizuku (uid 2000), igual que el proxy: el Honor descarta lo que entra desde la Zona hacia la
 * app (1.1.4). El puerto 5353 lo puede estar usando también Android: se comparte (SO_REUSEADDR), y a una pregunta por
 * un nombre que no es el nuestro no se contesta nada.
 */
public class NombreLocal {

    static final String NOMBRE = "factupos-wifi.local";
    static final InetAddress GRUPO;
    static final int PUERTO = 5353;
    static final int TTL = 120;

    static {
        InetAddress g = null;
        try { g = InetAddress.getByName("224.0.0.251"); } catch (Exception ignored) { }
        GRUPO = g;
    }

    private static NombreLocal unico;
    private volatile boolean vivo;
    private volatile String error;
    private volatile long preguntas, respuestas;
    private volatile String ultimaIp = "";
    private MulticastSocket ms;
    private final Set<String> unidas = new HashSet<>();

    static synchronized NombreLocal obtener() {
        if (unico == null) unico = new NombreLocal();
        return unico;
    }

    synchronized void iniciar() {
        if (vivo) return;
        vivo = true;
        Thread t = new Thread(this::escuchar, "nombre-local");
        t.setDaemon(true);
        t.start();
    }

    String resumen() {
        return (vivo && error == null ? "andando" : "✗ " + (error == null ? "apagado" : error))
                + " · preguntas " + preguntas + " · contestadas " + respuestas
                + (ultimaIp.isEmpty() ? "" : " · última IP dada " + ultimaIp);
    }

    boolean andando() { return vivo && error == null; }

    private void escuchar() {
        while (vivo) {
            try {
                MulticastSocket s = new MulticastSocket(null);
                s.setReuseAddress(true);
                s.bind(new InetSocketAddress(PUERTO));
                s.setTimeToLive(255);
                ms = s;
                unidas.clear();
                unirse();
                error = null;
                long proximaUnion = System.currentTimeMillis() + 15000;
                byte[] b = new byte[9000];
                s.setSoTimeout(5000);
                while (vivo) {
                    // La Zona Wi-Fi aparece y desaparece: cada 15 s se vuelve a anotar en el grupo de cada red nueva.
                    if (System.currentTimeMillis() > proximaUnion) { unirse(); proximaUnion = System.currentTimeMillis() + 15000; }
                    DatagramPacket p = new DatagramPacket(b, b.length);
                    try { s.receive(p); } catch (java.net.SocketTimeoutException e) { continue; }
                    atender(p);
                }
            } catch (Throwable t) {
                error = t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage();
                try { Thread.sleep(5000); } catch (InterruptedException e) { return; }
            }
        }
    }

    /** Se anota en 224.0.0.251 en cada red con IPv4 (la Zona Wi-Fi incluida). */
    private void unirse() {
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                if (!ni.isUp() || ni.isLoopback() || !ni.supportsMulticast()) continue;
                boolean v4 = false;
                for (InterfaceAddress a : ni.getInterfaceAddresses()) if (a.getAddress() instanceof Inet4Address) v4 = true;
                if (!v4 || unidas.contains(ni.getName())) continue;
                try {
                    ms.joinGroup(new InetSocketAddress(GRUPO, PUERTO), ni);
                    unidas.add(ni.getName());
                } catch (Throwable ignored) { }
            }
        } catch (Throwable ignored) { }
    }

    private void atender(DatagramPacket p) {
        byte[] d = p.getData();
        int n = p.getLength();
        if (n < 12) return;
        int flags = u16(d, 2);
        if ((flags & 0x8000) != 0) return;                          // es una respuesta, no una pregunta
        int qd = u16(d, 4);
        int o = 12;
        boolean nuestra = false, unicast = false;
        for (int i = 0; i < qd && o < n; i++) {
            StringBuilder nombre = new StringBuilder();
            o = leerNombre(d, n, o, nombre);
            if (o < 0 || o + 4 > n) return;
            int tipo = u16(d, o), clase = u16(d, o + 2);
            o += 4;
            if (nombre.toString().toLowerCase(Locale.ROOT).equals(NOMBRE) && (tipo == 1 || tipo == 255)) {
                nuestra = true;
                if ((clase & 0x8000) != 0) unicast = true;          // bit QU: «contestame a mí directo»
            }
        }
        if (!nuestra) return;
        preguntas++;
        InetAddress quien = p.getAddress();
        Inet4Address ip = ipHacia(quien);
        if (ip == null) return;
        ultimaIp = ip.getHostAddress();
        boolean viejo = p.getPort() != PUERTO;                       // pregunta «a la antigua» (DNS unicast al 5353)
        byte[] r = respuesta(viejo ? u16(d, 0) : 0, ip, viejo);
        try {
            if (viejo || unicast) ms.send(new DatagramPacket(r, r.length, quien, p.getPort()));
            if (!viejo) ms.send(new DatagramPacket(r, r.length, GRUPO, PUERTO));
            respuestas++;
        } catch (Throwable t) {
            error = "no pude contestar: " + t.getMessage();
        }
    }

    /** factupos-wifi.local → A <ip>. En la pregunta «a la antigua» se repite la pregunta y se copia el id. */
    private static byte[] respuesta(int id, Inet4Address ip, boolean conPregunta) {
        List<Byte> r = new ArrayList<>();
        agregar16(r, id);
        agregar16(r, 0x8400);                                        // respuesta, con autoridad
        agregar16(r, conPregunta ? 1 : 0);
        agregar16(r, 1);
        agregar16(r, 0);
        agregar16(r, 0);
        if (conPregunta) { nombre(r); agregar16(r, 1); agregar16(r, 1); }
        nombre(r);
        agregar16(r, 1);                                             // A
        agregar16(r, conPregunta ? 1 : 0x8001);                      // IN (+ «reemplaza lo que tengas guardado»)
        agregar16(r, TTL >> 16); agregar16(r, TTL & 0xFFFF);
        agregar16(r, 4);
        for (byte x : ip.getAddress()) r.add(x);
        byte[] b = new byte[r.size()];
        for (int i = 0; i < b.length; i++) b[i] = r.get(i);
        return b;
    }

    /** La IP de ESTE teléfono en la misma red que el equipo que pregunta (la de la Zona Wi-Fi). */
    static Inet4Address ipHacia(InetAddress quien) {
        if (!(quien instanceof Inet4Address)) return null;
        byte[] q = quien.getAddress();
        try {
            for (NetworkInterface ni : Collections.list(NetworkInterface.getNetworkInterfaces())) {
                for (InterfaceAddress a : ni.getInterfaceAddresses()) {
                    if (!(a.getAddress() instanceof Inet4Address) || a.getAddress().isLoopbackAddress()) continue;
                    if (mismaRed(q, a.getAddress().getAddress(), a.getNetworkPrefixLength())) return (Inet4Address) a.getAddress();
                }
            }
        } catch (Throwable ignored) { }
        // Si Android no muestra las interfaces: «ip -o -4 addr» (en este proceso, como shell, sí se ve).
        try {
            Process pr = new ProcessBuilder("ip", "-o", "-4", "addr", "show").redirectErrorStream(true).start();
            BufferedReader br = new BufferedReader(new InputStreamReader(pr.getInputStream()));
            String l;
            while ((l = br.readLine()) != null) {
                java.util.regex.Matcher m = java.util.regex.Pattern.compile("inet (\\d+\\.\\d+\\.\\d+\\.\\d+)/(\\d+)").matcher(l);
                if (!m.find()) continue;
                InetAddress a = InetAddress.getByName(m.group(1));
                if (!a.isLoopbackAddress() && mismaRed(q, a.getAddress(), Integer.parseInt(m.group(2)))) return (Inet4Address) a;
            }
        } catch (Throwable ignored) { }
        return null;
    }

    static boolean mismaRed(byte[] a, byte[] b, int prefijo) {
        if (prefijo <= 0 || prefijo > 32) return false;
        int x = ((a[0] & 255) << 24) | ((a[1] & 255) << 16) | ((a[2] & 255) << 8) | (a[3] & 255);
        int y = ((b[0] & 255) << 24) | ((b[1] & 255) << 16) | ((b[2] & 255) << 8) | (b[3] & 255);
        int m = prefijo == 32 ? -1 : ~((1 << (32 - prefijo)) - 1);
        return (x & m) == (y & m);
    }

    private static void nombre(List<Byte> r) {
        for (String parte : NOMBRE.split("\\.")) {
            r.add((byte) parte.length());
            for (char c : parte.toCharArray()) r.add((byte) c);
        }
        r.add((byte) 0);
    }

    /** Lee un nombre DNS (con punteros de compresión); devuelve dónde sigue el paquete, o -1 si viene mal. */
    static int leerNombre(byte[] d, int n, int o, StringBuilder sb) {
        int fin = -1, saltos = 0;
        while (o < n) {
            int len = d[o] & 255;
            if (len == 0) { o++; break; }
            if ((len & 0xC0) == 0xC0) {
                if (o + 1 >= n || ++saltos > 10) return -1;
                if (fin < 0) fin = o + 2;
                o = ((len & 0x3F) << 8) | (d[o + 1] & 255);
                continue;
            }
            if (o + 1 + len > n) return -1;
            if (sb.length() > 0) sb.append('.');
            sb.append(new String(d, o + 1, len, java.nio.charset.StandardCharsets.ISO_8859_1));
            o += 1 + len;
        }
        return fin >= 0 ? fin : o;
    }

    private static int u16(byte[] d, int o) { return ((d[o] & 255) << 8) | (d[o + 1] & 255); }

    private static void agregar16(List<Byte> r, int v) { r.add((byte) (v >> 8)); r.add((byte) v); }
}
