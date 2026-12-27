package com.volkoweb.qdone.keeper;
import java.io.*;
/** Functional host harness, no device/private keys or models in repository. */
public final class SignedPackProbe {
    public static void main(String[] args)throws Exception{
        for(int i=1;i<args.length;i+=2){
            File root=new File(args[0],"staging-"+i);
            if(!root.mkdir())throw new IOException("Fresh directory required");
            String expected=args[i],detected=null;
            try(InputStream input=new FileInputStream(args[i+1])){
                detected=KeeperPack.unpack(input,root);
                if(!detected.equals(KeeperPack.verify(root)))throw new AssertionError("Reopen differs");
                try(KeeperSession session=new KeeperSession(root)){
                    if(!session.predict("В 14:00 купить хлеб","").containsKey("intent"))throw new AssertionError("Missing intent");
                }
            }catch(Exception e){if(!expected.equals("-"))throw e;detected=null;}
            finally{KeeperInstall.clear(root);}
            if(expected.equals("-")?detected!=null:!expected.equals(detected))throw new AssertionError(expected+" != "+detected+" for "+args[i+1]);
        }
        System.out.println("PASS "+((args.length-1)/2)+" trust/compatibility cases");
    }
}
