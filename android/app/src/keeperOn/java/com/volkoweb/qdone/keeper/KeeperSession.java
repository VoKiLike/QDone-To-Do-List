package com.volkoweb.qdone.keeper;

import ai.onnxruntime.*;
import org.json.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/** Single-thread confined. Only utterance slots/intent leave this boundary. Authorization logits are never commands. */
public final class KeeperSession implements AutoCloseable {
    private final OrtEnvironment env;
    private final OrtSession ort;
    private final KeeperTokens tokenizer;
    private final String[] tags, intents, decisions, authLabels;
    private final JSONObject decisionThresholds, authThresholds;
    private final float[][] transition, within;
    static String read(File f) throws IOException {
        try(InputStream in=new FileInputStream(f); ByteArrayOutputStream out=new ByteArrayOutputStream()){
            byte[] buf=new byte[8192];int n;while((n=in.read(buf))!=-1) out.write(buf,0,n);
            return new String(out.toByteArray(),StandardCharsets.UTF_8);
        }
    }
    static String[] strings(JSONArray a)throws JSONException{String[] r=new String[a.length()];for(int i=0;i<r.length;i++)r[i]=a.getString(i);return r;}
    public KeeperSession(File root)throws Exception{
        JSONObject c=new JSONObject(read(new File(root,"contract.json")));
        JSONObject v=new JSONObject(read(new File(root,"tokenizer.json"))).getJSONObject("model").getJSONObject("vocab");
        Map<String,Integer> m=new HashMap<>(40000);Iterator<String> it=v.keys();while(it.hasNext()){String k=it.next();m.put(k,v.getInt(k));}
        tokenizer=new KeeperTokens(m);
        tags=strings(c.getJSONArray("bio_tags"));intents=strings(c.getJSONArray("intents"));JSONArray prior=c.getJSONArray("tag_transition_prior");
        decisions=strings(c.getJSONArray("decisions"));authLabels=strings(c.getJSONArray("authorization_labels"));
        decisionThresholds=c.getJSONObject("decision_thresholds");authThresholds=c.getJSONObject("authorization_thresholds");
        int n=tags.length;transition=new float[n][n];within=new float[n][n];
        for(int a=0;a<n;a++)for(int b=0;b<n;b++){
            String prev=tags[a],next=tags[b];
            boolean same=a>0&&b>0&&prev.substring(2).equals(next.substring(2));
            transition[a][b]=(b==0||next.startsWith("B-")||same?0:-10000)+0.5f*(float)prior.getJSONArray(a).getDouble(b);
            within[a][b]=((a==0&&b==0)||(same&&next.startsWith("I-")))?0:-10000;
        }
        env=OrtEnvironment.getEnvironment();
        try(OrtSession.SessionOptions o=new OrtSession.SessionOptions()){
            o.setInterOpNumThreads(1);o.setIntraOpNumThreads(2);
            ort=env.createSession(new File(root,"model.int8.onnx").getAbsolutePath(),o);
        }
    }
    @Override public void close()throws OrtException{ort.close();}
    public Map<String,Object> predict(String text,String context)throws Exception{
        List<KeeperTokens.Piece> p=tokenizer.pair(text,context);int n=p.size();
        long[][] ids=new long[1][n],mask=new long[1][n],types=new long[1][n];
        for(int i=0;i<n;i++){ids[0][i]=p.get(i).id;mask[0][i]=1;types[0][i]=p.get(i).type;}
        try(OnnxTensor id=OnnxTensor.createTensor(env,ids);OnnxTensor at=OnnxTensor.createTensor(env,mask);
            OnnxTensor tt=OnnxTensor.createTensor(env,types)){
            Map<String,OnnxTensor> in=new HashMap<>();in.put("input_ids",id);in.put("attention_mask",at);in.put("token_type_ids",tt);
            Set<String> outputs=new HashSet<>(Arrays.asList("intent_logits","slot_logits","decision_logits","authorization_logits"));
            try(OrtSession.Result r=ort.run(in,outputs)){
                float[] intent=((float[][])r.get("intent_logits").get().getValue())[0];
                float[][] logits=((float[][][])r.get("slot_logits").get().getValue())[0];
                String name=intents[argmax(intent)];List<Map<String,Object>> spans=new ArrayList<>();
                if(name.equals("CREATE")||name.equals("UPDATE")){
                    int[] tagsHere=decode(p,logits);
                    for(int i=0;i<n;){
                        if(tagsHere[i]==0){i++;continue;}
                        String label=tags[tagsHere[i]].substring(2);int j=i+1;
                        while(j<n&&tags[tagsHere[j]].equals("I-"+label))j++;
                        Map<String,Object> s=new HashMap<>();int a=p.get(i).lo,b=p.get(j-1).hi;
                        s.put("label",label);s.put("start",a);s.put("end",b);s.put("text",text.substring(a,b));spans.add(s);i=j;
                    }
                }
                Map<String,Object> result=new HashMap<>();result.put("intent",name);result.put("spans",spans);
                float[] dl=((float[][])r.get("decision_logits").get().getValue())[0], al=((float[][])r.get("authorization_logits").get().getValue())[0];
                int di=argmax(dl),ai=argmax(al);String decision=decisions[di],auth=authLabels[ai];
                boolean has=context.toLowerCase(Locale.ROOT).matches("(?s)^черновик(?: задачи)?\\s*:.*");
                boolean eligible=decision.equals("CANCEL") ? has : !decision.equals("APPROVE") ||
                    (has && context.toLowerCase(Locale.ROOT).matches("(?s).*[.;]\\s*ожидается подтверждение[.!]?\\s*$"));
                if(!eligible||prob(dl,di)<decisionThresholds.getDouble(decision)) decision="HOLD";
                if(!auth.equals("NONE")&&(!auth.equals(decision)||prob(al,ai)<authThresholds.getDouble(auth)))auth="NONE";
                result.put("decision",decision);result.put("authorization",auth);return result;
            }
        }
    }
    static double prob(float[] x,int best){double total=0;for(float v:x)total+=Math.exp(v-x[best]);return 1.0/total;}
    static int argmax(float[] v){int ix=0;for(int i=1;i<v.length;i++)if(v[i]>v[ix])ix=i;return ix;}
    private int[] decode(List<KeeperTokens.Piece> p,float[][] logits){
        int n=tags.length;ArrayList<Integer> pos=new ArrayList<>();
        for(int i=0;i<p.size();i++)if(p.get(i).type==0&&p.get(i).hi>p.get(i).lo)pos.add(i);
        int[] res=new int[p.size()];if(pos.isEmpty())return res;
        float[] dp=new float[n];int[][] back=new int[pos.size()][n];
        for(int k=0;k<n;k++)dp[k]=logits[pos.get(0)][k]+transition[0][k];
        for(int j=1;j<pos.size();j++){
            int t=pos.get(j),prev=pos.get(j-1);float[][] mat=p.get(t).word==p.get(prev).word?within:transition;
            float[] next=new float[n];
            for(int k=0;k<n;k++){int best=0;float mx=dp[0]+mat[0][k];for(int a=1;a<n;a++){float val=dp[a]+mat[a][k];if(val>mx){mx=val;best=a;}}back[j][k]=best;next[k]=mx+logits[t][k];}
            dp=next;
        }
        int k=argmax(dp);for(int j=pos.size()-1;j>=0;j--){res[pos.get(j)]=k;k=back[j][k];}return res;
    }
}
