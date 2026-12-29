package com.factupos.printbridge;

import android.Manifest;
import android.bluetooth.BluetoothAdapter;
import android.bluetooth.BluetoothDevice;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.Settings;
import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;

import androidx.appcompat.app.AlertDialog;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.app.ActivityCompat;
import androidx.core.content.ContextCompat;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;

/**
 * PrinterProfilesActivity - Gestión de las impresoras configuradas.
 *
 * Cada perfil es una impresora Y una cola del servidor. Reemplaza al modelo de
 * "una sola impresora activa": una tablet puede atender su USB propia y a la vez
 * una impresora de red.
 *
 * La lista de dispositivos detectados (BT pareados, USB, serial) se usa solo dentro
 * del diálogo de edición, para elegir la dirección sin escribirla a mano.
 */
public class PrinterProfilesActivity extends AppCompatActivity {

    private PrinterProfileStore store;
    private LinearLayout listContainer;   // tarjetas de impresoras
    private TextView txtVacio;
    private LinearLayout cajaEstado;      // tarjeta de estado (se tiñe según conecte o no)
    private View puntoEstado;             // punto de color del estado
    private TextView txtEstadoCola;       // «Conectado» / «Sin impresoras configuradas»…
    private TextView txtEstadoUrl;        // ws://… (o qué hacer)
    private int ultimoEstado = -99;
    private TextView txtCantidad;         // pastilla con la cantidad de impresoras
    private TextView txtImpresos, txtErrores, txtEnCola;
    private TextView txtLog;              // terminal del log
    private androidx.core.widget.NestedScrollView scrollLog;
    private TextView txtIdVersion;        // "ID · vX.X" del header
    private Button btnEditar, btnProbar, btnQuitar;
    private TextView txtSelHint;          // «Tocá una impresora…» / «Seleccionada: …»

    private PrinterProfile seleccionado;  // tarjeta seleccionada (Editar/Quitar/Probar actúan sobre esta)

    private final Handler poll = new Handler(Looper.getMainLooper());

    // Paleta 3.9.9 (#4163): azul FactuPOS sobre fondo gris claro, tarjetas blancas redondeadas.
    private static final int NAVY    = 0xFF0F2A4A;   // encabezado (inicio del degradado)
    private static final int NAVY2   = 0xFF1E40AF;   // encabezado (fin del degradado)
    private static final int AZUL    = 0xFF2563EB;   // acción principal
    private static final int VERDE   = 0xFF059669;
    private static final int ROJO    = 0xFFDC2626;
    private static final int GRIS    = 0xFF475569;
    private static final int FONDO   = 0xFFF1F5F9;
    private static final int BORDE   = 0xFFE2E8F0;
    private static final int TEXTO   = 0xFF0F172A;
    private static final int TEXTO2  = 0xFF64748B;

    private int dp(float v) {
        return (int) (v * getResources().getDisplayMetrics().density + 0.5f);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        store = new PrinterProfileStore(this);

        // Esta pantalla ahora es el inicio de la app: arranca el servicio y pide permisos
        // (antes lo hacía MainActivity, que dejó de ser el launcher).
        iniciarServicio();
        solicitarPermisos();
        solicitarWhitelistBateria();

        setContentView(construirPantalla());
    }

    /**
     * Pantalla de inicio. 3.9.9 (#4163): tarjetas en vez de la tabla de 5 columnas (en el celular partía
     * los títulos), «+ Agregar impresora» destacado y Editar/Probar/Quitar en su propia fila.
     * Todo va dentro de un NestedScrollView: entra en cualquier pantalla y el log scrollea por dentro.
     */
    private View construirPantalla() {
        androidx.core.widget.NestedScrollView scroll = new androidx.core.widget.NestedScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(FONDO);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(0, 0, 0, dp(14));
        scroll.addView(root, new android.widget.FrameLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT));

        // ───── Encabezado con degradado ─────
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        GradientDrawable deg = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{NAVY, NAVY2});
        deg.setCornerRadii(new float[]{0, 0, 0, 0, dp(22), dp(22), dp(22), dp(22)});
        header.setBackground(deg);
        header.setPadding(dp(20), dp(18), dp(16), dp(20));

        LinearLayout tit = new LinearLayout(this);
        tit.setOrientation(LinearLayout.VERTICAL);
        tit.setLayoutParams(new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));

        TextView titulo = new TextView(this);
        titulo.setText("FactuPOS Print");
        titulo.setTextColor(Color.WHITE);
        titulo.setTextSize(22);
        titulo.setTypeface(Typeface.DEFAULT_BOLD);
        tit.addView(titulo);

        TextView sub = new TextView(this);
        sub.setText("Impresión de tiquetes y comandas");
        sub.setTextColor(0xFFBFDBFE);
        sub.setTextSize(12);
        tit.addView(sub);

        txtIdVersion = new TextView(this);
        txtIdVersion.setTextColor(0xFFDBEAFE);
        txtIdVersion.setTextSize(11);
        txtIdVersion.setTypeface(Typeface.DEFAULT_BOLD);
        txtIdVersion.setPadding(dp(10), dp(4), dp(10), dp(4));
        txtIdVersion.setBackground(forma(0x26FFFFFF, 20, 0));
        LinearLayout.LayoutParams ilp = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        ilp.topMargin = dp(8);
        tit.addView(txtIdVersion, ilp);
        header.addView(tit);

        // #4163: «Buscar actualización» pasó de la fila de abajo a un ícono junto al engranaje.
        TextView btnAct = iconoHeader("\u21BB", "Buscar actualización", v -> buscarActualizacion());
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(dp(46), dp(46));
        alp.setMarginStart(dp(10));
        header.addView(btnAct, alp);

        TextView btnGear = new TextView(this);
        btnGear.setText("⚙︎");          // ⚙ en trazo (sin el emoji 3D)
        btnGear.setTextSize(22);
        btnGear.setTextColor(Color.WHITE);
        btnGear.setGravity(Gravity.CENTER);
        btnGear.setBackground(conToque(forma(0x26FFFFFF, 14, 0), 0x40FFFFFF));
        btnGear.setContentDescription("Ajustes del servidor");
        btnGear.setClickable(true);
        btnGear.setOnClickListener(v -> mostrarDialogoServidor());
        LinearLayout.LayoutParams glp = new LinearLayout.LayoutParams(dp(46), dp(46));
        glp.setMarginStart(dp(10));
        header.addView(btnGear, glp);

        root.addView(header);

        // ───── Tarjeta de estado (● Conectado · ws://…) ─────
        cajaEstado = new LinearLayout(this);
        cajaEstado.setOrientation(LinearLayout.HORIZONTAL);
        cajaEstado.setGravity(Gravity.CENTER_VERTICAL);
        cajaEstado.setPadding(dp(14), dp(12), dp(14), dp(12));
        cajaEstado.setBackground(forma(Color.WHITE, 14, BORDE));
        puntoEstado = new View(this);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams(dp(10), dp(10));
        plp.setMarginEnd(dp(12));
        cajaEstado.addView(puntoEstado, plp);
        LinearLayout colEstado = new LinearLayout(this);
        colEstado.setOrientation(LinearLayout.VERTICAL);
        txtEstadoCola = new TextView(this);
        txtEstadoCola.setTextSize(14);
        txtEstadoCola.setTypeface(Typeface.DEFAULT_BOLD);
        colEstado.addView(txtEstadoCola);
        txtEstadoUrl = new TextView(this);
        txtEstadoUrl.setTextSize(12);
        txtEstadoUrl.setTextColor(TEXTO2);
        colEstado.addView(txtEstadoUrl);
        cajaEstado.addView(colEstado, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        root.addView(cajaEstado, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 16, 14, 16, 0));

        // ───── Título «Impresoras» + cantidad ─────
        LinearLayout filaTit = new LinearLayout(this);
        filaTit.setGravity(Gravity.CENTER_VERTICAL);
        filaTit.addView(tituloSeccion("Impresoras"),
            new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        txtCantidad = new TextView(this);
        txtCantidad.setTextSize(11);
        txtCantidad.setTypeface(Typeface.DEFAULT_BOLD);
        txtCantidad.setTextColor(AZUL);
        txtCantidad.setPadding(dp(10), dp(3), dp(10), dp(3));
        txtCantidad.setBackground(forma(0xFFDBEAFE, 20, 0));
        filaTit.addView(txtCantidad);
        root.addView(filaTit, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 18, 18, 18, 8));

        // ───── Tarjetas (o el aviso de «todavía no hay») ─────
        txtVacio = new TextView(this);
        txtVacio.setText("Todavía no hay impresoras.\nTocá «+ Agregar impresora» para configurar la primera.");
        txtVacio.setTextSize(13);
        txtVacio.setTextColor(TEXTO2);
        txtVacio.setGravity(Gravity.CENTER);
        txtVacio.setLineSpacing(dp(2), 1f);
        txtVacio.setPadding(dp(16), dp(26), dp(16), dp(26));
        GradientDrawable vac = forma(Color.WHITE, 14, 0);
        vac.setStroke(dp(1.5f), 0xFFCBD5E1, dp(6), dp(4));
        txtVacio.setBackground(vac);
        root.addView(txtVacio, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 16, 0, 16, 0));

        listContainer = new LinearLayout(this);
        listContainer.setOrientation(LinearLayout.VERTICAL);
        root.addView(listContainer, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 16, 0, 16, 0));

        // ───── Acciones ─────
        root.addView(boton("+  Agregar impresora", AZUL, true, v -> mostrarDialogo(null)),
            margenes(dp(50), 16, 12, 16, 0));

        LinearLayout acciones = new LinearLayout(this);
        btnEditar = boton("Editar", NAVY2, false, v -> conSeleccion(this::mostrarDialogo));
        btnProbar = boton("Probar", VERDE, false, v -> conSeleccion(this::probar));
        btnQuitar = boton("Quitar", ROJO, false, v -> conSeleccion(this::confirmarBorrado));
        acciones.addView(btnEditar, peso(0, 4));
        acciones.addView(btnProbar, peso(4, 4));
        acciones.addView(btnQuitar, peso(4, 0));
        root.addView(acciones, margenes(dp(44), 16, 8, 16, 0));

        txtSelHint = new TextView(this);
        txtSelHint.setTextSize(12);
        txtSelHint.setTextColor(TEXTO2);
        txtSelHint.setGravity(Gravity.CENTER);
        root.addView(txtSelHint, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 16, 6, 16, 0));

        // ───── Actividad: contadores + log ─────
        LinearLayout filaAct = new LinearLayout(this);
        filaAct.setGravity(Gravity.CENTER_VERTICAL);
        filaAct.addView(tituloSeccion("Actividad"),
            new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        Button btnLimpiar = boton("Limpiar cola", GRIS, false, v -> limpiarCola());
        btnLimpiar.setTextSize(12);
        btnLimpiar.setPadding(dp(14), 0, dp(14), 0);
        filaAct.addView(btnLimpiar, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34)));
        Button btnCopiar = boton("Copiar", GRIS, false, v -> copiarLog());
        btnCopiar.setTextSize(12);
        btnCopiar.setPadding(dp(14), 0, dp(14), 0);
        LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, dp(34));
        clp.setMarginStart(dp(8));
        filaAct.addView(btnCopiar, clp);
        root.addView(filaAct, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 18, 22, 16, 8));

        LinearLayout stats = new LinearLayout(this);
        txtImpresos = new TextView(this);
        txtErrores  = new TextView(this);
        txtEnCola   = new TextView(this);
        stats.addView(tarjetaDato("Impresos", txtImpresos, VERDE), peso(0, 4));
        stats.addView(tarjetaDato("Errores",  txtErrores,  ROJO),  peso(4, 4));
        stats.addView(tarjetaDato("En cola",  txtEnCola,   AZUL),  peso(4, 0));
        root.addView(stats, margenes(LinearLayout.LayoutParams.WRAP_CONTENT, 16, 0, 16, 0));

        scrollLog = new androidx.core.widget.NestedScrollView(this);
        scrollLog.setBackground(forma(0xFF0F172A, 14, 0));
        txtLog = new TextView(this);
        txtLog.setText("(esperando trabajos...)");
        txtLog.setTextColor(0xFFA3E635);
        txtLog.setTextSize(10);
        txtLog.setTypeface(Typeface.MONOSPACE);
        txtLog.setTextIsSelectable(true);
        txtLog.setPadding(dp(12), dp(10), dp(12), dp(10));
        scrollLog.addView(txtLog);
        root.addView(scrollLog, margenes(dp(170), 16, 10, 16, 0));

        return scroll;
    }

    // ───── Piezas de diseño ─────

    /** Botón cuadrado translúcido del encabezado con un símbolo (en trazo, no emoji). */
    private TextView iconoHeader(String simbolo, String descripcion, View.OnClickListener onClick) {
        TextView t = new TextView(this);
        t.setText(simbolo + "\uFE0E");
        t.setTextSize(22);
        t.setTextColor(Color.WHITE);
        t.setGravity(Gravity.CENTER);
        t.setBackground(conToque(forma(0x26FFFFFF, 14, 0), 0x40FFFFFF));
        t.setContentDescription(descripcion);
        t.setClickable(true);
        t.setOnClickListener(onClick);
        return t;
    }

    /** Rectángulo redondeado; borde = 0 → sin borde. */
    private GradientDrawable forma(int color, float radio, int borde) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(radio));
        if (borde != 0) g.setStroke(dp(1), borde);
        return g;
    }

    /** Efecto de toque (ripple, API 21+ = minSdk) sobre un fondo. */
    private android.graphics.drawable.Drawable conToque(android.graphics.drawable.Drawable fondo, int colorToque) {
        return new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(colorToque), fondo, null);
    }

    /** Botón plano. relleno: color sólido y letra blanca · si no: fondo blanco, borde y letra del color. */
    private Button boton(String texto, int color, boolean relleno, View.OnClickListener onClick) {
        Button b = new Button(this);
        b.setText(texto);
        b.setTextSize(14);
        b.setAllCaps(false);
        b.setSingleLine(true);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setTextColor(relleno ? Color.WHITE : color);
        int suave = (color & 0x00FFFFFF);
        b.setBackground(conToque(
            forma(relleno ? color : Color.WHITE, 12, relleno ? 0 : (suave | 0x66000000)),
            relleno ? 0x40FFFFFF : (suave | 0x33000000)));
        b.setStateListAnimator(null);   // sin la sombra gris del botón de Android
        b.setMinWidth(0); b.setMinimumWidth(0); b.setMinHeight(0); b.setMinimumHeight(0);
        b.setPadding(dp(6), 0, dp(6), 0);
        b.setOnClickListener(onClick);
        return b;
    }

    private TextView tituloSeccion(String texto) {
        TextView t = new TextView(this);
        t.setText(texto);
        t.setTextColor(TEXTO);
        t.setTextSize(16);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        return t;
    }

    /** Mini-tarjeta de un contador: número grande de color + rótulo. */
    private View tarjetaDato(String rotulo, TextView numero, int color) {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        c.setPadding(dp(12), dp(10), dp(12), dp(10));
        c.setBackground(forma(Color.WHITE, 14, BORDE));
        numero.setText("0");
        numero.setTextSize(20);
        numero.setTypeface(Typeface.DEFAULT_BOLD);
        numero.setTextColor(color);
        c.addView(numero);
        TextView r = new TextView(this);
        r.setText(rotulo);
        r.setTextSize(11);
        r.setTextColor(TEXTO2);
        c.addView(r);
        return c;
    }

    /** Parámetros de un hijo a todo el ancho con márgenes en dp (alto en px ya convertido, o WRAP/MATCH). */
    private LinearLayout.LayoutParams margenes(int alto, int izq, int arr, int der, int aba) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, alto);
        lp.setMargins(dp(izq), dp(arr), dp(der), dp(aba));
        return lp;
    }

    /** Reparto parejo en una fila, con separación en dp a cada lado. */
    private LinearLayout.LayoutParams peso(int izq, int der) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.MATCH_PARENT, 1f);
        lp.setMarginStart(dp(izq));
        lp.setMarginEnd(dp(der));
        return lp;
    }

    /** Editar/Probar/Quitar: en gris hasta que se toque una impresora (no se esconden). */
    private void actualizarAcciones() {
        boolean hay = seleccionado != null;
        for (Button b : new Button[]{btnEditar, btnProbar, btnQuitar}) {
            if (b == null) continue;
            b.setEnabled(hay);
            b.setAlpha(hay ? 1f : 0.4f);
        }
        if (txtSelHint != null) {
            txtSelHint.setText(hay
                ? "Seleccionada: " + (seleccionado.nombre == null || seleccionado.nombre.isEmpty()
                    ? impresoraLabel(seleccionado) : seleccionado.nombre)
                : "Tocá una impresora para editarla, probarla o quitarla.");
        }
    }

    /** Acción sobre un perfil (interfaz propia: java.util.function.Consumer es API 24+, minSdk 21). */
    private interface AccionPerfil { void run(PrinterProfile p); }

    /** Ejecuta la acción sobre la fila seleccionada, o avisa si no hay ninguna. */
    private void conSeleccion(AccionPerfil accion) {
        if (seleccionado == null) {
            Toast.makeText(this, "Seleccioná una impresora de la lista", Toast.LENGTH_SHORT).show();
            return;
        }
        accion.run(seleccionado);
    }

    private void limpiarCola() {
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        if (qc == null) { Toast.makeText(this, "Servicio no iniciado", Toast.LENGTH_SHORT).show(); return; }
        int n = qc.getQueue().clear();
        Toast.makeText(this, "Cola local vaciada (" + n + ")", Toast.LENGTH_SHORT).show();
    }

    @Override
    protected void onResume() {
        super.onResume();
        // #4163: desde 3.9.3 ESTA es la pantalla de inicio, pero los ganchos del actualizador (#4129) habían quedado
        // solo en MainActivity: al abrir la app no revisaba versión, no pedía el requisito ni se reabría al actualizarse.
        Actualizar.marcarAbierta(this, true);
        if (Actualizar.exigir(this)) return;
        Actualizar.revisar(this, true);
        redibujar();
        poll.removeCallbacks(pollRunnable);
        poll.post(pollRunnable);
    }

    @Override
    protected void onPause() {
        super.onPause();
        Actualizar.marcarAbierta(this, false);
        poll.removeCallbacks(pollRunnable);
    }

    /** Refresca estado, contadores y log cada segundo (como el cliente de escritorio). */
    private final Runnable pollRunnable = new Runnable() {
        @Override public void run() {
            actualizarEstadoCola();
            actualizarContadoresYLog();
            poll.postDelayed(this, 1000);
        }
    };

    // ------------------------------------------------------------------
    // Listado
    // ------------------------------------------------------------------

    private void redibujar() {
        if (listContainer == null) return;
        listContainer.removeAllViews();
        List<PrinterProfile> perfiles = store.getAll();
        txtVacio.setVisibility(perfiles.isEmpty() ? View.VISIBLE : View.GONE);

        // Si el perfil seleccionado ya no existe, limpiar la selección.
        if (seleccionado != null) {
            boolean existe = false;
            for (PrinterProfile p : perfiles) if (p.id.equals(seleccionado.id)) { existe = true; break; }
            if (!existe) seleccionado = null;
        }

        for (int i = 0; i < perfiles.size(); i++) {
            listContainer.addView(construirFila(perfiles.get(i), i));
        }
        if (txtCantidad != null) txtCantidad.setText(String.valueOf(perfiles.size()));
        actualizarAcciones();
        actualizarEstadoCola();
        actualizarContadoresYLog();
    }

    /** Header: ID de la tablet + versión. */
    private void actualizarIdVersion() {
        if (txtIdVersion == null) return;
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        String id = qc != null ? qc.getClientId() : "";
        txtIdVersion.setText((id == null || id.isEmpty() ? "" : "ID " + id + "  ·  ") + "v" + BuildConfig.VERSION_NAME);
    }

    /** Tarjeta de estado: punto de color, título y detalle (la tarjeta se tiñe de verde o rojo). */
    private void actualizarEstadoCola() {
        if (txtEstadoCola == null) return;
        actualizarIdVersion();
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        if (qc == null) {
            pintarEstado(0, "Servicio no iniciado", "");
            return;
        }
        if (!qc.isEnabled()) {
            pintarEstado(0, "Recepción desactivada", "Tocá ⚙ y activá «Recibir trabajos por WebSocket»");
            return;
        }
        boolean conectado = qc.isConnected();
        int pendientes = qc.getQueue().size();
        String titulo = (conectado ? "Conectado" : qc.getEstado())
                      + (pendientes > 0 ? "  ·  " + pendientes + " en cola" : "");
        pintarEstado(conectado ? 1 : 2, titulo, qc.getServerUrl());
    }

    /** @param estado 0 = apagado (gris) · 1 = conectado (verde) · 2 = sin conexión / falta algo (rojo) */
    private void pintarEstado(int estado, String titulo, String detalle) {
        txtEstadoCola.setText(titulo);
        txtEstadoUrl.setText(detalle);
        txtEstadoUrl.setVisibility(detalle == null || detalle.isEmpty() ? View.GONE : View.VISIBLE);
        if (estado == ultimoEstado) return;   // el fondo solo se rehace si cambió el estado
        ultimoEstado = estado;
        int punto = estado == 1 ? 0xFF10B981 : estado == 2 ? 0xFFEF4444 : 0xFF94A3B8;
        int fondo = estado == 1 ? 0xFFECFDF5 : estado == 2 ? 0xFFFEF2F2 : Color.WHITE;
        int borde = estado == 1 ? 0xFFA7F3D0 : estado == 2 ? 0xFFFECACA : BORDE;
        GradientDrawable p = new GradientDrawable();
        p.setShape(GradientDrawable.OVAL);
        p.setColor(punto);
        puntoEstado.setBackground(p);
        cajaEstado.setBackground(forma(fondo, 14, borde));
        txtEstadoCola.setTextColor(estado == 1 ? 0xFF065F46 : estado == 2 ? 0xFF991B1B : GRIS);
    }

    /** Contadores Impresos/Errores/En cola, y el log en vivo. */
    private void actualizarContadoresYLog() {
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        if (txtImpresos != null) {
            txtImpresos.setText(String.valueOf(qc == null ? 0 : qc.getImpresos()));
            txtErrores.setText(String.valueOf(qc == null ? 0 : qc.getErrores()));
            txtEnCola.setText(String.valueOf(qc == null ? 0 : qc.getQueue().size()));
        }
        if (txtLog != null && qc != null) {
            String log = qc.getLogText();
            if (!log.isEmpty() && !log.equals(txtLog.getText().toString())) {
                txtLog.setText(log);
                if (scrollLog != null) scrollLog.post(() -> scrollLog.fullScroll(View.FOCUS_DOWN));
            }
        }
    }

    /**
     * Ajustes de conexión al servidor de colas. Acá es donde se pasa una estación
     * del modo local al modo WebSocket.
     */
    private void mostrarDialogoServidor() {
        final PrintQueueClient qc = PrintService.getStaticQueueClient();
        if (qc == null) {
            Toast.makeText(this, "El servicio no está iniciado", Toast.LENGTH_SHORT).show();
            return;
        }

        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(20), dp(12), dp(20), dp(8));

        final CheckBox chkActivo = new CheckBox(this);
        chkActivo.setText("Recibir trabajos por WebSocket");
        chkActivo.setChecked(qc.isEnabled());
        form.addView(chkActivo);

        TextView nota = new TextView(this);
        nota.setText("Al activarlo, esta tablet jala los trabajos de la cola central. "
                   + "Dejalo apagado si la estación todavía imprime por el modo local.");
        nota.setTextSize(11);
        nota.setTextColor(0xFF64748B);
        nota.setPadding(0, dp(4), 0, dp(4));
        form.addView(nota);

        form.addView(etiqueta("Servidores (separados por coma)"));
        StringBuilder sb = new StringBuilder();
        List<String> srv = qc.getServers();
        for (int i = 0; i < srv.size(); i++) {
            if (i > 0) sb.append(", ");
            sb.append(srv.get(i));
        }
        final EditText inServers = campoTexto("ws://host:9300", sb.toString());
        inServers.setSingleLine(false);
        form.addView(inServers);

        form.addView(etiqueta("Identificador de esta tablet"));
        final EditText inClientId = campoTexto("clientId", qc.getClientId());
        form.addView(inClientId);

        TextView estado = new TextView(this);
        estado.setText("Estado: " + qc.getEstado()
                     + "\nPendientes en cola local: " + qc.getQueue().size()
                     + (qc.getUltimoError().isEmpty() ? "" : "\nÚltimo error: " + qc.getUltimoError()));
        estado.setTextSize(11);
        estado.setTextColor(0xFF475569);
        estado.setPadding(0, dp(14), 0, 0);
        form.addView(estado);

        ScrollView scroll = new ScrollView(this);
        scroll.addView(form);

        new AlertDialog.Builder(this)
            .setTitle("Servidor de cola")
            .setView(scroll)
            .setPositiveButton("Guardar", (d, w) -> {
                qc.setServers(inServers.getText().toString());
                qc.setClientId(inClientId.getText().toString());
                boolean activar = chkActivo.isChecked();
                qc.setEnabled(activar);
                if (activar) {
                    if (!store.hasUsableProfile()) {
                        Toast.makeText(this,
                            "Configurá al menos una impresora con su cola antes de activar",
                            Toast.LENGTH_LONG).show();
                    } else {
                        qc.stop();
                        qc.start();
                    }
                } else {
                    qc.stop();
                }
                actualizarEstadoCola();
            })
            .setNegativeButton("Cancelar", null)
            .setNeutralButton("Vaciar cola local", (d, w) -> {
                int n = qc.getQueue().clear();
                Toast.makeText(this, "Cola local vaciada (" + n + ")", Toast.LENGTH_SHORT).show();
                actualizarEstadoCola();
            })
            .show();
    }

    /** Tarjeta de una impresora. Tap = seleccionar (otro tap la suelta); Editar/Probar/Quitar actúan sobre ella. */
    private View construirFila(final PrinterProfile p, int index) {
        boolean sel = seleccionado != null && seleccionado.id.equals(p.id);
        boolean sinCola = p.queueCode == null || p.queueCode.isEmpty();

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(14), dp(12), dp(14), dp(12));
        GradientDrawable fondo = forma(sel ? 0xFFEFF6FF : Color.WHITE, 14, 0);
        fondo.setStroke(dp(sel ? 2 : 1), sel ? AZUL : BORDE);
        card.setBackground(conToque(fondo, 0x222563EB));
        card.setClickable(true);

        // Fila 1: descripción + cola
        LinearLayout f1 = new LinearLayout(this);
        f1.setGravity(Gravity.CENTER_VERTICAL);
        TextView nombre = new TextView(this);
        nombre.setText(p.nombre == null || p.nombre.isEmpty() ? impresoraLabel(p) : p.nombre);
        nombre.setTextSize(15);
        nombre.setTypeface(Typeface.DEFAULT_BOLD);
        nombre.setTextColor(TEXTO);
        f1.addView(nombre, new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f));
        f1.addView(chip(sinCola ? "⚠ Sin cola" : "Cola " + p.queueCode, sinCola ? ROJO : AZUL));
        card.addView(f1);

        // Fila 2: transporte + destino
        LinearLayout f2 = new LinearLayout(this);
        f2.setGravity(Gravity.CENTER_VERTICAL);
        f2.addView(chip(transporteLabel(p.transport), transporteColor(p.transport)));
        TextView destino = new TextView(this);
        destino.setText(destinoLabel(p));
        destino.setTextSize(13);
        destino.setTextColor(GRIS);
        destino.setPadding(dp(8), 0, 0, 0);
        f2.addView(destino);
        LinearLayout.LayoutParams l2 = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        l2.topMargin = dp(8);
        card.addView(f2, l2);

        // Fila 3: empresa · modo/opciones
        TextView extra = new TextView(this);
        extra.setText("Empresa: " + vacioSi(p.empresa) + "   ·   " + modoOpcionesLabel(p));
        extra.setTextSize(12);
        extra.setTextColor(TEXTO2);
        LinearLayout.LayoutParams l3 = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        l3.topMargin = dp(6);
        card.addView(extra, l3);

        card.setOnClickListener(v -> {
            seleccionado = sel ? null : p;
            redibujar();
        });
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
            LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(10);
        card.setLayoutParams(lp);
        return card;
    }

    private String vacioSi(String s) { return (s == null || s.isEmpty()) ? "—" : s; }

    /** Columna "Impresora": transporte + destino corto (equivale al nombre de impresora del PC). */
    private String impresoraLabel(PrinterProfile p) {
        if (PrinterProfile.TRANSPORT_IP.equals(p.transport))    return "RED " + p.host + ":" + p.port;
        if (PrinterProfile.TRANSPORT_SUNMI.equals(p.transport)) return "SUNMI interna";
        if (PrinterProfile.TRANSPORT_SERIAL.equals(p.transport))return "SERIAL " + p.address;
        if (PrinterProfile.TRANSPORT_USB.equals(p.transport))   return "USB " + p.address;
        if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(p.transport)) return "BT " + p.address;
        return p.address;
    }

    /** Columna "Modo/Opciones": modo + fuente + cajón/corte (como "RAW, Letra B, Cajón"). */
    private String modoOpcionesLabel(PrinterProfile p) {
        StringBuilder sb = new StringBuilder();
        String modo = PrinterProfile.PRINT_MODE_RAW.equals(p.printMode) ? "RAW"
                    : PrinterProfile.PRINT_MODE_POS.equals(p.printMode) ? "POS" : "Auto";
        sb.append(modo);
        sb.append(", Letra ").append("B".equalsIgnoreCase(p.escposFont) ? "B" : "A");
        if (p.cutPaper)   sb.append(", Corte");
        if (p.openDrawer) sb.append(", Cajón");
        return sb.toString();
    }

    private TextView chip(String text, int color) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(11);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setTextColor(Color.WHITE);
        t.setPadding(dp(9), dp(3), dp(9), dp(3));
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(10));
        t.setBackground(g);
        return t;
    }

    private String transporteLabel(String t) {
        if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(t)) return "BT";
        if (PrinterProfile.TRANSPORT_USB.equals(t))       return "USB";
        if (PrinterProfile.TRANSPORT_IP.equals(t))        return "RED";
        if (PrinterProfile.TRANSPORT_SERIAL.equals(t))    return "SERIAL";
        if (PrinterProfile.TRANSPORT_SUNMI.equals(t))     return "SUNMI";
        return "?";
    }

    private int transporteColor(String t) {
        if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(t)) return 0xFF0284C7;
        if (PrinterProfile.TRANSPORT_USB.equals(t))       return 0xFF7C3AED;
        if (PrinterProfile.TRANSPORT_IP.equals(t))        return 0xFF0891B2;
        if (PrinterProfile.TRANSPORT_SERIAL.equals(t))    return 0xFFEA580C;
        if (PrinterProfile.TRANSPORT_SUNMI.equals(t))     return 0xFF16A34A;
        return 0xFF64748B;
    }

    private String destinoLabel(PrinterProfile p) {
        if (PrinterProfile.TRANSPORT_IP.equals(p.transport)) {
            return p.host + ":" + p.port;
        }
        if (PrinterProfile.TRANSPORT_SUNMI.equals(p.transport)) {
            return "Impresora interna del equipo";
        }
        if (PrinterProfile.TRANSPORT_SERIAL.equals(p.transport)) {
            return p.address + " · " + p.baud + " baud";
        }
        if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(p.transport)) {
            String modo = PrinterProfile.BT_MODE_CLASSIC.equals(p.btMode) ? "clásico"
                        : PrinterProfile.BT_MODE_BLE.equals(p.btMode) ? "BLE" : "auto";
            return p.address + " · " + modo;
        }
        return p.address;
    }

    // ------------------------------------------------------------------
    // Alta / edición
    // ------------------------------------------------------------------

    /** @param existente null = alta nueva */
    private void mostrarDialogo(final PrinterProfile existente) {
        final PrinterProfile p = existente != null ? existente : new PrinterProfile();
        final boolean esNuevo = existente == null;

        ScrollView scroll = new ScrollView(this);
        final LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(20), dp(12), dp(20), dp(8));

        // --- Datos de la cola ---
        form.addView(seccion("Cola del servidor"));

        final EditText inNombre = campoTexto("Nombre (ej. Caja 1)", p.nombre);
        form.addView(inNombre);

        final EditText inCola = campoTexto("Código de cola (ej. 301)", p.queueCode);
        inCola.setInputType(InputType.TYPE_CLASS_TEXT);
        form.addView(inCola);

        final EditText inEmpresa = campoTexto("Empresa", p.empresa);
        form.addView(inEmpresa);

        // --- Transporte ---
        form.addView(seccion("Conexión"));

        final String[] transVals = {
            PrinterProfile.TRANSPORT_BLUETOOTH, PrinterProfile.TRANSPORT_USB,
            PrinterProfile.TRANSPORT_IP, PrinterProfile.TRANSPORT_SERIAL,
            PrinterProfile.TRANSPORT_SUNMI
        };
        final String[] transLabels = {"Bluetooth", "USB", "Red (IP)", "Serial", "SUNMI interna"};
        final Spinner spnTrans = spinner(transLabels, indiceDe(transVals, p.transport));
        form.addView(etiqueta("Transporte"));
        form.addView(spnTrans);

        // Contenedor que cambia según el transporte elegido
        final LinearLayout camposTransporte = new LinearLayout(this);
        camposTransporte.setOrientation(LinearLayout.VERTICAL);
        form.addView(camposTransporte);

        // --- Opciones de impresión ---
        form.addView(seccion("Impresión"));

        final String[] protoVals = {"auto", "escpos", "cpcl", "zpl"};
        final Spinner spnProto = spinner(new String[]{"Auto", "ESC/POS", "CPCL", "ZPL"},
                                         indiceDe(protoVals, p.protocol));
        form.addView(etiqueta("Protocolo (lenguaje de la impresora)"));
        form.addView(spnProto);

        final String[] modeVals = {
            PrinterProfile.PRINT_MODE_AUTO, PrinterProfile.PRINT_MODE_RAW,
            PrinterProfile.PRINT_MODE_POS
        };
        final Spinner spnMode = spinner(new String[]{"Auto", "RAW (bytes tal cual)", "Comandos POS"},
                                        indiceDe(modeVals, p.printMode));
        form.addView(etiqueta("Modo de contenido"));
        form.addView(spnMode);

        final String[] fontVals = {"A", "B"};
        final Spinner spnFont = spinner(new String[]{"Fuente A (normal)", "Fuente B (condensada)"},
                                        indiceDe(fontVals, p.escposFont));
        form.addView(etiqueta("Fuente ESC/POS"));
        form.addView(spnFont);

        final CheckBox chkCortar = new CheckBox(this);
        chkCortar.setText("Cortar papel");
        chkCortar.setChecked(p.cutPaper);
        form.addView(chkCortar);

        final CheckBox chkCajon = new CheckBox(this);
        chkCajon.setText("Abrir cajón");
        chkCajon.setChecked(p.openDrawer);
        form.addView(chkCajon);

        final CheckBox chkTermica = new CheckBox(this);
        chkTermica.setText("Impresora térmica");
        chkTermica.setChecked(p.isThermal);
        form.addView(chkTermica);

        // Campos que dependen del transporte: se reconstruyen al cambiar el spinner
        final EditText[] refHost = new EditText[1];
        final EditText[] refPort = new EditText[1];
        final Spinner[] refDispositivo = new Spinner[1];
        final Spinner[] refBtMode = new Spinner[1];
        final Spinner[] refBaud = new Spinner[1];
        final List<String> dispositivoAddrs = new ArrayList<String>();

        spnTrans.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                String t = transVals[position];
                camposTransporte.removeAllViews();
                refHost[0] = null; refPort[0] = null;
                refDispositivo[0] = null; refBtMode[0] = null; refBaud[0] = null;
                dispositivoAddrs.clear();

                if (PrinterProfile.TRANSPORT_IP.equals(t)) {
                    EditText host = campoTexto("Dirección IP (ej. 192.168.1.50)", p.host);
                    EditText port = campoTexto("Puerto", String.valueOf(
                        p.port > 0 ? p.port : PrinterProfile.DEFAULT_IP_PORT));
                    port.setInputType(InputType.TYPE_CLASS_NUMBER);
                    camposTransporte.addView(etiqueta("Dirección de red"));
                    camposTransporte.addView(host);
                    camposTransporte.addView(port);
                    refHost[0] = host;
                    refPort[0] = port;

                    Button probar = new Button(PrinterProfilesActivity.this);
                    probar.setText("Probar conexión");
                    probar.setTextSize(12);
                    probar.setOnClickListener(v -> probarConexionIp(
                        host.getText().toString(), port.getText().toString()));
                    camposTransporte.addView(probar);

                } else if (PrinterProfile.TRANSPORT_SUNMI.equals(t)) {
                    TextView info = new TextView(PrinterProfilesActivity.this);
                    info.setText("Usa la impresora integrada del equipo. No requiere configuración.");
                    info.setTextSize(12);
                    info.setTextColor(0xFF64748B);
                    info.setPadding(0, dp(8), 0, dp(4));
                    camposTransporte.addView(info);

                } else {
                    // bluetooth / usb / serial: elegir de los dispositivos detectados
                    List<String> labels = new ArrayList<String>();
                    listarDispositivos(t, labels, dispositivoAddrs);

                    camposTransporte.addView(etiqueta("Dispositivo"));
                    if (labels.isEmpty()) {
                        TextView vacio = new TextView(PrinterProfilesActivity.this);
                        vacio.setText(PrinterProfile.TRANSPORT_BLUETOOTH.equals(t)
                            ? "No hay dispositivos Bluetooth emparejados. Emparejalo primero desde Ajustes de Android."
                            : "No hay dispositivos detectados. Conectá la impresora y volvé a entrar.");
                        vacio.setTextSize(12);
                        vacio.setTextColor(0xFFDC2626);
                        vacio.setPadding(0, dp(6), 0, dp(6));
                        camposTransporte.addView(vacio);
                    } else {
                        String[] arr = labels.toArray(new String[0]);
                        Spinner spn = spinner(arr, Math.max(0, dispositivoAddrs.indexOf(p.address)));
                        camposTransporte.addView(spn);
                        refDispositivo[0] = spn;
                    }

                    if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(t)) {
                        String[] btVals = {PrinterProfile.BT_MODE_AUTO,
                                           PrinterProfile.BT_MODE_CLASSIC,
                                           PrinterProfile.BT_MODE_BLE};
                        Spinner spnBt = spinner(
                            new String[]{"Auto (recomendado)", "Clásico (SPP)", "BLE"},
                            indiceDe(btVals, p.btMode));
                        camposTransporte.addView(etiqueta("Modo Bluetooth"));
                        camposTransporte.addView(spnBt);
                        refBtMode[0] = spnBt;
                    }

                    if (PrinterProfile.TRANSPORT_SERIAL.equals(t)) {
                        final int[] bauds = {9600, 19200, 38400, 57600, 115200};
                        int idx = 0;
                        for (int i = 0; i < bauds.length; i++) if (bauds[i] == p.baud) idx = i;
                        Spinner spnB = spinner(
                            new String[]{"9600", "19200", "38400", "57600", "115200"}, idx);
                        camposTransporte.addView(etiqueta("Baudios"));
                        camposTransporte.addView(spnB);
                        refBaud[0] = spnB;
                    }
                }
            }

            @Override public void onNothingSelected(AdapterView<?> parent) { }
        });

        // El Spinner fija su selección (arriba) ANTES de tener listener, y el callback
        // inicial de onItemSelected NO dispara de forma confiable al EDITAR: los campos
        // del transporte no se armaban, refHost/refPort quedaban en null y al guardar
        // saltaba "Falta la dirección IP" sin dejar ver ni cambiar la IP. Forzamos acá la
        // construcción de los campos del transporte actual, de forma síncrona.
        AdapterView.OnItemSelectedListener lTrans = spnTrans.getOnItemSelectedListener();
        if (lTrans != null) {
            lTrans.onItemSelected(spnTrans, null, spnTrans.getSelectedItemPosition(), 0);
        }

        scroll.addView(form);

        AlertDialog dlg = new AlertDialog.Builder(this)
            .setTitle(esNuevo ? "Nueva impresora" : "Editar impresora")
            .setView(scroll)
            .setPositiveButton("Guardar", null)   // se cablea abajo para poder validar
            .setNegativeButton("Cancelar", null)
            .create();

        final String colaAntes = PrinterProfile.normalizeQueue(p.queueCode);
        final String empresaAntes = p.empresa != null ? p.empresa.trim().toLowerCase() : "";
        dlg.setOnShowListener(d -> dlg.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(v -> {
            p.nombre  = inNombre.getText().toString().trim();
            p.queueCode = inCola.getText().toString().trim();
            p.empresa = inEmpresa.getText().toString().trim();
            p.transport = transVals[spnTrans.getSelectedItemPosition()];
            p.protocol  = protoVals[spnProto.getSelectedItemPosition()];
            p.printMode = modeVals[spnMode.getSelectedItemPosition()];
            p.escposFont = fontVals[spnFont.getSelectedItemPosition()];
            p.cutPaper   = chkCortar.isChecked();
            p.openDrawer = chkCajon.isChecked();
            p.isThermal  = chkTermica.isChecked();

            if (PrinterProfile.TRANSPORT_IP.equals(p.transport)) {
                // Solo sobrescribir host/puerto si el campo existe. Si por timing no se
                // construyó, se conserva la IP ya guardada en vez de borrarla.
                if (refHost[0] != null) {
                    p.host = refHost[0].getText().toString().trim();
                    p.port = parseIntSeguro(refPort[0] != null ? refPort[0].getText().toString() : "",
                                            PrinterProfile.DEFAULT_IP_PORT);
                }
                p.address = "";
            } else if (PrinterProfile.TRANSPORT_SUNMI.equals(p.transport)) {
                p.address = "";
            } else {
                if (refDispositivo[0] != null) {
                    int idx = refDispositivo[0].getSelectedItemPosition();
                    if (idx >= 0 && idx < dispositivoAddrs.size()) {
                        p.address = dispositivoAddrs.get(idx);
                    }
                }
                if (refBtMode[0] != null) {
                    String[] btVals = {PrinterProfile.BT_MODE_AUTO,
                                       PrinterProfile.BT_MODE_CLASSIC,
                                       PrinterProfile.BT_MODE_BLE};
                    p.btMode = btVals[refBtMode[0].getSelectedItemPosition()];
                }
                if (refBaud[0] != null) {
                    int[] bauds = {9600, 19200, 38400, 57600, 115200};
                    p.baud = bauds[refBaud[0].getSelectedItemPosition()];
                }
            }

            String error = validar(p);
            if (error != null) {
                Toast.makeText(PrinterProfilesActivity.this, error, Toast.LENGTH_LONG).show();
                return;
            }

            Runnable guardar = () -> {
                store.save(p);
                notificarCambioPerfiles();
                redibujar();
                dlg.dismiss();
                Toast.makeText(PrinterProfilesActivity.this,
                    "Guardada: " + p.getDisplayName() + " (cola " + p.queueCode + ")",
                    Toast.LENGTH_SHORT).show();
            };
            String cola = PrinterProfile.normalizeQueue(p.queueCode), empresa = p.empresa.toLowerCase();
            if (empresa.isEmpty() || (cola.equals(colaAntes) && empresa.equals(empresaAntes))) guardar.run();
            else revisarCola(dlg, cola, empresa, guardar);
        }));

        dlg.show();
    }

    /** Una empresa no puede tener la misma cola en dos equipos: los trabajos salen en uno solo (#5045). */
    private void revisarCola(AlertDialog dlg, String cola, String empresa, Runnable guardar) {
        final android.widget.Button boton = dlg.getButton(AlertDialog.BUTTON_POSITIVE);
        boton.setEnabled(false);
        new Thread(() -> {
            PrintQueueClient qc = PrintService.getStaticQueueClient();
            final String[] r = qc != null ? qc.colaOcupada(cola, empresa) : null;
            runOnUiThread(() -> {
                if (isFinishing() || !dlg.isShowing()) return;
                boton.setEnabled(true);
                if (r != null && r[0].isEmpty() && r[1].isEmpty()) { guardar.run(); return; }
                AlertDialog.Builder b = new AlertDialog.Builder(this);
                if (r != null && !r[0].isEmpty()) {
                    b.setTitle("Esta impresora ya existe en otro equipo")
                        .setMessage("La cola " + cola + " de " + empresa + " está en uso en " + r[0]
                            + ". Use otro número, o quítela primero en ese equipo.")
                        .setPositiveButton("Entendido", null).show();
                    return;
                }
                b.setMessage((r == null ? "No se pudo revisar si otro equipo ya usa esta impresora."
                        : "La cola " + cola + " de " + empresa + " también está en " + r[1] + ", que ahora no está conectado."
                            + " Si ese equipo se vuelve a usar, los documentos saldrán en uno solo de los dos.")
                        + "\n\n¿Guardar igual?")
                    .setPositiveButton("Guardar", (x, y) -> guardar.run())
                    .setNegativeButton("Cancelar", null).show();
            });
        }).start();
    }

    /**
     * Valida antes de guardar. La cola es obligatoria: sin ella el perfil no puede
     * recibir trabajos, y un perfil mudo es peor que no tenerlo (parece configurado).
     */
    private String validar(PrinterProfile p) {
        if (p.queueCode == null || p.queueCode.trim().isEmpty()) {
            return "Falta el código de cola.";
        }
        if (PrinterProfile.TRANSPORT_IP.equals(p.transport)) {
            if (p.host == null || p.host.trim().isEmpty()) return "Falta la dirección IP.";
            if (p.port <= 0 || p.port > 65535) return "Puerto inválido.";
        } else if (!PrinterProfile.TRANSPORT_SUNMI.equals(p.transport)) {
            if (p.address == null || p.address.trim().isEmpty()) {
                return "Elegí el dispositivo.";
            }
        }
        // Dos perfiles con la misma cola y empresa se pisarían: el servidor manda el
        // trabajo una sola vez y ganaría cualquiera de los dos.
        List<PrinterProfile> otros = store.getAll();
        String q = PrinterProfile.normalizeQueue(p.queueCode);
        String emp = p.empresa != null ? p.empresa.trim().toLowerCase() : "";
        for (int i = 0; i < otros.size(); i++) {
            PrinterProfile o = otros.get(i);
            if (o.id.equals(p.id)) continue;
            String oEmp = o.empresa != null ? o.empresa : "";
            if (q.equals(o.queueCode) && emp.equals(oEmp)) {
                return "Ya hay otra impresora con la cola " + q
                     + (emp.isEmpty() ? "" : " de " + emp) + ".";
            }
        }
        return null;
    }

    /**
     * Avisa al cliente de cola que cambiaron los perfiles, para que reenvíe el
     * register. Sin esto, una impresora recién agregada no recibiría trabajos hasta
     * la próxima reconexión, que puede tardar horas.
     */
    private void notificarCambioPerfiles() {
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        if (qc != null) qc.reregistrar();
    }

    private void confirmarBorrado(final PrinterProfile p) {
        new AlertDialog.Builder(this)
            .setTitle("Quitar impresora")
            .setMessage("¿Quitar \"" + p.getDisplayName() + "\"?\n\n"
                      + "Dejará de recibir los trabajos de la cola " + p.queueCode + ".")
            .setPositiveButton("Quitar", (d, w) -> {
                store.delete(p.id);
                notificarCambioPerfiles();
                redibujar();
            })
            .setNegativeButton("Cancelar", null)
            .show();
    }

    // ------------------------------------------------------------------
    // Pruebas
    // ------------------------------------------------------------------

    private void probar(final PrinterProfile p) {
        final PrinterManager pm = PrintService.getStaticPrinterManager();
        if (pm == null) {
            Toast.makeText(this, "El servicio no está iniciado", Toast.LENGTH_SHORT).show();
            return;
        }
        final String ticket =
              "================================\n"
            + "   FACTUPOS PRINT v" + BuildConfig.VERSION_NAME + "\n"
            + "       Prueba de impresion\n"
            + "================================\n"
            + "Impresora: " + p.getDisplayName() + "\n"
            + "Cola: " + p.queueCode + "\n"
            + "Empresa: " + (p.empresa == null || p.empresa.isEmpty() ? "-" : p.empresa) + "\n"
            + "Destino: " + destinoLabel(p) + "\n"
            + "--------------------------------\n"
            + "Si puede leer esto, la impresora\n"
            + "esta funcionando correctamente.\n"
            + "================================\n\n\n";

        Toast.makeText(this, "Enviando a " + p.getDisplayName() + "...", Toast.LENGTH_SHORT).show();
        new Thread(() -> {
            final boolean ok = pm.printText(p, ticket);
            runOnUiThread(() -> Toast.makeText(this,
                ok ? "Enviado a " + p.getDisplayName()
                   : "Falló: " + detalleError(pm, p),
                Toast.LENGTH_LONG).show());
        }).start();
    }

    private String detalleError(PrinterManager pm, PrinterProfile p) {
        try {
            if (PrinterProfile.TRANSPORT_IP.equals(p.transport)) {
                return pm.getNetPrinter().getLastError();
            }
            if (PrinterProfile.TRANSPORT_USB.equals(p.transport)) {
                return pm.getUsbPrinter().getLastError();
            }
            if (PrinterProfile.TRANSPORT_SERIAL.equals(p.transport)) {
                return pm.getSerialPrinter().getLastError();
            }
            if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(p.transport)) {
                String spp = pm.getBluetoothPrinter().getLastError();
                String ble = pm.getBlePrinter().getLastError();
                return "SPP:" + (spp.isEmpty() ? "?" : spp)
                     + (ble.isEmpty() ? "" : " | BLE:" + ble);
            }
        } catch (Exception ignored) {}
        return "desconocido";
    }

    private void probarConexionIp(final String host, final String portTxt) {
        final int port = parseIntSeguro(portTxt, PrinterProfile.DEFAULT_IP_PORT);
        Toast.makeText(this, "Probando " + host + ":" + port + "...", Toast.LENGTH_SHORT).show();
        new Thread(() -> {
            final NetPrinter net = new NetPrinter();
            final boolean ok = net.testConnection(host, port);
            runOnUiThread(() -> Toast.makeText(this,
                ok ? "Responde en " + host + ":" + port
                   : "Sin respuesta: " + net.getLastError(),
                Toast.LENGTH_LONG).show());
        }).start();
    }

    // ------------------------------------------------------------------
    // Descubrimiento de dispositivos (para el diálogo)
    // ------------------------------------------------------------------

    private void listarDispositivos(String transporte, List<String> labels, List<String> addrs) {
        PrinterManager pm = PrintService.getStaticPrinterManager();

        if (PrinterProfile.TRANSPORT_BLUETOOTH.equals(transporte)) {
            try {
                BluetoothAdapter adapter = BluetoothAdapter.getDefaultAdapter();
                if (adapter != null && adapter.isEnabled()) {
                    Set<BluetoothDevice> paired = adapter.getBondedDevices();
                    if (paired != null) {
                        for (BluetoothDevice d : paired) {
                            String n = d.getName() != null ? d.getName() : "Desconocido";
                            labels.add(n + "  ·  " + d.getAddress());
                            addrs.add(d.getAddress());
                        }
                    }
                }
            } catch (SecurityException e) {
                labels.add("Sin permiso Bluetooth");
                addrs.add("");
            }
            return;
        }

        if (PrinterProfile.TRANSPORT_USB.equals(transporte)) {
            UsbPrinter usb = pm != null ? pm.getUsbPrinter() : new UsbPrinter(this);
            agregarDesdeJson(usb.getDevices(), labels, addrs, "USB");
            return;
        }

        if (PrinterProfile.TRANSPORT_SERIAL.equals(transporte)) {
            SerialPrinter ser = pm != null ? pm.getSerialPrinter() : new SerialPrinter(this);
            agregarDesdeJson(ser.getDevices(), labels, addrs, "Serial");
        }
    }

    private void agregarDesdeJson(JSONArray arr, List<String> labels, List<String> addrs,
                                  String prefijo) {
        if (arr == null) return;
        for (int i = 0; i < arr.length(); i++) {
            JSONObject o = arr.optJSONObject(i);
            if (o == null) continue;
            String addr = o.optString("address", "");
            if (addr.isEmpty()) continue;
            String nombre = o.optString("name", prefijo + " " + addr);
            String status = o.optString("status", "");
            labels.add(nombre + "  ·  " + addr
                     + ("need_permission".equals(status) ? "  (falta permiso)" : ""));
            addrs.add(addr);
        }
    }

    // ------------------------------------------------------------------
    // Helpers de formulario
    // ------------------------------------------------------------------

    private TextView seccion(String texto) {
        TextView t = new TextView(this);
        t.setText(texto.toUpperCase());
        t.setTextSize(11);
        t.setTextColor(0xFF2563EB);
        t.setPadding(0, dp(16), 0, dp(2));
        return t;
    }

    private TextView etiqueta(String texto) {
        TextView t = new TextView(this);
        t.setText(texto);
        t.setTextSize(11);
        t.setTextColor(0xFF64748B);
        t.setPadding(0, dp(8), 0, 0);
        return t;
    }

    private EditText campoTexto(String hint, String valor) {
        EditText e = new EditText(this);
        e.setHint(hint);
        e.setText(valor != null ? valor : "");
        e.setTextSize(14);
        e.setSingleLine(true);
        return e;
    }

    private Spinner spinner(String[] labels, int seleccion) {
        Spinner s = new Spinner(this);
        ArrayAdapter<String> a = new ArrayAdapter<String>(this,
            android.R.layout.simple_spinner_item, labels);
        a.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        s.setAdapter(a);
        if (seleccion >= 0 && seleccion < labels.length) s.setSelection(seleccion, false);
        return s;
    }

    private int indiceDe(String[] arr, String valor) {
        if (valor == null) return 0;
        for (int i = 0; i < arr.length; i++) {
            if (arr[i].equals(valor)) return i;
        }
        return 0;
    }

    private int parseIntSeguro(String s, int porDefecto) {
        try {
            int v = Integer.parseInt(s.trim());
            return v > 0 ? v : porDefecto;
        } catch (Exception e) {
            return porDefecto;
        }
    }

    // ------------------------------------------------------------------
    // Arranque de servicio y permisos (antes vivían en MainActivity, que dejó de
    // ser el launcher). Sin esto el servicio de cola no correría al abrir la app.
    // ------------------------------------------------------------------

    private void iniciarServicio() {
        Intent intent = new Intent(this, PrintService.class);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent);
        } else {
            startService(intent);
        }
    }

    private void solicitarPermisos() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                ActivityCompat.requestPermissions(this,
                    new String[]{Manifest.permission.POST_NOTIFICATIONS}, 101);
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            String[] bt = {Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN};
            boolean necesita = false;
            for (String p : bt) {
                if (ContextCompat.checkSelfPermission(this, p) != PackageManager.PERMISSION_GRANTED) {
                    necesita = true; break;
                }
            }
            if (necesita) ActivityCompat.requestPermissions(this, bt, 100);
        }
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION)
                != PackageManager.PERMISSION_GRANTED) {
            ActivityCompat.requestPermissions(this,
                new String[]{Manifest.permission.ACCESS_FINE_LOCATION}, 102);
        }
    }

    private void solicitarWhitelistBateria() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return;
        PowerManager pm = (PowerManager) getSystemService(Context.POWER_SERVICE);
        if (pm == null) return;
        String pkg = getPackageName();
        if (pm.isIgnoringBatteryOptimizations(pkg)) return;
        try {
            Intent intent = new Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS);
            intent.setData(Uri.parse("package:" + pkg));
            startActivity(intent);
        } catch (Exception ignored) {}
    }

    private void copiarLog() {
        PrintQueueClient qc = PrintService.getStaticQueueClient();
        String log = qc != null ? qc.getLogText() : "";
        ClipboardManager cb = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (cb != null) {
            cb.setPrimaryClip(ClipData.newPlainText("FactuPOS Print log", log));
            Toast.makeText(this, "Log copiado", Toast.LENGTH_SHORT).show();
        }
    }

    /** #4163: revisa y, si hay versión nueva, la baja e instala sola (antes abría la página de descargas). */
    private void buscarActualizacion() {
        Actualizar.buscarAhora(this, texto -> Toast.makeText(this, texto, Toast.LENGTH_LONG).show());
    }
}
