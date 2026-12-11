package io.github.christophe034.radaravions;

import android.content.Context;
import android.net.Uri;
import android.webkit.WebResourceResponse;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.Charset;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Le relais de radar.ps1, dans l'appli : sert index.html, va chercher les avions chez adsb.lol
 * (adsb.fi en secours), cherche un vol, et ajoute la liste plane-alert-db.
 * Mêmes règles que sur PC : un relevé gardé 10 s par zone, au plus un appel toutes les 3 s par
 * source, pause de 30 s à 5 min après un refus « trop de demandes » (429).
 */
class Relais {

    private static final Charset UTF8 = Charset.forName("UTF-8");
    private static final String AGENT = "radar-avions-android/1.0";
    private static final String LISTE_URL =
            "https://raw.githubusercontent.com/sdr-enthusiasts/plane-alert-db/main/plane-alert-db.csv";

    private static class Source {
        final String nom, point, indicatif, immat, hex;
        long pause, dernier;
        int refus;
        final String sqk;
        Source(String nom, String point, String indicatif, String immat, String hex, String sqk) {
            this.nom = nom; this.point = point; this.indicatif = indicatif; this.immat = immat; this.hex = hex; this.sqk = sqk;
        }
    }

    private static class Releve {
        final byte[] corps; final long quand; final String nom;
        Releve(byte[] corps, long quand, String nom) { this.corps = corps; this.quand = quand; this.nom = nom; }
    }

    private static class Refus extends IOException {
        final int code;
        Refus(int code) { super("HTTP " + code); this.code = code; }
    }

    private final Context ctx;
    private final Source[] sources = {
        new Source("adsb.lol", "https://api.adsb.lol/v2/point/%s/%s/%d",
                "https://api.adsb.lol/v2/callsign/%s", "https://api.adsb.lol/v2/reg/%s", "https://api.adsb.lol/v2/hex/%s",
                "https://api.adsb.lol/v2/sqk/%s"),
        new Source("adsb.fi", "https://opendata.adsb.fi/api/v2/lat/%s/lon/%s/dist/%d",
                "https://opendata.adsb.fi/api/v2/callsign/%s", "https://opendata.adsb.fi/api/v2/registration/%s",
                "https://opendata.adsb.fi/api/v2/hex/%s", "https://opendata.adsb.fi/api/v2/sqk/%s")
    };
    private int source = 0;
    private long depuis = 0;
    private final Map<String, Releve> releves = new HashMap<>();
    private volatile Map<String, String> liste = new HashMap<>();
    private byte[] urgences = null;
    private long urgencesQuand = 0;
    private final Map<String, Releve> metars = new HashMap<>();
    private long listeVerifiee = 0;

    Relais(Context ctx) {
        this.ctx = ctx.getApplicationContext();
        majListe();
    }

    // ------------------------------------------------------------------ réponses à la page

    WebResourceResponse repondre(Uri u) {
        String chemin = u.getPath() == null ? "/" : u.getPath();
        try {
            if (chemin.equals("/") || chemin.equals("/index.html")) {
                return reponse(200, "text/html", lireTout(ctx.getAssets().open("index.html")), null);
            }
            if (chemin.equals("/api/avions")) {
                double lat = Double.parseDouble(u.getQueryParameter("lat"));
                double lon = Double.parseDouble(u.getQueryParameter("lon"));
                int nm = Math.max(1, Math.min(250, Integer.parseInt(u.getQueryParameter("nm"))));
                if (Math.abs(lat) > 90 || Math.abs(lon) > 180) throw new NumberFormatException();
                Releve r = avions(lat, lon, nm);
                Map<String, String> entetes = new HashMap<>();
                entetes.put("X-Radar-Source", r.nom);
                String l = enTeteListe(r.corps);
                if (l != null) entetes.put("X-Radar-Liste", l);
                return reponse(200, "application/json", r.corps, entetes);
            }
            if (chemin.equals("/api/urgences")) {
                return reponse(200, "application/json", urgences(), null);
            }
            if (chemin.equals("/api/metar")) {
                byte[] r = metar(u.getQueryParameter("ids"));
                if (r == null) return texte(400, "code invalide");
                return reponse(200, "application/json", r, null);
            }
            if (chemin.equals("/api/vol")) {
                byte[] r = vol(u.getQueryParameter("q"));
                if (r == null) return texte(400, "recherche invalide");
                return reponse(200, "application/json", r, null);
            }
            return texte(404, "introuvable");
        } catch (NumberFormatException | NullPointerException e) {
            return texte(400, "paramètres lat, lon, nm attendus");
        } catch (Exception e) {
            return texte(502, e.getMessage() == null ? "erreur" : e.getMessage());
        }
    }

    private static WebResourceResponse reponse(int code, String type, byte[] corps, Map<String, String> entetes) {
        Map<String, String> h = entetes == null ? new HashMap<String, String>() : entetes;
        h.put("Cache-Control", "no-store");
        String raison = code == 200 ? "OK" : code == 400 ? "Bad Request" : code == 404 ? "Not Found" : "Bad Gateway";
        return new WebResourceResponse(type, "utf-8", code, raison, h, new ByteArrayInputStream(corps));
    }

    private static WebResourceResponse texte(int code, String t) {
        return reponse(code, "text/plain", t.getBytes(UTF8), null);
    }

    // ------------------------------------------------------------------ avions autour d'un point

    private synchronized Releve avions(double lat, double lon, int nm) throws IOException {
        String la = String.format(Locale.ROOT, "%.4f", lat), lo = String.format(Locale.ROOT, "%.4f", lon);
        String cle = la + "/" + lo + "/" + nm;
        long maintenant = System.currentTimeMillis();
        Releve c = releves.get(cle);
        if (c != null && maintenant - c.quand < 10000) return c;
        if (source != 0 && maintenant - depuis > 600000) source = 0;      // 10 min après : retour à la source principale
        String erreur = "aucune source";
        for (int essai = 0; essai < sources.length; essai++) {
            Source s = sources[(source + essai) % sources.length];
            if (maintenant < s.pause) { erreur = s.nom + " en pause (trop de demandes)"; continue; }
            if (maintenant - s.dernier < 3000) { erreur = s.nom + " : appel trop rapproché"; continue; }
            s.dernier = maintenant;
            try {
                byte[] corps = telecharger(String.format(Locale.ROOT, s.point, la, lo, nm), 15000);
                s.refus = 0;
                Releve r = new Releve(corps, System.currentTimeMillis(), s.nom);
                releves.put(cle, r);
                for (Iterator<Releve> it = releves.values().iterator(); it.hasNext(); ) {
                    if (System.currentTimeMillis() - it.next().quand > 300000) it.remove();
                }
                return r;
            } catch (IOException e) {
                erreur = s.nom + " : " + e.getMessage();
                if (e instanceof Refus && ((Refus) e).code == 429) {
                    s.refus++;
                    s.pause = System.currentTimeMillis() + Math.min(300000L, 30000L << Math.min(4, s.refus - 1));
                }
                if (s == sources[source]) { source = (source + 1) % sources.length; depuis = System.currentTimeMillis(); }
            }
        }
        if (c != null && maintenant - c.quand < 180000) return c;           // dernier relevé de la zone
        throw new IOException(erreur);
    }

    // ------------------------------------------------------------------ urgences et météo

    /** Avions en 7700, 7600, 7500 dans le monde entier, gardés 60 s : {"r":[7700, 7600, 7500]}. */
    private synchronized byte[] urgences() {
        if (urgences != null && System.currentTimeMillis() - urgencesQuand < 60000) return urgences;
        StringBuilder b = new StringBuilder("{\"r\":[");
        String[] codes = {"7700", "7600", "7500"};
        for (int i = 0; i < codes.length; i++) {
            String morceau = "{\"ac\":[]}";
            for (Source s : sources) {
                if (System.currentTimeMillis() < s.pause) continue;
                try { morceau = new String(telecharger(String.format(Locale.ROOT, s.sqk, codes[i]), 15000), UTF8); break; }
                catch (Refus e) { if (e.code == 429) s.pause = System.currentTimeMillis() + 30000; }
                catch (IOException e) { /* source suivante */ }
            }
            b.append(i == 0 ? "" : ",").append(morceau);
        }
        urgences = b.append("]}").toString().getBytes(UTF8);
        urgencesQuand = System.currentTimeMillis();
        return urgences;
    }

    /** Météo (METAR) d'un aéroport, gardée 10 min. */
    private synchronized byte[] metar(String id) {
        if (id == null) return null;
        id = id.trim().toUpperCase(Locale.ROOT);
        if (!id.matches("[A-Z0-9]{3,4}")) return null;
        Releve c = metars.get(id);
        if (c != null && System.currentTimeMillis() - c.quand < 600000) return c.corps;
        byte[] corps;
        try { corps = telecharger("https://aviationweather.gov/api/data/metar?format=json&ids=" + id, 15000); }
        catch (IOException e) { corps = "[]".getBytes(UTF8); }
        if (corps.length == 0) corps = "[]".getBytes(UTF8);
        metars.put(id, new Releve(corps, System.currentTimeMillis(), id));
        return corps;
    }

    // ------------------------------------------------------------------ recherche d'un vol

    private byte[] vol(String q) {
        if (q == null) return null;
        q = q.trim().toUpperCase(Locale.ROOT);
        if (!q.matches("[A-Z0-9-]{2,10}")) return null;
        List<String> sortes = new ArrayList<>();
        if (q.matches("[0-9A-F]{6}")) sortes.add("hex");
        if (q.contains("-") || q.matches("N[0-9].*")) { sortes.add("immat"); sortes.add("indicatif"); }
        else { sortes.add("indicatif"); sortes.add("immat"); }
        for (Source s : sources) {
            if (System.currentTimeMillis() < s.pause) continue;
            for (String sorte : sortes) {
                String modele = sorte.equals("hex") ? s.hex : sorte.equals("immat") ? s.immat : s.indicatif;
                String val = sorte.equals("hex") ? q.toLowerCase(Locale.ROOT) : q;
                try {
                    byte[] r = telecharger(String.format(Locale.ROOT, modele, Uri.encode(val)), 15000);
                    if (new String(r, UTF8).matches("(?s).*\"lat\"\\s*:.*")) return r;
                } catch (Refus e) {
                    if (e.code == 429) { s.pause = System.currentTimeMillis() + 30000; break; }
                } catch (IOException e) { /* source suivante */ }
            }
        }
        return "{\"ac\":[]}".getBytes(UTF8);
    }

    // ------------------------------------------------------------------ liste plane-alert-db

    /** Hex OACI -> « Catégorie · Exploitant », téléchargée une fois par semaine (2,5 Mo). */
    private void majListe() {
        long maintenant = System.currentTimeMillis();
        if (maintenant - listeVerifiee < 3600000) return;
        listeVerifiee = maintenant;
        new Thread(new Runnable() {
            @Override
            public void run() {
                File f = new File(ctx.getFilesDir(), "plane-alert-db.csv");
                if (!f.exists() || System.currentTimeMillis() - f.lastModified() > 7L * 86400000) {
                    try {
                        byte[] b = telecharger(LISTE_URL, 60000);
                        if (new String(b, 0, Math.min(5, b.length), UTF8).equals("$ICAO")) {
                            FileOutputStream o = new FileOutputStream(f);
                            try { o.write(b); } finally { o.close(); }
                        }
                    } catch (IOException e) { /* on garde l'ancienne */ }
                }
                if (!f.exists()) return;
                try {
                    liste = lireListe(lireTout(new FileInputStream(f)));
                } catch (IOException e) { /* liste vide */ }
            }
        }).start();
    }

    private static Map<String, String> lireListe(byte[] b) {
        Map<String, String> t = new HashMap<>();
        String[] lignes = new String(b, UTF8).split("\r?\n");
        if (lignes.length == 0) return t;
        List<String> tete = champs(lignes[0]);
        int iHex = tete.indexOf("$ICAO"), iCat = tete.indexOf("Category"), iExp = tete.indexOf("$Operator");
        if (iHex < 0) return t;
        for (int i = 1; i < lignes.length; i++) {
            List<String> c = champs(lignes[i]);
            if (c.size() <= iHex) continue;
            String hex = c.get(iHex).trim().toLowerCase(Locale.ROOT);
            if (hex.isEmpty()) continue;
            String cat = iCat >= 0 && iCat < c.size() ? c.get(iCat).trim() : "";
            String exp = iExp >= 0 && iExp < c.size() ? c.get(iExp).trim() : "";
            t.put(hex, cat.isEmpty() ? exp : exp.isEmpty() ? cat : cat + " · " + exp);
        }
        return t;
    }

    private static List<String> champs(String ligne) {        // CSV avec guillemets
        List<String> r = new ArrayList<>();
        StringBuilder cur = new StringBuilder();
        boolean guil = false;
        for (int i = 0; i < ligne.length(); i++) {
            char ch = ligne.charAt(i);
            if (guil) {
                if (ch == '"') {
                    if (i + 1 < ligne.length() && ligne.charAt(i + 1) == '"') { cur.append('"'); i++; }
                    else guil = false;
                } else cur.append(ch);
            } else if (ch == '"') guil = true;
            else if (ch == ',') { r.add(cur.toString()); cur.setLength(0); }
            else cur.append(ch);
        }
        r.add(cur.toString());
        return r;
    }

    private static final Pattern HEX = Pattern.compile("\"hex\"\\s*:\\s*\"~?([0-9a-fA-F]{6})\"");

    /** Les avions du relevé qui sont dans la liste, en JSON encodé pour un en-tête HTTP. */
    private String enTeteListe(byte[] corps) {
        majListe();
        Map<String, String> l = liste;
        if (l.isEmpty()) return null;
        StringBuilder json = new StringBuilder();
        Matcher m = HEX.matcher(new String(corps, UTF8));
        while (m.find()) {
            String h = m.group(1).toLowerCase(Locale.ROOT), v = l.get(h);
            if (v == null) continue;
            json.append(json.length() == 0 ? "{" : ",").append('"').append(h).append("\":\"")
                .append(v.replace("\\", "\\\\").replace("\"", "\\\"")).append('"');
        }
        if (json.length() == 0) return null;
        return Uri.encode(json.append('}').toString());
    }

    // ------------------------------------------------------------------ réseau

    private static byte[] telecharger(String url, int delai) throws IOException {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setConnectTimeout(delai);
        c.setReadTimeout(delai);
        c.setRequestProperty("User-Agent", AGENT);
        try {
            int code = c.getResponseCode();
            if (code != 200) throw new Refus(code);
            return lireTout(c.getInputStream());
        } finally {
            c.disconnect();
        }
    }

    private static byte[] lireTout(InputStream in) throws IOException {
        try {
            ByteArrayOutputStream o = new ByteArrayOutputStream();
            byte[] tampon = new byte[16384];
            int n;
            while ((n = in.read(tampon)) > 0) o.write(tampon, 0, n);
            return o.toByteArray();
        } finally {
            in.close();
        }
    }
}
