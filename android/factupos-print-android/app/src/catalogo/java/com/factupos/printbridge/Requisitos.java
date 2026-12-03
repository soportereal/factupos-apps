package com.factupos.printbridge;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.provider.Settings;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/**
 * REQUISITO para usar la app (dueño, 3-dic-2026, #4129): *«ponerlo como un requisito en la aplicación que debe estar
 * activada la actualización automática… y luego se abre solo si ya estaba abierto»*.
 * Tapa la app hasta que tenga los dos permisos:
 *   1) «Instalar apps desconocidas»  → se actualiza SOLA, sin preguntar (Actualizar.java);
 *   2) «Mostrar sobre otras apps»    → Android la deja volver a abrirse sola después de actualizarse.
 * Solo existe en la versión que se reparte por FactuPOS Apps: la de la Play Store la actualiza Google.
 * Se cierra sola apenas los dos quedan dados; «Atrás» saca de la app (no se puede saltar).
 */
public class Requisitos extends Activity {

    static final int AZUL = 0xFF1A4D80, VERDE = 0xFF16A34A, AMBAR = 0xFFB45309, GRIS = 0xFF64748B, FONDO = 0xFFEEF3FA;

    private LinearLayout raiz;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(AZUL);
        ScrollView sv = new ScrollView(this);
        sv.setFitsSystemWindows(true);
        sv.setBackgroundColor(FONDO);
        raiz = new LinearLayout(this);
        raiz.setOrientation(LinearLayout.VERTICAL);
        raiz.setPadding(dp(20), dp(24), dp(20), dp(24));
        sv.addView(raiz);
        setContentView(sv);
    }

    @Override
    protected void onResume() {
        super.onResume();
        Actualizar.marcarAbierta(this, true);
        if (Actualizar.requisitosListos(this)) { finish(); return; }
        pintar();
    }

    @Override
    protected void onPause() {
        Actualizar.marcarAbierta(this, false);
        super.onPause();
    }

    @Override
    public void onBackPressed() {
        finishAffinity();
    }

    private void pintar() {
        raiz.removeAllViews();
        raiz.addView(texto("Antes de usar FactuPOS Print", 22, AZUL, true));
        raiz.addView(texto("Para que la app esté siempre al día, Android tiene que dejarla actualizarse sola. "
                + "Son dos permisos y se dan UNA sola vez.", 15, 0xFF0F172A, false));
        paso("1. Actualizarse sola",
                "En la pantalla que se abre, active «Permitir de esta fuente».",
                Actualizar.puedeInstalar(this),
                () -> abrir(Actualizar.pantallaPermiso(this)));
        paso("2. Volver a abrirse sola después de actualizarse",
                "En la pantalla que se abre, active «Mostrar sobre otras apps».",
                Actualizar.puedeAbrirseSola(this),
                () -> abrir(new Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.parse("package:" + getPackageName()))));
        raiz.addView(texto("Cuando los dos estén en verde, la app sigue sola.", 13, GRIS, false));
    }

    private void paso(String titulo, String ayuda, boolean listo, Runnable accion) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(16), dp(14), dp(16), dp(14));
        GradientDrawable g = new GradientDrawable();
        g.setColor(0xFFFFFFFF);
        g.setCornerRadius(dp(12));
        c.setBackground(g);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-1, -2);
        lp.setMargins(0, dp(14), 0, 0);
        raiz.addView(c, lp);
        c.addView(texto((listo ? "✓ " : "✗ ") + titulo, 16, listo ? VERDE : AMBAR, true));
        if (listo) return;
        c.addView(texto(ayuda, 14, GRIS, false));
        Button bt = new Button(this);
        bt.setText("Activar");
        bt.setAllCaps(false);
        bt.setTextColor(0xFFFFFFFF);
        GradientDrawable gb = new GradientDrawable();
        gb.setColor(AMBAR);
        gb.setCornerRadius(dp(8));
        bt.setBackground(gb);
        bt.setOnClickListener(v -> accion.run());
        c.addView(bt);
    }

    private void abrir(Intent i) {
        try { startActivity(i); }
        catch (Exception e) { startActivity(new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:" + getPackageName()))); }
    }

    private TextView texto(String s, int sp, int color, boolean negrita) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(sp);
        t.setTextColor(color);
        t.setGravity(Gravity.START);
        if (negrita) t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setPadding(0, dp(4), 0, dp(4));
        return t;
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
