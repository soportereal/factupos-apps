package com.factupos.app;

import android.Manifest;
import android.annotation.SuppressLint;
import android.app.DownloadManager;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.graphics.Bitmap;
import android.os.Environment;
import android.view.KeyEvent;
import android.view.View;
import android.webkit.CookieManager;
import android.webkit.PermissionRequest;
import android.webkit.URLUtil;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.content.ContextCompat;
import androidx.swiperefreshlayout.widget.SwipeRefreshLayout;

/**
 * FactuPOS App (#1523) — el unico trabajo de esta app es abrir factupos.com.
 *
 * POR QUE WEBVIEW PROPIA Y NO UN TWA: factupos.com es la pantalla de arranque (vive en
 * AWS) y de ahi salta sola a invefacon.com o invefacon.net, y despues de entrar al
 * subdominio de la empresa. Un TWA solo respeta los dominios que uno le lista uno por
 * uno —no acepta comodin—, asi que en cada salto le apareceria la barra del navegador
 * adentro, y cada empresa nueva obligaria a publicar una version nueva en la tienda.
 * La WebView controla toda la navegacion y no le importa el dominio.
 */
public class MainActivity extends AppCompatActivity {

    /** La pantalla de arranque. Ella decide a que servidor mandar al usuario. */
    private static final String URL_INICIO = "https://factupos.com/";

    /** Dominios de la casa: se quedan ADENTRO de la app. Todo lo demas sale al navegador. */
    private static final String[] DOMINIOS_PROPIOS = {
            "factupos.com", "invefacon.com", "invefacon.net", "soportereal.com"
    };

    private WebView web;
    private SwipeRefreshLayout refresco;
    private View pantallaSinConexion;

    /** Callback que deja abierto el <input type="file"> de la web mientras elige archivo. */
    private ValueCallback<Uri[]> esperandoArchivo;
    private ActivityResultLauncher<Intent> selectorArchivo;
    private ActivityResultLauncher<String> pedidoCamara;
    private PermissionRequest permisoWebPendiente;

    /**
     * #4091 — URL de la pagina principal. El puente de accesos corre en otro hilo y ahi no se
     * puede llamar a web.getUrl(), asi que se anota aca cada vez que la pagina cambia.
     */
    private volatile String urlPrincipal;

    String urlPrincipal() {
        return urlPrincipal;
    }

    @SuppressLint("SetJavaScriptEnabled")
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        // El tema de arranque pinta el fondo mientras carga; al entrar se vuelve al normal.
        setTheme(R.style.Theme_FactuPOS);
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);

        web = findViewById(R.id.web);
        refresco = findViewById(R.id.refresco);
        pantallaSinConexion = findViewById(R.id.sin_conexion);
        findViewById(R.id.btn_reintentar).setOnClickListener(v -> reintentar());

        registrarLanzadores();
        configurarWeb();

        if (savedInstanceState == null) {
            // Dueño 3-dic-2026 (#4129): toda app muestra su versión; esta no tiene encabezado → aviso al abrir.
            try {
                String v = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
                Toast.makeText(this, "FactuPOS v" + v, Toast.LENGTH_SHORT).show();
            } catch (Exception ignored) { }
        }

        if (savedInstanceState != null) {
            web.restoreState(savedInstanceState);
        } else if (hayInternet()) {
            web.loadUrl(URL_INICIO);
        } else {
            mostrarSinConexion(true);
        }
    }

    // ---------------------------------------------------------------- configuracion

    private void configurarWeb() {
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);          // el sistema guarda accesos en localStorage
        s.setDatabaseEnabled(true);
        s.setLoadWithOverviewMode(true);
        s.setUseWideViewPort(true);
        s.setSupportZoom(false);               // el sistema ya es responsive; el zoom lo estorba
        s.setBuiltInZoomControls(false);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setJavaScriptCanOpenWindowsAutomatically(true);
        s.setSupportMultipleWindows(false);
        s.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);

        // Marca propia en el User-Agent: deja que el sistema sepa que viene de la app
        // (por ejemplo para no ofrecer "instalar como aplicacion" cuando YA es la app).
        s.setUserAgentString(s.getUserAgentString() + " FactuPOSApp/" + BuildConfig.VERSION_NAME);

        // Sesion que sobrevive a cerrar la app: es lo que evita volver a escribir la clave.
        CookieManager cookies = CookieManager.getInstance();
        cookies.setAcceptCookie(true);
        cookies.setAcceptThirdPartyCookies(web, true);

        // #4091: «Tus accesos» en UN solo lugar del telefono, no uno por dominio.
        web.addJavascriptInterface(new AccesosPuente(this), "FactuPOSAccesos");

        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest req) {
                return manejarUrl(req.getUrl());
            }

            @Override
            public void onPageStarted(WebView v, String url, Bitmap icono) {
                urlPrincipal = url;
            }

            @Override
            public void doUpdateVisitedHistory(WebView v, String url, boolean recarga) {
                urlPrincipal = url;
            }

            @Override
            public void onPageFinished(WebView v, String url) {
                urlPrincipal = url;
                refresco.setRefreshing(false);
                CookieManager.getInstance().flush();
            }

            @Override
            public void onReceivedError(WebView v, WebResourceRequest req, WebResourceError err) {
                // Solo la pagina principal: que una imagen suelta falle no es "sin conexion".
                if (req.isForMainFrame()) {
                    refresco.setRefreshing(false);
                    mostrarSinConexion(true);
                }
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView v, ValueCallback<Uri[]> callback,
                                             FileChooserParams params) {
                if (esperandoArchivo != null) esperandoArchivo.onReceiveValue(null);
                esperandoArchivo = callback;
                try {
                    selectorArchivo.launch(params.createIntent());
                    return true;
                } catch (Exception e) {
                    esperandoArchivo = null;
                    return false;
                }
            }

            @Override
            public void onPermissionRequest(PermissionRequest req) {
                // La web pide la camara (escanear codigos). Primero la tiene que dar Android.
                runOnUiThread(() -> {
                    if (ContextCompat.checkSelfPermission(MainActivity.this, Manifest.permission.CAMERA)
                            == PackageManager.PERMISSION_GRANTED) {
                        req.grant(req.getResources());
                    } else {
                        permisoWebPendiente = req;
                        pedidoCamara.launch(Manifest.permission.CAMERA);
                    }
                });
            }
        });

        // Descargas: los PDF y XML de Hacienda caen en la carpeta Descargas del telefono.
        web.setDownloadListener((url, userAgent, contentDisposition, mimeType, contentLength) -> {
            try {
                String nombre = URLUtil.guessFileName(url, contentDisposition, mimeType);
                DownloadManager.Request pedido = new DownloadManager.Request(Uri.parse(url));
                pedido.setMimeType(mimeType);
                pedido.addRequestHeader("User-Agent", userAgent);
                pedido.addRequestHeader("Cookie", CookieManager.getInstance().getCookie(url));
                pedido.setTitle(nombre);
                pedido.setNotificationVisibility(
                        DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
                pedido.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, nombre);
                DownloadManager dm = (DownloadManager) getSystemService(DOWNLOAD_SERVICE);
                if (dm != null) dm.enqueue(pedido);
                Toast.makeText(this, R.string.descargando, Toast.LENGTH_LONG).show();
            } catch (Exception e) {
                Toast.makeText(this, R.string.descarga_fallo, Toast.LENGTH_LONG).show();
            }
        });

        refresco.setOnRefreshListener(() -> {
            if (hayInternet()) {
                web.reload();
            } else {
                refresco.setRefreshing(false);
                mostrarSinConexion(true);
            }
        });
    }

    private void registrarLanzadores() {
        selectorArchivo = registerForActivityResult(
                new ActivityResultContracts.StartActivityForResult(),
                resultado -> {
                    if (esperandoArchivo == null) return;
                    Uri[] uris = null;
                    Intent datos = resultado.getData();
                    if (resultado.getResultCode() == RESULT_OK && datos != null) {
                        uris = WebChromeClient.FileChooserParams.parseResult(
                                resultado.getResultCode(), datos);
                    }
                    // Devolver null tambien es obligatorio: sin eso el campo de la web
                    // queda trabado y no vuelve a abrir el selector nunca mas.
                    esperandoArchivo.onReceiveValue(uris);
                    esperandoArchivo = null;
                });

        pedidoCamara = registerForActivityResult(
                new ActivityResultContracts.RequestPermission(),
                concedido -> {
                    if (permisoWebPendiente == null) return;
                    if (concedido) {
                        permisoWebPendiente.grant(permisoWebPendiente.getResources());
                    } else {
                        permisoWebPendiente.deny();
                        Toast.makeText(this, R.string.sin_camara, Toast.LENGTH_LONG).show();
                    }
                    permisoWebPendiente = null;
                });
    }

    // ---------------------------------------------------------------- navegacion

    /** true = lo abre otra app; false = sigue adentro de la WebView. */
    private boolean manejarUrl(Uri destino) {
        String esquema = destino.getScheme();
        if (esquema == null) return false;

        // Correo, telefono, WhatsApp y demas los atiende quien corresponde.
        if (!esquema.equals("http") && !esquema.equals("https")) {
            return abrirAfuera(destino);
        }
        if (esDominioPropio(destino.getHost())) return false;
        return abrirAfuera(destino);
    }

    private boolean abrirAfuera(Uri destino) {
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, destino));
        } catch (Exception e) {
            Toast.makeText(this, R.string.no_se_pudo_abrir, Toast.LENGTH_SHORT).show();
        }
        return true;
    }

    boolean esDominioPropio(String host) {
        if (host == null) return false;
        host = host.toLowerCase();
        for (String d : DOMINIOS_PROPIOS) {
            // El punto de "." + d es lo que impide que "nofactupos.com" pase por propio.
            if (host.equals(d) || host.endsWith("." + d)) return true;
        }
        return false;
    }

    @Override
    public boolean onKeyDown(int codigo, KeyEvent evento) {
        if (codigo == KeyEvent.KEYCODE_BACK && web.canGoBack()) {
            web.goBack();
            return true;
        }
        return super.onKeyDown(codigo, evento);
    }

    // ---------------------------------------------------------------- sin conexion

    private boolean hayInternet() {
        ConnectivityManager cm = (ConnectivityManager) getSystemService(CONNECTIVITY_SERVICE);
        if (cm == null) return true;   // ante la duda, dejarlo intentar
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            NetworkCapabilities cap = cm.getNetworkCapabilities(cm.getActiveNetwork());
            return cap != null && cap.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
        }
        return cm.getActiveNetworkInfo() != null && cm.getActiveNetworkInfo().isConnected();
    }

    private void mostrarSinConexion(boolean mostrar) {
        pantallaSinConexion.setVisibility(mostrar ? View.VISIBLE : View.GONE);
        refresco.setVisibility(mostrar ? View.GONE : View.VISIBLE);
    }

    private void reintentar() {
        if (!hayInternet()) {
            Toast.makeText(this, R.string.sigue_sin_internet, Toast.LENGTH_SHORT).show();
            return;
        }
        mostrarSinConexion(false);
        if (web.getUrl() == null) {
            web.loadUrl(URL_INICIO);
        } else {
            web.reload();
        }
    }

    // ---------------------------------------------------------------- ciclo de vida

    @Override
    protected void onSaveInstanceState(Bundle estado) {
        super.onSaveInstanceState(estado);
        web.saveState(estado);
    }

    @Override
    protected void onResume() {
        super.onResume();
        Actualizar.marcarAbierta(this, true);              // #4129: si se actualiza estando abierta, se vuelve a abrir
        if (Actualizar.exigir(this)) return;               // #4129: requisito (solo versión catálogo)
        Actualizar.revisar(this, true);                    // #4129: ¿hay versión nueva? (versión tienda: no hace nada)
    }

    @Override
    protected void onPause() {
        super.onPause();
        Actualizar.marcarAbierta(this, false);
        CookieManager.getInstance().flush();   // que la sesion sobreviva si lo matan
    }
}
