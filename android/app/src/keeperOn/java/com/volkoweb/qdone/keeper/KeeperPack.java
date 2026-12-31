package com.volkoweb.qdone.keeper;

import java.io.*;
import java.util.*;
import java.util.zip.*;
import java.security.*;

/** Legacy pins or authentic QBiX model envelope. Both paths are entirely offline. */
public final class KeeperPack {
    private static final String[] NAMES={"model.int8.onnx","tokenizer.json","contract.json","BASE_MODEL_CARD.md"};
    private static final String[] VERSIONS={"0.9","0.11"};
    private static final int[][] SIZES={
        {13671534,468145,14594,2451},
        {14025645,468145,14657,2451}};
    private static final String[][] HASHES={
        {"264c2dc56cd1d9c897fc238cdc55715986789277754272990eb7e25a96f84b32",
         "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231",
         "7b87382a729b9210604a56ce09da36140f6f437913386bc69f3d861e4dd691d3",
         "7d9f9442e41d06708dfa56bd194bfc7b57b18cf5b93094ee0f2cbcb21df8b1d2"},
        {"0f92bd56dbcf5c64eaaa81a2043b816b135e34e1ece8612b2f5f0cce75862151",
         "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231",
         "7832cc98e57ac3b05c5f4c83e8e6117862713d673760c5ad3de7379fa226d41e",
         "7d9f9442e41d06708dfa56bd194bfc7b57b18cf5b93094ee0f2cbcb21df8b1d2"}};
    private KeeperPack(){}
    private static final int ALL=(1<<VERSIONS.length)-1;
    private static String hex(byte[] data){
        StringBuilder s=new StringBuilder();for(byte b:data)s.append(String.format(Locale.ROOT,"%02x",b&255));return s.toString();
    }
    private static int transfer(InputStream in,OutputStream out,int index,int candidates)throws Exception{
        int max=0;for(int i=0;i<VERSIONS.length;i++)if((candidates&(1<<i))!=0)max=Math.max(max,SIZES[i][index]);
        MessageDigest hash=MessageDigest.getInstance("SHA-256");int count=0;byte[] buf=new byte[16384];int n;
        while((n=in.read(buf))!=-1){count+=n;if(count>max)throw new IOException("Wrong file length");hash.update(buf,0,n);if(out!=null)out.write(buf,0,n);}
        String digest=hex(hash.digest());int matched=0;
        for(int i=0;i<VERSIONS.length;i++)if((candidates&(1<<i))!=0&&count==SIZES[i][index]&&digest.equals(HASHES[i][index]))matched|=1<<i;
        if(matched==0)throw new IOException("Wrong file revision");return matched;
    }
    private static String version(int candidates)throws IOException{
        if(Integer.bitCount(candidates)!=1)throw new IOException("Unknown model revision");
        return VERSIONS[Integer.numberOfTrailingZeros(candidates)];
    }
    private static final String MANIFEST="manifest.txt", SIG="manifest.sig";
    private static final int[] CAPS={32<<20,1<<20,128<<10,128<<10};
    private static final String KEY="3059301306072a8648ce3d020106082a8648ce3d030107034200046205a7b17d1bd9afa50420cba33c4d7fc433a0cb2d9f76daddecaf7f015f142cd5102e2c2ad7e9893b31e0545cb29753842dd300ee7af56ebbc2055b0780520b";
    public static final class Incompatible extends IOException {
        public Incompatible(String message){super(message);}
    }
    static final class Release {
        String version;
        final int[] sizes=new int[NAMES.length];
        final String[] hashes=new String[NAMES.length];
    }
    private static byte[] readLimit(InputStream in,int max)throws IOException{
        ByteArrayOutputStream data=new ByteArrayOutputStream();byte[] buf=new byte[512];int n;
        while((n=in.read(buf))!=-1){if(data.size()+n>max)throw new IOException("Oversized metadata");data.write(buf,0,n);}
        return data.toByteArray();
    }
    private static byte[] fileLimit(File f,int max)throws IOException{
        try(InputStream in=new FileInputStream(f)){return readLimit(in,max);}
    }
    private static void write(File f,byte[] data)throws IOException{
        try(FileOutputStream out=new FileOutputStream(f)){out.write(data);out.getFD().sync();}
    }
    private static Release authenticated(byte[] raw,byte[] sig)throws Exception{
        byte[] der=new byte[KEY.length()/2];
        for(int i=0;i<der.length;i++)der[i]=(byte)Integer.parseInt(KEY.substring(2*i,2*i+2),16);
        PublicKey key=KeyFactory.getInstance("EC").generatePublic(new java.security.spec.X509EncodedKeySpec(der));
        Signature v=Signature.getInstance("SHA256withECDSA");
        v.initVerify(key);v.update(raw);
        try{if(!v.verify(sig))throw new IOException("Unknown publisher or changed manifest");}
        catch(SignatureException e){throw new IOException("Invalid signature",e);}
        String[] lines=new String(raw,java.nio.charset.StandardCharsets.US_ASCII).split("\n",-1);
        if(lines.length!=8||!lines[7].isEmpty()||!lines[0].equals("QKEEPER-SIGNED-1")||!lines[1].equals("keeper-nlu-v1"))
            throw new Incompatible("Unsupported KEEPER model contract");
        if(!lines[2].matches("(0|[1-9][0-9]{0,3})(\\.(0|[1-9][0-9]{0,3})){1,2}"))throw new IOException("Invalid model version");
        Release r=new Release();r.version=lines[2];
        for(int i=0;i<NAMES.length;i++){
            String[] part=lines[3+i].split(" ",-1);
            if(part.length!=3||!part[0].equals(NAMES[i])||!part[1].matches("[1-9][0-9]{0,7}")||!part[2].matches("[0-9a-f]{64}"))
                throw new IOException("Invalid payload declaration");
            r.sizes[i]=Integer.parseInt(part[1]);r.hashes[i]=part[2];if(r.sizes[i]>CAPS[i])throw new IOException("Payload cap exceeded");
        }
        // The native wordpiece implementation is part of ABI v1, not a configurable tokenizer runtime.
        if(!r.hashes[1].equals(HASHES[0][1]))throw new Incompatible("Unsupported tokenizer");
        return r;
    }
    private static void signedTransfer(InputStream in,OutputStream out,int i,Release r)throws Exception{
        MessageDigest h=MessageDigest.getInstance("SHA-256");int count=0,n;byte[] b=new byte[16384];
        while((n=in.read(b))!=-1){count+=n;if(count>r.sizes[i])throw new IOException("Payload exceeds signed length");h.update(b,0,n);if(out!=null)out.write(b,0,n);}
        if(count!=r.sizes[i]||!hex(h.digest()).equals(r.hashes[i]))throw new IOException("Incorrect signed payload");
    }
    public static String verify(File dir)throws Exception{
        String[] files=dir.list();if(files==null)throw new IOException("Missing model");
        Set<String> names=new HashSet<>(Arrays.asList(NAMES));Release release=null;
        if(Arrays.asList(files).contains(MANIFEST)){
            names.add(MANIFEST);names.add(SIG);
            release=authenticated(fileLimit(new File(dir,MANIFEST),2048),fileLimit(new File(dir,SIG),72));
        }
        if(files.length!=names.size()||!names.equals(new HashSet<>(Arrays.asList(files))))throw new IOException("Unexpected installation contents");
        int matched=ALL;
        for(int i=0;i<NAMES.length;i++)try(InputStream in=new FileInputStream(new File(dir,NAMES[i]))){
            if(release!=null)signedTransfer(in,null,i,release);else matched=transfer(in,null,i,matched);
        }
        return release==null?version(matched):release.version;
    }
    /** The caller owns a fresh staging directory and only promotes after an actual CPU smoke run. */
    public static String unpack(InputStream source,File staging)throws Exception{
        return unpack(source,staging,false);
    }
    /** Remote packages must authenticate the manifest before any payload extraction. */
    public static String unpackSigned(InputStream source,File staging)throws Exception{
        return unpack(source,staging,true);
    }
    private static String unpack(InputStream source,File staging,boolean signedOnly)throws Exception{
        if(staging.list()==null||staging.list().length!=0)throw new IOException("Expected empty staging directory");
        boolean[] seen=new boolean[NAMES.length];int count=0,matched=ALL;Release release=null;
        // Bound raw document length too, including compressed input and central directory.
        File archive=File.createTempFile("keeper-import-", ".tmp",staging);
        try{
            try(FileOutputStream copy=new FileOutputStream(archive)){
                int total=0,n;byte[] b=new byte[16384];while((n=source.read(b))!=-1){total+=n;if(total>(35<<20))throw new IOException("Archive exceeds limit");copy.write(b,0,n);}
            }
            // Stream local entries first: reject duplicates and unbounded expansion before indexing a directory.
            try(ZipInputStream zip=new ZipInputStream(new BufferedInputStream(new FileInputStream(archive)))){
                ZipEntry e=zip.getNextEntry();
                if(signedOnly && (e==null || !MANIFEST.equals(e.getName())))
                    throw new IOException("Downloaded pack must be signed");
                if(e!=null&&MANIFEST.equals(e.getName())){
                    byte[] raw=readLimit(zip,2048);zip.closeEntry();e=zip.getNextEntry();
                    if(e==null||!SIG.equals(e.getName()))throw new IOException("Missing model signature");
                    byte[] sig=readLimit(zip,72);zip.closeEntry();release=authenticated(raw,sig);
                    write(new File(staging,MANIFEST),raw);write(new File(staging,SIG),sig);e=zip.getNextEntry();
                }
                for(;e!=null;e=zip.getNextEntry()){
                    int i=Arrays.asList(NAMES).indexOf(e.getName());if(i<0||seen[i]||e.isDirectory())throw new IOException("Unexpected entry");
                    try(FileOutputStream out=new FileOutputStream(new File(staging,NAMES[i]))){
                        if(release!=null)signedTransfer(zip,out,i,release);else matched=transfer(zip,out,i,matched);out.getFD().sync();
                    }
                    seen[i]=true;count++;zip.closeEntry();
                }
            }
            if(count!=NAMES.length)throw new IOException("Incomplete model pack");
            // Only ordinary ZIP32 entries are part of the transfer protocol; check the bounded trailer before opening the index.
            try(RandomAccessFile f=new RandomAccessFile(archive,"r")){
                if(f.length()<22)throw new IOException("Incomplete archive");f.seek(f.length()-22);
                if(f.readInt()!=0x504b0506||f.readInt()!=0)throw new IOException("Unsupported ZIP trailer");
                int a=(Short.reverseBytes(f.readShort()) & 65535),b=(Short.reverseBytes(f.readShort()) & 65535);
                long sz=Integer.reverseBytes(f.readInt()) & 0xffffffffL, off=Integer.reverseBytes(f.readInt()) & 0xffffffffL;
                if(a!=count+(release==null?0:2)||a!=b||sz>16384||sz+off+22!=f.length()||f.readShort()!=0)throw new IOException("Invalid archive index");
            }
            try(ZipFile zip=new ZipFile(archive)){
                Set<String> names=new HashSet<>(Arrays.asList(NAMES));if(release!=null){names.add(MANIFEST);names.add(SIG);}
                Enumeration<? extends ZipEntry> it=zip.entries();
                while(it.hasMoreElements())if(!names.remove(it.nextElement().getName()))throw new IOException("Unexpected index entry");
                if(!names.isEmpty())throw new IOException("Incomplete index");
            }
            return release==null?version(matched):release.version;
        }finally{if(!archive.delete()&&archive.exists())throw new IOException("Temporary import cleanup failed");}
    }
}
