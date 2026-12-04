package com.factupos.sms;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.DialogInterface;
import android.content.pm.PackageManager;
import android.content.SharedPreferences;
import android.content.res.TypedArray;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Bundle;
import android.telephony.SubscriptionInfo;
import android.telephony.SubscriptionManager;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import org.json.JSONObject;

import java.util.List;

/**
 * UI de FactuposSMS. El usuario define el nombre de la BD/empresa POR CADA SIM,
 * y arranca/detiene el servicio de captura. Endpoint y token son internos.
 * Desde la v1.1 (#1307) muestra el último mensaje y si se cargó, y la lista de los últimos.
 * Desde la 1.2 (#3035) relee los SMS del teléfono y avisa (e instala) cuando hay una versión nueva.
 * Desde la 1.4 (#3035) pantalla compacta: barra fija con el estado, tarjetas y acciones en cuadrícula.
 */
public class MainActivity extends Activity {

    // Paleta 2.0 (#4163): la misma de FactuPOS Print y GPS — degradado azul arriba, tarjetas blancas redondeadas.
    private static final String NAVY = "#1E40AF";
    private static final int DEG1 = 0xFF0F2A4A, DEG2 = 0xFF1E40AF;
    private static final String FONDO = "#f1f5f9";
    private static final String BORDE = "#e2e8f0";
    private static final String TEXTO = "#0f172a";
    private static final String GRIS = "#64748b";
    private static final String VERDE = "#16a34a";
    private static final String ROJO = "#dc2626";
    private static final String AMBAR = "#d97706";

    private LinearLayout col;
    private LinearLayout ultimoMensaje;
    private LinearLayout listaMensajes;
    // «¿Está cargando los pagos?» (#4163): se refresca solo cada 20 s.
    private LinearLayout cajaVeredicto;
    private View puntoVeredicto;
    private TextView txtVeredicto, txtVeredictoDet, txtUltSms, txtUltCargado, txtHoy, txtSinCargar;
    private final android.os.Handler reloj = new android.os.Handler(android.os.Looper.getMainLooper());
    private final Runnable tic = new Runnable() {
        @Override public void run() { refrescarCarga(); reloj.postDelayed(this, 20000); }
    };
    private boolean releyendo = false;
    private TextView pillEstado;
    private TextView btnServicio;
    private TextView estadoServicio;
    private TextView subSonido;
    private int pad;
    private float dp;
    private String firmaUltimo = null;

    // El receptor de SMS corre en este mismo proceso: cuando anota un mensaje, la pantalla se entera.
    private final SharedPreferences.OnSharedPreferenceChangeListener alCambiarLista =
            new SharedPreferences.OnSharedPreferenceChangeListener() {
                @Override
                public void onSharedPreferenceChanged(SharedPreferences sp, String key) {
                    if (!Aviso.KEY_HIST.equals(key)) return;
                    runOnUiThread(new Runnable() {
                        public void run() { pintarMensajes(); }
                    });
                }
            };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        dp = getResources().getDisplayMetrics().density;
        pad = (int) (12 * dp);
        getWindow().setStatusBarColor(DEG1);

        // Barra de arriba FIJA (no se va con el scroll) + el contenido que sí se desplaza.
        LinearLayout raiz = new LinearLayout(this);
        raiz.setOrientation(LinearLayout.VERTICAL);
        raiz.setBackgroundColor(Color.parseColor(FONDO));
        raiz.addView(cabecera());

        col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(pad, pad / 2, pad, pad * 2);
        ScrollView sv = new ScrollView(this);
        sv.addView(col);
        raiz.addView(sv, new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        setContentView(raiz);

        pedirPermisos();
        construirUI();
    }

    @Override
    protected void onResume() {
        super.onResume();
        Actualizar.marcarAbierta(this, true);              // #4163: si se actualiza estando abierta, se vuelve a abrir
        if (Actualizar.exigir(this)) return;               // #4163: requisito para actualizarse sola
        Actualizar.revisar(this, true);                    // #4163: al abrir, ¿hay versión nueva? (la instala sola)
        Config.p(this).registerOnSharedPreferenceChangeListener(alCambiarLista);
        pintarMensajes();
        Aviso.reintentarEnFondo(this, 0);
        reloj.removeCallbacks(tic);
        reloj.postDelayed(tic, 20000);
    }

    @Override
    protected void onPause() {
        Actualizar.marcarAbierta(this, false);
        reloj.removeCallbacks(tic);
        Config.p(this).unregisterOnSharedPreferenceChangeListener(alCambiarLista);
        super.onPause();
    }

    private void pedirPermisos() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            requestPermissions(new String[]{
                    "android.permission.RECEIVE_SMS",
                    "android.permission.READ_SMS",
                    "android.permission.READ_PHONE_STATE",
                    "android.permission.POST_NOTIFICATIONS"
            }, 100);
        }
    }

    @Override
    public void onRequestPermissionsResult(int requestCode, String[] permissions, int[] grantResults) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults);
        construirUI(); // reconstruir: ya con permiso podemos listar las SIM
    }

    /** Encabezado con degradado (#4163, como Print y GPS): logo, nombre, versión en pastilla y el ícono ↻ de actualizar. */
    private View cabecera() {
        LinearLayout bar = new LinearLayout(this);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        GradientDrawable deg = new GradientDrawable(GradientDrawable.Orientation.TL_BR, new int[]{DEG1, DEG2});
        deg.setCornerRadii(new float[]{0, 0, 0, 0, 22 * dp, 22 * dp, 22 * dp, 22 * dp});
        bar.setBackground(deg);
        bar.setPadding(pad * 3 / 2, pad * 5 / 4, pad, pad * 3 / 2);

        ImageView logo = new ImageView(this);
        logo.setImageResource(R.drawable.logo_factupos);
        logo.setAdjustViewBounds(true);
        LinearLayout.LayoutParams lpLogo = new LinearLayout.LayoutParams((int) (44 * dp), (int) (44 * dp));
        lpLogo.setMargins(0, 0, pad, 0);
        bar.addView(logo, lpLogo);

        LinearLayout nombre = new LinearLayout(this);
        nombre.setOrientation(LinearLayout.VERTICAL);
        TextView t = texto("FactuPOS SMS", 20, "#ffffff");
        t.setTypeface(Typeface.DEFAULT_BOLD);
        nombre.addView(t);
        TextView pv = texto("v" + versionApp() + "  ·  pagos SINPE", 11, "#dbeafe");
        pv.setTypeface(Typeface.DEFAULT_BOLD);
        pv.setPadding(pad * 5 / 6, pad / 3, pad * 5 / 6, pad / 3);
        pv.setBackground(forma(0x26FFFFFF, 20, 0));
        LinearLayout.LayoutParams lpv = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lpv.setMargins(0, pad / 2, 0, 0);
        nombre.addView(pv, lpv);
        bar.addView(nombre, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView act = texto("\u21BB\uFE0E", 22, "#ffffff");
        act.setGravity(Gravity.CENTER);
        act.setBackground(new android.graphics.drawable.RippleDrawable(
                android.content.res.ColorStateList.valueOf(0x40FFFFFF), forma(0x26FFFFFF, 14, 0), null));
        act.setContentDescription("Buscar actualización");
        act.setClickable(true);
        act.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                Actualizar.buscarAhora(MainActivity.this, new Actualizar.Aviso() {
                    public void decir(String texto) { Toast.makeText(MainActivity.this, texto, Toast.LENGTH_LONG).show(); }
                });
            }
        });
        bar.addView(act, new LinearLayout.LayoutParams((int) (46 * dp), (int) (46 * dp)));
        return bar;
    }

    private GradientDrawable forma(int color, float radioDp, int borde) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(radioDp * dp);
        if (borde != 0) g.setStroke(Math.max(1, (int) dp), borde);
        return g;
    }

    private void construirUI() {
        col.removeAllViews();

        // ---- #4163: lo primero, si de verdad está cargando los pagos ----
        col.addView(seccion("¿Está cargando los pagos?"));
        col.addView(tarjetaCarga());

        // ---- Acciones (#3035). «Actualizar» salió de acá: ahora es el ícono ↻ de arriba y además es automática (#4163) ----
        col.addView(seccion("Acciones"));
        col.addView(fila(
                accion("↻", "Releer SMS", "sin repetir pagos", new View.OnClickListener() {
                    public void onClick(View v) { elegirPeriodoReleer(); }
                }, null),
                accion("▶", "Probar aviso", "no manda nada", new View.OnClickListener() {
                    public void onClick(View v) { Aviso.probar(MainActivity.this); }
                }, null)));
        View sonido = accion("🔔", "Sonido", "", new View.OnClickListener() {
            public void onClick(View v) {
                Config.setSonidoActivo(MainActivity.this, !Config.isSonidoActivo(MainActivity.this));
                refrescarSonido();
            }
        }, "sonido");
        LinearLayout.LayoutParams lpSon = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lpSon.setMargins(0, pad / 2, 0, 0);
        col.addView(sonido, lpSon);
        refrescarSonido();
        TextView ayudaSonido = texto("El sonido usa el volumen de la ALARMA: se oye aunque el teléfono esté en "
                + "silencio. Si algo no se pudo cargar, suena un pitido de error distinto.", 11, GRIS);
        ayudaSonido.setPadding((int) (2 * dp), pad / 2, 0, 0);
        col.addView(ayudaSonido);


        // ---- Segunda ficha: los celulares (chips) y la configuración (#3035) ----
        col.addView(seccion("Celulares y configuración"));
        LinearLayout conf = tarjetaBlanca();
        LinearLayout serv = new LinearLayout(this);
        serv.setOrientation(LinearLayout.HORIZONTAL);
        serv.setGravity(Gravity.CENTER_VERTICAL);
        estadoServicio = texto("", 14, TEXTO);
        estadoServicio.setTypeface(Typeface.DEFAULT_BOLD);
        serv.addView(estadoServicio, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        btnServicio = boton("", NAVY, "#ffffff");
        btnServicio.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) { toggleServicio(); }
        });
        serv.addView(btnServicio);
        conf.addView(serv);
        refrescarServicio();

        // una fila por SIM: la empresa de cada chip
        List<SubscriptionInfo> sims = null;
        try {
            SubscriptionManager sm = (SubscriptionManager) getSystemService(TELEPHONY_SUBSCRIPTION_SERVICE);
            if (sm != null) sims = sm.getActiveSubscriptionInfoList();
        } catch (SecurityException e) {
            // sin permiso aún
        }
        conf.addView(divisor());
        if (sims == null || sims.isEmpty()) {
            conf.addView(texto("Conceda los permisos de Teléfono y SMS y reabra la app para ver los chips.", 13, ROJO));
        } else {
            for (int i = 0; i < sims.size(); i++) {
                SubscriptionInfo info = sims.get(i);
                int slot = info.getSimSlotIndex();
                CharSequence carrier = info.getCarrierName();
                String numero = info.getNumber() != null ? info.getNumber() : "";
                String etiqueta = "SIM " + (slot + 1)
                        + (carrier != null && carrier.length() > 0 ? " · " + carrier : "")
                        + (!numero.isEmpty() ? " · " + numero : "");
                if (i > 0) conf.addView(divisor());
                agregarFichaSim(conf, slot, etiqueta);
            }
        }
        col.addView(conf);

        // ---- Último mensaje ----
        col.addView(seccion("Último mensaje"));
        ultimoMensaje = new LinearLayout(this);
        ultimoMensaje.setOrientation(LinearLayout.VERTICAL);
        col.addView(ultimoMensaje);


        // ---- Debajo del último: solo el aviso de pendientes. La lista de mensajes ya no va en la
        //      pantalla: se abre con «Ver mensajes SIM n» de cada celular (#3035). ----
        listaMensajes = new LinearLayout(this);
        listaMensajes.setOrientation(LinearLayout.VERTICAL);
        col.addView(listaMensajes);

        TextView salir = texto("Salir", 14, GRIS);
        salir.setGravity(Gravity.CENTER);
        salir.setPadding(0, pad, 0, pad);
        conToque(salir);
        salir.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) { finishAndRemoveTask(); }
        });
        LinearLayout.LayoutParams lpSalir = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lpSalir.setMargins(0, pad, 0, 0);
        col.addView(salir, lpSalir);

        pintarMensajes();
    }

    // ------------------------------------------------------- releer (#3035)

    private void elegirPeriodoReleer() {
        if (releyendo) return;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M
                && checkSelfPermission("android.permission.READ_SMS") != PackageManager.PERMISSION_GRANTED) {
            Toast.makeText(this, "Primero dele a la app el permiso para leer los SMS.", Toast.LENGTH_LONG).show();
            requestPermissions(new String[]{"android.permission.READ_SMS"}, 101);
            return;
        }
        final String[] opciones = {"Hoy", "Últimos 2 días", "Últimos 7 días", "Últimos 30 días"};
        final int[] dias = {0, 1, 6, 29};
        new AlertDialog.Builder(this)
                .setTitle("¿Qué SMS releer?")
                .setItems(opciones, new DialogInterface.OnClickListener() {
                    public void onClick(DialogInterface d, int i) { releer(dias[i], opciones[i]); }
                })
                .setNegativeButton("Cancelar", null)
                .show();
    }

    /** Relee desde la medianoche de hace {@code dias} días. */
    private void releer(int dias, String periodo) {
        java.util.Calendar cal = java.util.Calendar.getInstance();
        cal.set(java.util.Calendar.HOUR_OF_DAY, 0);
        cal.set(java.util.Calendar.MINUTE, 0);
        cal.set(java.util.Calendar.SECOND, 0);
        cal.set(java.util.Calendar.MILLISECOND, 0);
        cal.add(java.util.Calendar.DAY_OF_MONTH, -dias);
        final long desde = cal.getTimeInMillis();

        releyendo = true;
        final AlertDialog progreso = new AlertDialog.Builder(this)
                .setTitle("Releyendo SMS · " + periodo)
                .setMessage("Leyendo los mensajes del teléfono…")
                .setCancelable(false)
                .show();
        new Thread(new Runnable() {
            public void run() {
                final Releer.Resultado r = Releer.releer(MainActivity.this, desde, new Releer.Avance() {
                    public void en(final int hechos, final int total) {
                        runOnUiThread(new Runnable() {
                            public void run() { progreso.setMessage("Mandando " + hechos + " de " + total + "…"); }
                        });
                    }
                });
                runOnUiThread(new Runnable() {
                    public void run() {
                        releyendo = false;
                        progreso.dismiss();
                        if (isFinishing()) return;
                        new AlertDialog.Builder(MainActivity.this)
                                .setTitle(r.sinRevisar > 0 ? "Releer SMS · incompleto" : "Releer SMS · listo")
                                .setMessage(Releer.resumen(r))
                                .setPositiveButton("Aceptar", null)
                                .show();
                    }
                });
            }
        }).start();
    }

    // ------------------------------------------- ¿está cargando los pagos? (#4163)

    /**
     * Dueño (4-dic-2026, #4163, igual que en GPS): «que se vea si realmente está mandando». Los SMS entran cuando
     * entran (no hay latido), así que el veredicto no mira el reloj sino: servicio en marcha, permiso de SMS y que no
     * haya mensajes sin cargar. Los datos dicen cuándo entró el último y cuándo el servidor aceptó el último pago.
     */
    private View tarjetaCarga() {
        LinearLayout c = tarjetaBlanca();
        cajaVeredicto = new LinearLayout(this);
        cajaVeredicto.setGravity(Gravity.CENTER_VERTICAL);
        cajaVeredicto.setPadding(pad, pad * 5 / 6, pad, pad * 5 / 6);
        puntoVeredicto = new View(this);
        LinearLayout.LayoutParams plp = new LinearLayout.LayoutParams((int) (12 * dp), (int) (12 * dp));
        plp.setMargins(0, 0, pad, 0);
        cajaVeredicto.addView(puntoVeredicto, plp);
        LinearLayout tx = new LinearLayout(this);
        tx.setOrientation(LinearLayout.VERTICAL);
        txtVeredicto = texto("", 16, TEXTO);
        txtVeredicto.setTypeface(Typeface.DEFAULT_BOLD);
        txtVeredictoDet = texto("", 13, GRIS);
        tx.addView(txtVeredicto);
        tx.addView(txtVeredictoDet);
        cajaVeredicto.addView(tx, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        c.addView(cajaVeredicto);
        txtUltSms      = dato(c, "Último SMS recibido");
        txtUltCargado  = dato(c, "Último pago cargado");
        txtHoy         = dato(c, "Pagos cargados hoy");
        txtSinCargar   = dato(c, "Sin cargar");
        refrescarCarga();
        return c;
    }

    private TextView dato(LinearLayout c, String rotulo) {
        c.addView(divisor());
        LinearLayout f = new LinearLayout(this);
        f.setGravity(Gravity.CENTER_VERTICAL);
        f.addView(texto(rotulo, 13, GRIS), new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView v = texto("—", 14, TEXTO);
        v.setTypeface(Typeface.DEFAULT_BOLD);
        v.setGravity(Gravity.END);
        f.addView(v);
        c.addView(f);
        return v;
    }

    private void refrescarCarga() {
        if (cajaVeredicto == null) return;
        boolean activo = Config.isServicioActivo(this);
        boolean permiso = Build.VERSION.SDK_INT < Build.VERSION_CODES.M
                || checkSelfPermission("android.permission.RECEIVE_SMS") == PackageManager.PERMISSION_GRANTED;
        List<JSONObject> lista = Aviso.leer(this);
        int sinCargar = 0;
        for (JSONObject it : lista) if (Aviso.esPendiente(it)) sinCargar++;
        JSONObject ult = lista.isEmpty() ? null : lista.get(0);
        long cargado = Config.ultimoCargado(this);

        int nivel; String titulo, detalle;                  // 0 verde · 1 ámbar · 2 rojo
        if (!permiso)              { nivel = 2; titulo = "No está capturando"; detalle = "Falta el permiso de SMS: concédalo y vuelva a abrir la app."; }
        else if (!activo)          { nivel = 2; titulo = "No está capturando"; detalle = "El servicio está detenido: toque «Iniciar» abajo, en Celulares."; }
        else if (sinCargar > 0)    { nivel = 1; titulo = sinCargar == 1 ? "1 mensaje sin cargar" : sinCargar + " mensajes sin cargar"; detalle = "Se mandan solos al volver la conexión."; }
        else if (ult != null && !Aviso.bien(ult) && Aviso.CARGADO.equals(ult.optString("estado")))
                                   { nivel = 1; titulo = "El último entró sin empresa"; detalle = "Revise el nombre de la empresa del chip."; }
        else                       { nivel = 0; titulo = "Sí, está capturando y cargando"; detalle = ult == null ? "Esperando el primer SMS de pago." : "Todo lo que entró está cargado."; }

        int col  = nivel == 0 ? 0xFF10B981 : nivel == 1 ? 0xFFF59E0B : 0xFFEF4444;
        int bg   = nivel == 0 ? 0xFFECFDF5 : nivel == 1 ? 0xFFFFFBEB : 0xFFFEF2F2;
        int bord = nivel == 0 ? 0xFFA7F3D0 : nivel == 1 ? 0xFFFDE68A : 0xFFFECACA;
        int txt  = nivel == 0 ? 0xFF065F46 : nivel == 1 ? 0xFF92400E : 0xFF991B1B;
        GradientDrawable p = new GradientDrawable();
        p.setShape(GradientDrawable.OVAL);
        p.setColor(col);
        puntoVeredicto.setBackground(p);
        cajaVeredicto.setBackground(forma(bg, 12, bord));
        txtVeredicto.setText(titulo);
        txtVeredicto.setTextColor(txt);
        txtVeredictoDet.setText(detalle);

        txtUltSms.setText(ult == null ? "Ninguno" : hace(ult.optLong("t")));
        txtUltCargado.setText(cargado > 0 ? hace(cargado) : "—");
        txtHoy.setText(String.valueOf(Config.cargadosHoy(this)));
        txtSinCargar.setText(sinCargar == 0 ? "Ninguno" : String.valueOf(sinCargar));
        txtSinCargar.setTextColor(Color.parseColor(sinCargar == 0 ? VERDE : AMBAR));
    }

    /** «3:42 p. m. · hace 5 min» (o la fecha si no es de hoy). */
    private String hace(long t) {
        if (t <= 0) return "—";
        java.util.Date d = new java.util.Date(t);
        boolean hoy = new java.text.SimpleDateFormat("yyyyMMdd", java.util.Locale.US).format(d)
                .equals(new java.text.SimpleDateFormat("yyyyMMdd", java.util.Locale.US).format(new java.util.Date()));
        String h = new java.text.SimpleDateFormat(hoy ? "h:mm a" : "d/M h:mm a", new java.util.Locale("es", "CR")).format(d);
        long m = Math.max(0, (System.currentTimeMillis() - t) / 60000);
        String r = m < 1 ? "hace un momento" : m < 60 ? "hace " + m + " min" : m < 1440 ? "hace " + (m / 60) + " h" : "hace " + (m / 1440) + " días";
        return h + " · " + r;
    }

    /** Un chip: etiqueta, campo de la empresa con «Guardar» en la misma fila, y si esa empresa existe. */
    private void agregarFichaSim(LinearLayout destino, final int slot, String etiqueta) {
        LinearLayout cab = new LinearLayout(this);
        cab.setOrientation(LinearLayout.HORIZONTAL);
        cab.setGravity(Gravity.CENTER_VERTICAL);
        TextView lbl = texto(etiqueta, 13, TEXTO);
        lbl.setTypeface(Typeface.DEFAULT_BOLD);
        cab.addView(lbl, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        final String fEtiqueta = etiqueta;
        TextView ver = boton("Ver mensajes SIM " + (slot + 1), "#e8eefa", NAVY);
        ver.setTextSize(12);
        ver.setPadding(pad * 2 / 3, pad / 4, pad * 2 / 3, pad / 4);
        ver.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) { verMensajesChip(slot, fEtiqueta); }
        });
        cab.addView(ver);
        destino.addView(cab);

        LinearLayout filaCampo = new LinearLayout(this);
        filaCampo.setOrientation(LinearLayout.HORIZONTAL);
        filaCampo.setGravity(Gravity.CENTER_VERTICAL);
        filaCampo.setPadding(0, pad / 3, 0, 0);

        final EditText et = new EditText(this);
        et.setSingleLine(true);
        et.setTextSize(15);
        et.setHint("nombre de la empresa");
        et.setText(Config.getEmpresaForSlot(this, slot));
        et.setPadding(pad * 3 / 4, pad / 2, pad * 3 / 4, pad / 2);
        GradientDrawable bgCampo = new GradientDrawable();
        bgCampo.setColor(Color.parseColor("#f8fafc"));
        bgCampo.setStroke((int) (1 * dp), Color.parseColor("#cbd5e1"));
        bgCampo.setCornerRadius(8 * dp);
        et.setBackground(bgCampo);
        LinearLayout.LayoutParams lpCampo = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        lpCampo.setMargins(0, 0, pad / 2, 0);
        filaCampo.addView(et, lpCampo);

        final TextView verif = texto("", 12, GRIS);
        verif.setPadding(0, pad / 3, 0, 0);

        TextView guardar = boton("Guardar", NAVY, "#ffffff");
        guardar.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                String empresa = et.getText().toString().trim();
                Config.setEmpresaForSlot(MainActivity.this, slot, empresa);
                Toast.makeText(MainActivity.this, "Guardado SIM " + (slot + 1), Toast.LENGTH_SHORT).show();
                verificarEmpresa(empresa, verif);
            }
        });
        filaCampo.addView(guardar);
        destino.addView(filaCampo);
        destino.addView(verif);

        verificarEmpresa(Config.getEmpresaForSlot(this, slot), verif);
    }

    /**
     * Pregunta al servidor si existe la empresa y lo dice debajo de la ficha del SIM (#1307).
     * Un nombre mal escrito (ej. el nombre comercial en vez de la BD) deja los pagos sin aparecerle a nadie.
     */
    private void verificarEmpresa(final String empresa, final TextView destino) {
        if (empresa.isEmpty()) {
            pintarVerificacion(destino, "⚠ Sin empresa: sus mensajes no le aparecen a nadie.", "#b45309");
            return;
        }
        pintarVerificacion(destino, "Comprobando el nombre…", GRIS);
        new Thread(new Runnable() {
            public void run() {
                final Boolean existe = Poster.verificarEmpresa(Config.getToken(MainActivity.this), empresa);
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (existe == null) {
                            pintarVerificacion(destino, "No se pudo comprobar el nombre en este momento.", GRIS);
                        } else if (existe) {
                            pintarVerificacion(destino, "✓ La empresa «" + empresa + "» existe.", VERDE);
                        } else {
                            pintarVerificacion(destino, "✗ No existe ninguna empresa «" + empresa + "». Escriba el nombre "
                                    + "de la base de datos tal cual sale en amarillo al final del menú de FactuPOS "
                                    + "(pegado y en minúsculas).", "#b91c1c");
                        }
                    }
                });
            }
        }).start();
    }

    private void pintarVerificacion(TextView destino, String texto, String color) {
        destino.setText(texto);
        destino.setTextColor(Color.parseColor(color));
    }

    /** Pinta el último mensaje y, si hay mensajes sin cargar, el aviso con «Reintentar». */
    private void pintarMensajes() {
        refrescarCarga();
        if (ultimoMensaje == null || listaMensajes == null) return;
        List<JSONObject> lista = Aviso.leer(this);
        ultimoMensaje.removeAllViews();
        listaMensajes.removeAllViews();

        if (lista.isEmpty()) {
            LinearLayout vacio = tarjetaBlanca();
            vacio.addView(texto("Todavía no ha entrado ningún mensaje. Cuando entre, aparece aquí y suena.", 13, GRIS));
            ultimoMensaje.addView(vacio);
            return;
        }

        JSONObject ultimo = lista.get(0);
        View tarjeta = tarjetaMensaje(ultimo);
        ultimoMensaje.addView(tarjeta);
        // Parpadeo suave cuando entra un mensaje nuevo o cambia su estado, para que se note.
        String firma = ultimo.optString("clave") + "|" + ultimo.optString("estado");
        if (firmaUltimo != null && !firma.equals(firmaUltimo)) {
            tarjeta.setAlpha(0f);
            tarjeta.animate().alpha(1f).setDuration(700).start();
        }
        firmaUltimo = firma;

        int pendientes = 0;
        for (JSONObject it : lista) if (Aviso.esPendiente(it)) pendientes++;
        if (pendientes > 0) {
            LinearLayout aviso = tarjeta("#fef2f2", "#fca5a5");
            aviso.setOrientation(LinearLayout.HORIZONTAL);
            aviso.setGravity(Gravity.CENTER_VERTICAL);
            aviso.addView(texto("⚠ " + (pendientes == 1 ? "1 mensaje sin cargar" : pendientes + " mensajes sin cargar")
                    + ". Se mandan solos al volver la conexión.", 13, "#b91c1c"),
                    new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            TextView reintentar = boton("Reintentar", ROJO, "#ffffff");
            reintentar.setOnClickListener(new View.OnClickListener() {
                public void onClick(View v) {
                    Toast.makeText(MainActivity.this, "Reintentando…", Toast.LENGTH_SHORT).show();
                    Aviso.reintentarEnFondo(MainActivity.this, 0);
                }
            });
            aviso.addView(reintentar);
            listaMensajes.addView(aviso);
        }

    }

    /** El celular/chip por el que entró un mensaje: «SIM 1», «SIM 2»… (lo que guardó el receptor). */
    private String chipDe(JSONObject it) {
        String sim = it.optString("sim");
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("^SIM(\\d+)").matcher(sim);
        if (m.find()) return "SIM " + m.group(1);
        return sim.isEmpty() ? "Sin chip" : sim;
    }

    /** Botón «Ver mensajes» de un celular: abre la lista de los SMS que entraron por ese chip (#3035). */
    private void verMensajesChip(int slot, String etiqueta) {
        String chip = "SIM " + (slot + 1);
        LinearLayout filas = new LinearLayout(this);
        filas.setOrientation(LinearLayout.VERTICAL);
        int n = 0;
        for (JSONObject it : Aviso.leer(this)) {
            if (!chip.equals(chipDe(it))) continue;
            if (n++ > 0) filas.addView(divisor());
            filas.addView(filaMensaje(it));
        }
        if (n == 0) {
            TextView v = texto("Todavía no ha entrado ningún mensaje por este chip.", 13, GRIS);
            v.setPadding(pad, pad, pad, pad);
            filas.addView(v);
        }
        ScrollView sv = new ScrollView(this);
        sv.addView(filas);
        new AlertDialog.Builder(this)
                .setTitle(etiqueta + (n > 0 ? " · " + n + (n == 1 ? " mensaje" : " mensajes") : ""))
                .setView(sv)
                .setPositiveButton("Cerrar", null)
                .show();
    }

    /** Color de un mensaje según cómo le fue: rojo no cargado, gris enviando, ámbar sin empresa, verde bien. */
    private String colorDe(JSONObject it) {
        if (Aviso.esPendiente(it)) return ROJO;
        if (Aviso.ENVIANDO.equals(it.optString("estado"))) return GRIS;
        if (!Aviso.bien(it)) return AMBAR;
        return VERDE;
    }

    /** El último mensaje: tarjeta con franja de color a la izquierda. */
    private View tarjetaMensaje(JSONObject it) {
        String color = colorDe(it);
        LinearLayout card = tarjetaBlanca();
        card.setOrientation(LinearLayout.HORIZONTAL);
        card.setPadding(0, 0, 0, 0);
        View franja = new View(this);
        GradientDrawable bgF = new GradientDrawable();
        bgF.setColor(Color.parseColor(color));
        bgF.setCornerRadii(new float[]{10 * dp, 10 * dp, 0, 0, 0, 0, 10 * dp, 10 * dp});
        franja.setBackground(bgF);
        card.addView(franja, new LinearLayout.LayoutParams((int) (5 * dp), ViewGroup.LayoutParams.MATCH_PARENT));

        LinearLayout cuerpo = new LinearLayout(this);
        cuerpo.setOrientation(LinearLayout.VERTICAL);
        cuerpo.setPadding(pad, pad * 3 / 4, pad, pad * 3 / 4);
        TextView t = texto(Aviso.titulo(it), 16, color);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        cuerpo.addView(t);
        cuerpo.addView(texto(Aviso.detalle(it), 13, "#334155"));
        cuerpo.addView(texto(pie(it), 11, GRIS));
        card.addView(cuerpo, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        return card;
    }

    /** Un mensaje anterior: punto de color, título y detalle en una línea, y la hora. */
    private View filaMensaje(JSONObject it) {
        LinearLayout fila = new LinearLayout(this);
        fila.setOrientation(LinearLayout.HORIZONTAL);
        fila.setPadding(pad, pad / 2, pad, pad / 2);

        TextView punto = texto("●", 11, colorDe(it));
        punto.setPadding(0, (int) (2 * dp), pad / 2, 0);
        fila.addView(punto);

        LinearLayout cuerpo = new LinearLayout(this);
        cuerpo.setOrientation(LinearLayout.VERTICAL);
        TextView t = texto(Aviso.titulo(it), 13, TEXTO);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setSingleLine(true);
        t.setEllipsize(TextUtils.TruncateAt.END);
        cuerpo.addView(t);
        TextView d = texto(Aviso.detalle(it), 12, "#475569");
        d.setMaxLines(2);
        d.setEllipsize(TextUtils.TruncateAt.END);
        cuerpo.addView(d);
        cuerpo.addView(texto(pie(it), 11, GRIS));
        fila.addView(cuerpo, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        return fila;
    }

    /** Fecha y qué API atendió el mensaje (navy o legacy): mientras convivan las dos, así se ve cuál trabajó. */
    private String pie(JSONObject it) {
        String ruta = it.optString("ruta");
        return it.optString("fecha") + (ruta.isEmpty() ? "" : " · API " + ruta);
    }

    // --------------------------------------------------------- piezas de la UI

    /** Título chico de cada bloque, en mayúsculas. */
    private TextView seccion(String s) {
        TextView tv = texto(s.toUpperCase(), 11, GRIS);
        tv.setTypeface(Typeface.DEFAULT_BOLD);
        tv.setLetterSpacing(0.06f);
        tv.setPadding((int) (2 * dp), pad, 0, pad / 3);
        return tv;
    }

    private LinearLayout tarjetaBlanca() {
        return tarjeta("#ffffff", BORDE);
    }

    private LinearLayout tarjeta(String fondo, String borde) {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(pad, pad * 3 / 4, pad, pad * 3 / 4);
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(Color.parseColor(fondo));
        bg.setStroke((int) (1 * dp), Color.parseColor(borde));
        bg.setCornerRadius(14 * dp);
        card.setBackground(bg);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.setMargins(0, pad / 3, 0, 0);
        card.setLayoutParams(lp);
        return card;
    }

    private View divisor() {
        View v = new View(this);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, (int) dp));
        lp.setMargins(0, pad / 2, 0, pad / 2);
        v.setLayoutParams(lp);
        v.setBackgroundColor(Color.parseColor(BORDE));
        return v;
    }

    /** Botón chico de pastilla (en vez del Button gris de Android). */
    private TextView boton(String s, String fondo, String color) {
        TextView b = texto(s, 13, color);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setGravity(Gravity.CENTER);
        b.setPadding(pad, pad / 2, pad, pad / 2);
        pintarBoton(b, fondo);
        conToque(b);
        return b;
    }

    private void pintarBoton(TextView b, String fondo) {
        GradientDrawable bg = new GradientDrawable();
        bg.setColor(Color.parseColor(fondo));
        bg.setCornerRadius(8 * dp);
        b.setBackground(bg);
    }

    /** Una acción de la cuadrícula, compacta: ícono a la izquierda, nombre y una línea de ayuda. */
    private View accion(String icono, String titulo, String sub, View.OnClickListener al, String clave) {
        LinearLayout a = tarjetaBlanca();
        a.setOrientation(LinearLayout.HORIZONTAL);
        a.setGravity(Gravity.CENTER_VERTICAL);
        a.setPadding(pad * 2 / 3, pad / 3, pad / 2, pad / 3);
        TextView i = texto(icono, 15, NAVY);
        i.setPadding(0, 0, pad / 2, 0);
        a.addView(i);
        LinearLayout txt = new LinearLayout(this);
        txt.setOrientation(LinearLayout.VERTICAL);
        TextView t = texto(titulo, 12, TEXTO);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setSingleLine(true);
        t.setEllipsize(TextUtils.TruncateAt.END);
        txt.addView(t);
        TextView s = texto(sub, 10, GRIS);
        s.setSingleLine(true);
        s.setEllipsize(TextUtils.TruncateAt.END);
        txt.addView(s);
        a.addView(txt, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        if ("sonido".equals(clave)) subSonido = s;
        conToque(a);
        a.setOnClickListener(al);
        return a;
    }

    /** Dos vistas lado a lado, mitad y mitad. */
    private View fila(View izq, View der) {
        LinearLayout f = new LinearLayout(this);
        f.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams lpI = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f);
        lpI.setMargins(0, pad / 3, pad / 4, 0);
        LinearLayout.LayoutParams lpD = new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.MATCH_PARENT, 1f);
        lpD.setMargins(pad / 4, pad / 3, 0, 0);
        f.addView(izq, lpI);
        f.addView(der, lpD);
        return f;
    }

    /** El «brillo» de Android al tocar, para que se note que es un botón. */
    private void conToque(View v) {
        v.setClickable(true);
        try {
            TypedArray ta = obtainStyledAttributes(new int[]{android.R.attr.selectableItemBackground});
            v.setForeground(ta.getDrawable(0));
            ta.recycle();
        } catch (Exception ignored) { }
    }

    private TextView texto(String s, int sp, String color) {
        TextView tv = new TextView(this);
        tv.setText(s);
        tv.setTextSize(sp);
        tv.setTextColor(Color.parseColor(color));
        return tv;
    }

    private String versionApp() {
        try {
            return getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
        } catch (Exception e) {
            return "";
        }
    }

    private void toggleServicio() {
        if (Config.isServicioActivo(this)) {
            Config.setServicioActivo(this, false);
            stopService(new android.content.Intent(this, ForwardService.class));
        } else {
            Config.setServicioActivo(this, true);
            ForwardService.start(this);
        }
        refrescarServicio();
    }

    /** El estado del servicio sale en dos lados: la pastilla de la barra y la tarjeta Servicio. */
    private void refrescarServicio() {
        boolean activo = Config.isServicioActivo(this);
        if (pillEstado != null) {
            pillEstado.setText(activo ? "● En marcha" : "● Detenido");
            GradientDrawable bg = new GradientDrawable();
            bg.setColor(Color.parseColor(activo ? VERDE : ROJO));
            bg.setCornerRadius(20 * dp);
            pillEstado.setBackground(bg);
        }
        if (estadoServicio != null) {
            estadoServicio.setText(activo ? "✓ Capturando los SMS" : "Detenido: no se mandan los SMS");
            estadoServicio.setTextColor(Color.parseColor(activo ? VERDE : ROJO));
        }
        if (btnServicio != null) {
            btnServicio.setText(activo ? "Detener" : "Iniciar");
            pintarBoton(btnServicio, activo ? "#64748b" : VERDE);
        }
        refrescarCarga();
    }

    private void refrescarSonido() {
        if (subSonido != null) subSonido.setText(Config.isSonidoActivo(this) ? "ACTIVADO" : "DESACTIVADO");
    }
}
