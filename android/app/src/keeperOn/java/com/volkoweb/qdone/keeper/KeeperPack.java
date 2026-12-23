package com.volkoweb.qdone.keeper;

import java.io.*;
import java.util.*;
import java.util.zip.*;
import java.security.*;

/** Fixed manifest. Reject unknown entries, duplicates, partial data and untrusted model revisions. */
public final class KeeperPack {
    private static final String[] NAMES={"model.int8.onnx","tokenizer.json","contract.json","BASE_MODEL_CARD.md"};
    private static final int[] SIZES={13671534,468145,14594,2451};
    private static final String[] HASHES={
        "264c2dc56cd1d9c897fc238cdc55715986789277754272990eb7e25a96f84b32",
        "b177f8e2180f8c6e966217bafa371a76523c1d079a1a83e089ffcb2296845231",
        "7b87382a729b9210604a56ce09da36140f6f437913386bc69f3d861e4dd691d3",
        "7d9f9442e41d06708dfa56bd194bfc7b57b18cf5b93094ee0f2cbcb21df8b1d2"};
    private KeeperPack(){}
    private static String hex(byte[] data){
        StringBuilder s=new StringBuilder();for(byte b:data)s.append(String.format(Locale.ROOT,"%02x",b&255));return s.toString();
    }
    private static void transfer(InputStream in,OutputStream out,int index)throws Exception{
        MessageDigest hash=MessageDigest.getInstance("SHA-256");int count=0;byte[] buf=new byte[16384];int n;
        while((n=in.read(buf))!=-1){count+=n;if(count>SIZES[index])throw new IOException("Wrong file length");
            hash.update(buf,0,n);if(out!=null)out.write(buf,0,n);}
        if(count!=SIZES[index]||!hex(hash.digest()).equals(HASHES[index]))throw new IOException("Wrong file revision");
    }
    public static void verify(File dir)throws Exception{
        for(int i=0;i<NAMES.length;i++)try(InputStream in=new FileInputStream(new File(dir,NAMES[i]))){transfer(in,null,i);}
    }
    /** The caller owns a fresh staging directory and only promotes after an actual CPU smoke run. */
    public static void unpack(InputStream source,File staging)throws Exception{
        boolean[] seen=new boolean[NAMES.length];int count=0;
        try(ZipInputStream zip=new ZipInputStream(new BufferedInputStream(source))){
            for(ZipEntry e;(e=zip.getNextEntry())!=null;){
                int i=Arrays.asList(NAMES).indexOf(e.getName());if(i<0||seen[i]||e.isDirectory())throw new IOException("Unexpected entry");
                try(FileOutputStream out=new FileOutputStream(new File(staging,NAMES[i]))){transfer(zip,out,i);out.getFD().sync();}
                seen[i]=true;count++;zip.closeEntry();
            }
        }
        if(count!=NAMES.length)throw new IOException("Incomplete model pack");
    }
}
