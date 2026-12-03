package com.factupos.gps;

import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;

import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Los puntos que todavía no llegaron al servidor (#4005). Se guardan aquí apenas se toman, y se borran
 * SOLO cuando el servidor contestó que los recibió: sin internet se acumulan y salen después.
 */
public class Cola extends SQLiteOpenHelper {

    private static Cola uno;

    static synchronized Cola de(Context c) {
        if (uno == null) uno = new Cola(c.getApplicationContext());
        return uno;
    }

    private Cola(Context c) { super(c, "cola.db", null, 3); }

    @Override
    public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE punto (id INTEGER PRIMARY KEY AUTOINCREMENT, t INTEGER NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL,"
                + " acc REAL, vel REAL, bat INTEGER, lug TEXT, pais TEXT)");
    }

    @Override
    public void onUpgrade(SQLiteDatabase db, int a, int b) {
        if (a < 2) db.execSQL("ALTER TABLE punto ADD COLUMN lug TEXT");   // 1.2.0: la dirección por donde pasó
        if (a < 3) db.execSQL("ALTER TABLE punto ADD COLUMN pais TEXT");  // 1.3.0: el país, aparte
    }

    synchronized long agregar(long t, double lat, double lon, Float acc, Float vel, Integer bat, String lug, String pais) {
        ContentValues v = new ContentValues();
        v.put("t", t); v.put("lat", lat); v.put("lon", lon);
        if (acc != null) v.put("acc", acc);
        if (vel != null) v.put("vel", vel);
        if (bat != null) v.put("bat", bat);
        if (lug != null) v.put("lug", lug);
        if (pais != null) v.put("pais", pais);
        return getWritableDatabase().insert("punto", null, v);
    }

    /** La dirección llega después (se busca en segundo plano); si el punto ya salió, no pasa nada. */
    synchronized void ponerLugar(long id, String lug, String pais) {
        ContentValues v = new ContentValues();
        v.put("lug", lug);
        if (pais != null) v.put("pais", pais);
        getWritableDatabase().update("punto", v, "id = ?", new String[]{String.valueOf(id)});
    }

    synchronized int pendientes() {
        Cursor k = getReadableDatabase().rawQuery("SELECT COUNT(*) FROM punto", null);
        try { return k.moveToFirst() ? k.getInt(0) : 0; } finally { k.close(); }
    }

    /** Un lote de hasta n puntos, los más viejos primero. Devuelve [JSONArray puntos, long idHasta]. */
    synchronized Object[] lote(int n) throws Exception {
        Cursor k = getReadableDatabase().rawQuery("SELECT id, t, lat, lon, acc, vel, bat, lug, pais FROM punto ORDER BY id LIMIT " + n, null);
        JSONArray a = new JSONArray();
        long hasta = 0;
        try {
            while (k.moveToNext()) {
                JSONObject o = new JSONObject();
                hasta = k.getLong(0);
                o.put("t", k.getLong(1));
                o.put("lat", k.getDouble(2));
                o.put("lon", k.getDouble(3));
                if (!k.isNull(4)) o.put("acc", k.getDouble(4));
                if (!k.isNull(5)) o.put("vel", k.getDouble(5));
                if (!k.isNull(6)) o.put("bat", k.getInt(6));
                if (!k.isNull(7)) o.put("lug", k.getString(7));
                if (!k.isNull(8)) o.put("pais", k.getString(8));
                a.put(o);
            }
        } finally { k.close(); }
        return new Object[]{a, hasta};
    }

    synchronized void borrarHasta(long id) {
        getWritableDatabase().delete("punto", "id <= ?", new String[]{String.valueOf(id)});
    }

    synchronized void vaciar() {
        getWritableDatabase().delete("punto", null, null);
    }
}
