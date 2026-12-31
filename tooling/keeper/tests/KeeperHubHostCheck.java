package com.volkoweb.qdone.keeper;

import java.io.*;
import java.net.*;
import java.util.*;

/** Host checks on the real transport; HTTP is supplied in memory, never opened. */
public final class KeeperHubHostCheck {
    interface Checked { void run() throws Exception; }
    static int checks;
    static void yes(boolean value) { if(!value) throw new AssertionError(); checks++; }
    static void problem(String code, Checked action) throws Exception {
        try { action.run(); throw new AssertionError("Expected "+code); }
        catch (KeeperHub.Problem p) { yes(p.code.equals(code)); }
    }
    static class Reply extends HttpURLConnection {
        final byte[] body; final long len; final int status; final String next; boolean closed;
        Reply(int s,long l,String n,byte... bytes) throws Exception {super(new URL(KeeperHub.OFFICIAL));status=s;len=l;next=n;body=bytes;}
        public void connect(){} public void disconnect(){closed=true;} public boolean usingProxy(){return false;}
        public int getResponseCode(){return status;} public long getContentLengthLong(){return len;}
        public String getHeaderField(String key){return key.equals("Location")?next:null;}
        public InputStream getInputStream(){return new ByteArrayInputStream(body);}
    }
    static KeeperHub job(Reply... replies) {
        Queue<Reply> q=new ArrayDeque<>(Arrays.asList(replies)); return new KeeperHub(url->q.remove(), 5, 60000);
    }
    static void drain(InputStream in)throws Exception {byte[] b=new byte[3]; while(in.read(b)!=-1) {} }
    public static void main(String[] args) throws Exception {
        yes(KeeperHub.source(null).toString().equals(KeeperHub.OFFICIAL));
        yes(KeeperHub.source("https://huggingface.co/team/repo/blob/main/releases/m.qkeeper?download=true").toString().equals("https://huggingface.co/team/repo/resolve/main/releases/m.qkeeper"));
        for(String url:new String[]{"http://huggingface.co/a/b/resolve/main/c.qkeeper","https://u@huggingface.co/a/b/resolve/main/c.qkeeper","https://huggingface.co:443/a/b/resolve/main/c.qkeeper","https://not-huggingface.co/a/b/resolve/main/c.qkeeper","https://huggingface.co/a/b/resolve/main/c.qkeeper?token=x","https://huggingface.co/a/b/resolve/main/../c.qkeeper","https://huggingface.co/a/b/resolve/main/m%2fx.qkeeper", "https://huggingface.co/a/b/resolve/main/c.gguf","https://huggingface.co/a/b","file:///tmp/file.qkeeper","https://huggingface.co/a/b/resolve/main/c.qkeeper#frag"})
            problem("url",()->KeeperHub.source(url));
        URI initial=KeeperHub.source(null);
        for(String url:new String[]{"https://cas-bridge.xethub.hf.co/x?t=redacted","https://us.aws.cdn.hf.co/x","https://cdn-lfs.huggingface.co/x","/api/resolve-cache/models/a/b/x"}) yes(KeeperHub.redirect(initial,url)!=null);
        for(String url:new String[]{"https://huggingface.co.example.org/x","https://hf.space/x","http://huggingface.co/x","https://cdn.hf.co.evil.example/x","https://localhost/a","https://token@us.aws.cdn.hf.co/a","https://us.aws.cdn.hf.co:1443/a"}) problem("redirect",()->KeeperHub.redirect(initial,url));
        Reply red=new Reply(302,0,"https://us.aws.cdn.hf.co/signed"), good=new Reply(200,3,null,(byte)1,(byte)2,(byte)3);
        KeeperHub h=job(red,good);h.run(null,KeeperHubHostCheck::drain);yes(h.received==3&&h.expected==3&&h.phase.equals("verifying")&&red.closed&&good.closed);
        for(int s:new int[]{401,403,404,429,500}) problem(s==401||s==403?"private":s==404?"notFound":"network",()->job(new Reply(s,9,null)).run(null,KeeperHubHostCheck::drain));
        for(long n:new long[]{4,1,6,0}) problem("size",()->job(new Reply(200,n,null,(byte)1,(byte)2,(byte)3)).run(null,KeeperHubHostCheck::drain));
        problem("size",()->job(new Reply(200,-1,null,new byte[6])).run(null,KeeperHubHostCheck::drain));
        problem("size",()->job(new Reply(200,-1,null)).run(null,KeeperHubHostCheck::drain));
        KeeperHub chunked=job(new Reply(200,-1,null,(byte)1,(byte)2));chunked.run(null,KeeperHubHostCheck::drain);yes(chunked.received==2&&chunked.expected==-1);
        Reply loop=new Reply(302,0,KeeperHub.OFFICIAL); problem("redirect",()->job(loop,loop,loop,loop,loop,loop).run(null,KeeperHubHostCheck::drain));
        KeeperHub cancelled=job(good); cancelled.cancel(); problem("cancelled",()->cancelled.run(null,KeeperHubHostCheck::drain));
        KeeperHub mid=job(good); problem("cancelled",()->mid.run(null,in->{in.read();mid.cancel();drain(in);}));
        KeeperHub last=job(good); problem("cancelled",()->last.run(null,in->{drain(in);last.cancel();last.beginCommit();}));
        KeeperHub committed=job(good); committed.run(null,in->{drain(in);committed.beginCommit();yes(!committed.cancel());});
        yes(KeeperHub.compareVersions("0.21","0.9")>0&&KeeperHub.compareVersions("0.21","0.21.0")==0&&KeeperHub.compareVersions("2.0","10.0")<0);
        // A server can keep a header read alive below its idle timeout: a
        // hard watchdog must still disconnect it before accepting any bytes.
        java.util.concurrent.CountDownLatch cut=new java.util.concurrent.CountDownLatch(1);
        HttpURLConnection stuck=new Reply(200,1,null,(byte)1) {
            public int getResponseCode(){try{cut.await(2,java.util.concurrent.TimeUnit.SECONDS);}catch(InterruptedException e){Thread.currentThread().interrupt();}return 200;}
            public void disconnect(){cut.countDown();super.disconnect();}
        };
        long start=System.nanoTime(); KeeperHub stalled=new KeeperHub(url->stuck,5,80);
        problem("timeout",()->stalled.run(null,KeeperHubHostCheck::drain));
        yes(java.util.concurrent.TimeUnit.NANOSECONDS.toMillis(System.nanoTime()-start)<1700);
        System.out.println("KeeperHub: "+checks+" host checks passed");
    }
}
