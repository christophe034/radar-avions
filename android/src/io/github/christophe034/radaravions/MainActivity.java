package io.github.christophe034.radaravions;

import android.Manifest;
import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.view.Window;
import android.webkit.GeolocationPermissions;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * Radar avions pour Android : la même page index.html que la version PC, affichée dans une WebView.
 * Les adresses api/... de la page sont servies par Relais (dans l'appli), qui remplace radar.ps1.
 */
public class MainActivity extends Activity {

    /** Adresse « interne » de la page : réservée par Android aux contenus d'une appli, jamais sur le réseau. */
    static final String HOTE = "appassets.androidplatform.net";

    private WebView web;
    private Relais relais;
    private GeolocationPermissions.Callback geoRappel;
    private String geoOrigine;

    @Override
    protected void onCreate(Bundle etat) {
        super.onCreate(etat);
        requestWindowFeature(Window.FEATURE_NO_TITLE);
        getWindow().setStatusBarColor(0xff0b0e13);
        getWindow().setNavigationBarColor(0xff0b0e13);

        relais = new Relais(this);
        web = new WebView(this);
        web.setBackgroundColor(0xff0b0e13);
        setContentView(web);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);          // réglages et vue gardés (localStorage)
        s.setDatabaseEnabled(true);
        s.setGeolocationEnabled(true);         // bouton « Ma position »
        s.setUserAgentString(s.getUserAgentString() + " RadarAvions/1.0");

        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                if (!HOTE.equals(u.getHost())) return null;      // cartes, photos… : réseau normal
                return relais.repondre(u);
            }

            @Override
            @SuppressWarnings("deprecation")
            public boolean shouldOverrideUrlLoading(WebView v, String url) {
                Uri u = Uri.parse(url);
                if (HOTE.equals(u.getHost())) return false;
                try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception e) { /* pas de navigateur */ }
                return true;                                      // liens externes : navigateur du téléphone
            }
        });

        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public void onGeolocationPermissionsShowPrompt(String origine, GeolocationPermissions.Callback rappel) {
                if (Build.VERSION.SDK_INT >= 23
                        && checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) != PackageManager.PERMISSION_GRANTED) {
                    geoRappel = rappel;
                    geoOrigine = origine;
                    requestPermissions(new String[]{Manifest.permission.ACCESS_FINE_LOCATION,
                            Manifest.permission.ACCESS_COARSE_LOCATION}, 1);
                } else {
                    rappel.invoke(origine, true, false);
                }
            }
        });

        if (etat != null) web.restoreState(etat);
        else web.loadUrl("https://" + HOTE + "/");
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] permissions, int[] resultats) {
        boolean ok = resultats.length > 0 && resultats[0] == PackageManager.PERMISSION_GRANTED;
        if (geoRappel != null) { geoRappel.invoke(geoOrigine, ok, false); geoRappel = null; }
    }

    /** Retour : ferme d'abord ce qui est ouvert dans la page (fiche, aide, réglages), sinon quitte. */
    @Override
    public void onBackPressed() {
        web.evaluateJavascript("window.retourAndroid ? window.retourAndroid() : false", new ValueCallback<String>() {
            @Override
            public void onReceiveValue(String v) {
                if (!"true".equals(v)) finish();
            }
        });
    }

    @Override
    protected void onSaveInstanceState(Bundle etat) {
        super.onSaveInstanceState(etat);
        web.saveState(etat);
    }

    @Override
    protected void onPause() { super.onPause(); web.onPause(); }

    @Override
    protected void onResume() { super.onResume(); web.onResume(); }
}
