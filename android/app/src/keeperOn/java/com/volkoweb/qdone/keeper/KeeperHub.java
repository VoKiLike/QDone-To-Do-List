package com.volkoweb.qdone.keeper;

import java.io.*;
import java.net.*;
import java.util.Locale;
import java.util.concurrent.*;
import javax.net.ssl.HttpsURLConnection;

/** One explicit foreground model download. No accounts, cookies, arbitrary endpoints or persistent HTTP cache. */
public final class KeeperHub {
    public static final String OFFICIAL = "https://huggingface.co/QBiXTeam/keeper-lite/resolve/main/Keeper-Lite.qkeeper";
    static final long LIMIT = 35L << 20;
    private static final long DEADLINE_MS = TimeUnit.MINUTES.toMillis(3);
    public static final class Problem extends IOException {
        public final String code;
        public Problem(String code) { super(code); this.code = code; }
    }
    public interface Install { void accept(InputStream input) throws Exception; }
    interface Connector { HttpURLConnection open(URL url) throws IOException; }
    private final Connector connect;
    private final long limit, deadlineMs;
    public volatile long received, expected = -1;
    public volatile String phase = "loading";
    private volatile long start;
    private boolean cancelled, committing, expired;
    private static final ScheduledThreadPoolExecutor TIMER = new ScheduledThreadPoolExecutor(1, r -> {
        Thread t=new Thread(r,"keeper-download-deadline"); t.setDaemon(true); return t;
    });
    static { TIMER.setRemoveOnCancelPolicy(true); }
    private synchronized void expire() {
        if (!"loading".equals(phase)) return;
        expired=true;
        disconnectAsync();
    }
    private void disconnectAsync() {
        HttpURLConnection c=active;
        if(c!=null) { Thread t=new Thread(c::disconnect,"keeper-disconnect");t.setDaemon(true);t.start(); }
    }
    private HttpURLConnection active;

    public KeeperHub() { this(url -> {
        if (CookieHandler.getDefault() != null) throw new Problem("network");
        return (HttpsURLConnection) url.openConnection();
    }, LIMIT, DEADLINE_MS); }
    KeeperHub(Connector connect, long limit, long deadlineMs) {
        this.connect = connect; this.limit = limit; this.deadlineMs = deadlineMs;
    }
    public synchronized boolean cancel() {
        if (committing) return false;
        cancelled = true;
        // Never run network I/O on the UI thread, including disconnect().
        disconnectAsync();
        return true;
    }
    private synchronized void check() throws Problem {
        if (cancelled) throw new Problem("cancelled");
        if (expired || ("loading".equals(phase) && TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-start) >= deadlineMs))
            throw new Problem("timeout");
    }
    public synchronized void beginCommit() throws Problem { check(); committing = true; phase = "installing"; }
    private static URI safe(String s) throws Problem {
        if (s == null || s.length() > 16384) throw new Problem("url");
        try {
            URI u = new URI(s);
            if (!"https".equalsIgnoreCase(u.getScheme()) || u.getHost()==null || u.getRawUserInfo()!=null ||
                u.getPort()!=-1 || u.getRawFragment()!=null || !u.normalize().equals(u)) throw new Problem("url");
            return u;
        } catch (URISyntaxException e) { throw new Problem("url"); }
    }
    /** Accept copy/paste from Files and versions: blob link or direct resolve link. Disallow secrets in links. */
    public static URI source(String input) throws Problem {
        URI u = safe(input == null ? OFFICIAL : input.trim());
        String q = u.getRawQuery(), path = u.getRawPath();
        if (!"huggingface.co".equalsIgnoreCase(u.getHost()) || (q != null && !q.equals("download=true")) ||
            path.length()>1024 || !path.matches("/[A-Za-z0-9_-][A-Za-z0-9_.-]*/[A-Za-z0-9_-][A-Za-z0-9_.-]*/(?:blob|resolve)/[A-Za-z0-9_-][A-Za-z0-9_.-]*/(?:[A-Za-z0-9_-][A-Za-z0-9_.-]*/)*[A-Za-z0-9_-][A-Za-z0-9_.-]*\\.qkeeper"))
            throw new Problem("url");
        String[] parts=path.split("/"); parts[3]="resolve";
        StringBuilder out=new StringBuilder("https://huggingface.co");
        for(int i=1;i<parts.length;i++) out.append("/").append(parts[i]);
        return URI.create(out.toString());
    }
    static URI redirect(URI from, String location) throws Problem {
        if (location == null || location.length()>16384) throw new Problem("redirect");
        URI to;
        try { to = safe(from.resolve(new URI(location)).toString()); }
        catch (Exception e) { throw new Problem("redirect"); }
        String h = to.getHost().toLowerCase(Locale.ROOT);
        if (!h.equals("huggingface.co") && !h.matches("(?:[a-z0-9-]+\\.)?aws\\.cdn\\.hf\\.co") &&
            !h.matches("cdn-lfs(?:-[a-z0-9-]+)?\\.(?:hf\\.co|huggingface\\.co)") &&
            !h.equals("cas-bridge.xethub.hf.co")) throw new Problem("redirect");
        return to;
    }
    public void run(String input, Install install) throws Exception {
        URI u = source(input);
        start = System.nanoTime();
        ScheduledFuture<?> watchdog=TIMER.schedule(this::expire,deadlineMs,TimeUnit.MILLISECONDS);
        try { transfer(u,install); } finally { watchdog.cancel(false); }
    }
    private void transfer(URI u, Install install) throws Exception {
        for (int n=0; n<=5; n++) {
            check();
            HttpURLConnection c = connect.open(u.toURL());
            synchronized(this) { active = c; }
            try {
                check();
                c.setInstanceFollowRedirects(false); c.setUseCaches(false);
                int left=(int)Math.max(1L,deadlineMs-TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-start));
                c.setConnectTimeout(Math.min(10000,left)); c.setReadTimeout(Math.min(12000,left));
                c.setRequestMethod("GET"); c.setRequestProperty("Accept-Encoding", "identity");
                int status = c.getResponseCode(); check();
                if (status==301 || status==302 || status==303 || status==307 || status==308) {
                    if (n==5) throw new Problem("redirect");
                    u=redirect(u, c.getHeaderField("Location")); continue;
                }
                if (status==401 || status==403) throw new Problem("private");
                if (status==404) throw new Problem("notFound");
                if (status!=200) throw new Problem("network");
                String encoding = c.getHeaderField("Content-Encoding");
                if (encoding != null && !"identity".equalsIgnoreCase(encoding)) throw new Problem("format");
                expected = c.getContentLengthLong();
                if (expected > limit || expected==0) throw new Problem("size");
                final InputStream in = c.getInputStream();
                try (FilterInputStream bounded = new FilterInputStream(in) {
                    @Override public int read(byte[] b,int off,int len) throws IOException {
                        check(); int count=super.read(b,off,len); check();
                        if (count < 0) {
                            if (received==0 || (expected>=0 && expected!=received)) throw new Problem("size");
                            phase="verifying";
                        } else {
                            received+=count;
                            if(received>limit || (expected>=0 && received>expected)) throw new Problem("size");
                        }
                        return count;
                    }
                    @Override public int read() throws IOException {
                        byte[] one=new byte[1]; return read(one,0,1)<0 ? -1 : one[0]&255;
                    }
                }) { install.accept(bounded); }
                return;
            } catch (IOException e) {
                check();
                if (e instanceof SocketTimeoutException) throw new Problem("timeout");
                throw e;
            } finally { synchronized(this) { active=null; } c.disconnect(); }
        }
        throw new Problem("redirect");
    }
    public static int compareVersions(String a,String b) {
        String[] x=a.split("\\."), y=b.split("\\.");
        for(int i=0;i<Math.max(x.length,y.length);i++) {
            int diff=Integer.compare(i<x.length?Integer.parseInt(x[i]):0,i<y.length?Integer.parseInt(y[i]):0);
            if(diff!=0) return diff;
        }
        return 0;
    }
}
