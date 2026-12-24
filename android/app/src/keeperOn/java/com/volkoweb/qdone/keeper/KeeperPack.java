package com.volkoweb.qdone.keeper;

import java.io.*;
import java.util.*;
import java.util.zip.*;
import java.security.*;

/** Fixed complete-set manifests. No mixed releases or untrusted version metadata. */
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
    /** Returns the uniquely verified version, never a value taken at face value from a file. */
    public static String verify(File dir)throws Exception{
        String[] files=dir.list();
        if(files==null||files.length!=NAMES.length||!new HashSet<>(Arrays.asList(files)).equals(new HashSet<>(Arrays.asList(NAMES))))throw new IOException("Unexpected installation contents");
        int matched=ALL;
        for(int i=0;i<NAMES.length;i++)try(InputStream in=new FileInputStream(new File(dir,NAMES[i]))){matched=transfer(in,null,i,matched);}
        return version(matched);
    }
    /** The caller owns a fresh staging directory and only promotes after an actual CPU smoke run. */
    public static String unpack(InputStream source,File staging)throws Exception{
        boolean[] seen=new boolean[NAMES.length];int count=0,matched=ALL;
        try(ZipInputStream zip=new ZipInputStream(new BufferedInputStream(source))){
            for(ZipEntry e;(e=zip.getNextEntry())!=null;){
                int i=Arrays.asList(NAMES).indexOf(e.getName());if(i<0||seen[i]||e.isDirectory())throw new IOException("Unexpected entry");
                try(FileOutputStream out=new FileOutputStream(new File(staging,NAMES[i]))){matched=transfer(zip,out,i,matched);out.getFD().sync();}
                seen[i]=true;count++;zip.closeEntry();
            }
        }
        if(count!=NAMES.length)throw new IOException("Incomplete model pack");
        return version(matched);
    }
}
