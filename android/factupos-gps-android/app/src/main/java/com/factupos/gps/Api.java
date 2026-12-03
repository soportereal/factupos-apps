package com.factupos.gps;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/** Habla con apis/gps/gps_app.php con el TOKEN DE AGENTE (#4005). Corre en hilo de fondo. */
public class Api {

    public static class Resp {
        public int codigo;            // 0 = no hubo conexión con ningún servidor
        public JSONObject json = new JSONObject();
        public boolean ok() { return codigo == 200 && json.optBoolean("ok"); }
        public String error() {
            String e = json.optString("error", "");
            return !e.isEmpty() ? e : (codigo == 0 ? "Sin conexión con el servidor" : "El servidor contestó " + codigo);
        }
    }

    static Resp post(String token, JSONObject cuerpo) {
        Resp ultima = new Resp();
        byte[] datos = cuerpo.toString().getBytes(StandardCharsets.UTF_8);
        for (String u : Config.URLS) {
            HttpURLConnection c = null;
            try {
                c = (HttpURLConnection) new URL(u).openConnection();
                c.setConnectTimeout(12000);
                c.setReadTimeout(25000);
                c.setRequestMethod("POST");
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                c.setRequestProperty("Authorization", "Bearer " + token);
                c.setFixedLengthStreamingMode(datos.length);
                OutputStream o = c.getOutputStream();
                o.write(datos);
                o.close();
                Resp r = new Resp();
                r.codigo = c.getResponseCode();
                InputStream in = r.codigo < 400 ? c.getInputStream() : c.getErrorStream();
                String txt = in == null ? "" : leer(in);
                try { r.json = new JSONObject(txt); } catch (Exception e) { r.json = new JSONObject(); }
                // contestó la API de verdad (JSON con «ok»): esa respuesta manda, bien o mal
                if (r.json.has("ok")) return r;
                ultima = r;
            } catch (Exception e) {
                // sin red o servidor caído: se prueba el siguiente
            } finally {
                if (c != null) c.disconnect();
            }
        }
        return ultima;
    }

    private static String leer(InputStream in) throws Exception {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) > 0) b.write(buf, 0, n);
        in.close();
        return b.toString("UTF-8");
    }
}
