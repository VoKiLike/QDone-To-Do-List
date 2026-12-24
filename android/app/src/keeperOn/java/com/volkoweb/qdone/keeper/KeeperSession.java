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
    static void same(String[] got,String expected)throws IOException{
        if(!Arrays.equals(got,expected.split(" ")))throw new KeeperPack.Incompatible("Model label or layout is incompatible");
    }
    static void probabilities(JSONObject thresholds,String[] labels)throws Exception{
        if(thresholds.length()!=labels.length)throw new IOException("Bad threshold map");
        for(String key:labels){
            double x=thresholds.getDouble(key);if(!(x>=0.0&&x<=1.0))throw new IOException("Invalid decision threshold");
        }
    }
    static void tensor(NodeInfo node,OnnxJavaType type,long... shape)throws IOException{
        if(node==null||!(node.getInfo() instanceof TensorInfo))throw new KeeperPack.Incompatible("Expected tensor");
        TensorInfo t=(TensorInfo)node.getInfo();long[] actual=t.getShape();
        if(t.type!=type||actual.length!=shape.length)throw new KeeperPack.Incompatible("Incompatible tensor layout");
        for(int i=0;i<shape.length;i++){
            // -1: variable sequence length required. Batch can be one or dynamic.
            if(i==0){if(actual[i]!=1&&actual[i]!=-1)throw new KeeperPack.Incompatible("Unsupported batch");}
            else if(actual[i]!=shape[i])throw new KeeperPack.Incompatible("Incompatible tensor dimensions");
        }
    }
    static void graph(OrtSession session)throws Exception{
        Map<String,NodeInfo> ins=session.getInputInfo(),outs=session.getOutputInfo();
        if(ins.size()!=3||outs.size()!=4)throw new KeeperPack.Incompatible("Incompatible graph endpoints");
        for(String k:new String[]{"input_ids","attention_mask","token_type_ids"})tensor(ins.get(k),OnnxJavaType.INT64,1,-1);
        tensor(outs.get("intent_logits"),OnnxJavaType.FLOAT,1,8);
        tensor(outs.get("slot_logits"),OnnxJavaType.FLOAT,1,-1,23);
        tensor(outs.get("decision_logits"),OnnxJavaType.FLOAT,1,6);
        tensor(outs.get("authorization_logits"),OnnxJavaType.FLOAT,1,3);
    }
    public KeeperSession(File root)throws Exception{
        JSONObject c=new JSONObject(read(new File(root,"contract.json")));
        JSONObject v=new JSONObject(read(new File(root,"tokenizer.json"))).getJSONObject("model").getJSONObject("vocab");
        Map<String,Integer> m=new HashMap<>(40000);Iterator<String> it=v.keys();while(it.hasNext()){String k=it.next();m.put(k,v.getInt(k));}
        tokenizer=new KeeperTokens(m);
        tags=strings(c.getJSONArray("bio_tags"));intents=strings(c.getJSONArray("intents"));JSONArray prior=c.getJSONArray("tag_transition_prior");
        decisions=strings(c.getJSONArray("decisions"));authLabels=strings(c.getJSONArray("authorization_labels"));
        decisionThresholds=c.getJSONObject("decision_thresholds");authThresholds=c.getJSONObject("authorization_thresholds");
        same(intents,"CREATE UPDATE CONFIRM CANCEL OTHER IDENTITY HELP GREETING");
        same(decisions,"CREATE CORRECT APPROVE CANCEL HOLD OTHER");same(authLabels,"APPROVE CANCEL NONE");
        same(tags,"O B-TITLE I-TITLE B-DATE I-DATE B-TIME I-TIME B-SUBTASK I-SUBTASK B-REMINDER I-REMINDER B-PRIORITY I-PRIORITY B-REPEAT I-REPEAT B-CATEGORY I-CATEGORY B-OLD_DATE I-OLD_DATE B-OLD_TIME I-OLD_TIME B-REMOVE_SUBTASK I-REMOVE_SUBTASK");
        same(strings(c.getJSONArray("inputs")),"input_ids attention_mask token_type_ids");
        same(strings(c.getJSONArray("outputs")),"intent_logits slot_logits decision_logits authorization_logits");
        if(c.getInt("max_length")!=128||!c.getBoolean("authorization_requires_decision_agreement")||
           !c.getString("offsets").equals("Unicode code points, half-open; first sequence only")||
           !c.getString("decoder").equals("bio-wordpiece-prior-half")||prior.length()!=tags.length)throw new KeeperPack.Incompatible("Unsupported NLU contract");
        probabilities(decisionThresholds,decisions);probabilities(authThresholds,authLabels);
        for(int a=0;a<tags.length;a++)if(prior.getJSONArray(a).length()!=tags.length)throw new IOException("Invalid tag prior");
        int n=tags.length;transition=new float[n][n];within=new float[n][n];
        for(int a=0;a<n;a++)for(int b=0;b<n;b++){
            String prev=tags[a],next=tags[b];
            boolean same=a>0&&b>0&&prev.substring(2).equals(next.substring(2));
            float prob=(float)prior.getJSONArray(a).getDouble(b);if(Float.isNaN(prob)||Float.isInfinite(prob))throw new IOException("Invalid tag prior");
            transition[a][b]=(b==0||next.startsWith("B-")||same?0:-10000)+0.5f*prob;
            within[a][b]=((a==0&&b==0)||(same&&next.startsWith("I-")))?0:-10000;
        }
        env=OrtEnvironment.getEnvironment();
        try(OrtSession.SessionOptions o=new OrtSession.SessionOptions();
            FileInputStream model=new FileInputStream(new File(root,"model.int8.onnx"))){
            o.setInterOpNumThreads(1);o.setIntraOpNumThreads(2);
            // No model-directory path is supplied to ORT: a pack cannot depend on external tensor files.
            java.nio.channels.FileChannel f=model.getChannel();
            OrtSession candidate=env.createSession(f.map(java.nio.channels.FileChannel.MapMode.READ_ONLY,0,f.size()),o);
            try{graph(candidate);}catch(Exception|Error e){candidate.close();throw e;}
            ort=candidate;
        }
    }
    @Override public void close()throws OrtException{ort.close();}
    static void finite(float[] values,int size)throws IOException{
        if(values.length!=size)throw new IOException("Unexpected model output width");
        for(float x:values)if(Float.isNaN(x)||Float.isInfinite(x))throw new IOException("Non-finite model output");
    }
    static float[] row(Object values,int size)throws IOException{
        if(!(values instanceof float[][])||((float[][])values).length!=1)throw new IOException("Unexpected output batch");
        float[] r=((float[][])values)[0];finite(r,size);return r;
    }
    public Map<String,Object> predict(String text,String context)throws Exception{
        List<KeeperTokens.Piece> p=tokenizer.pair(text,context);int n=p.size();
        long[][] ids=new long[1][n],mask=new long[1][n],types=new long[1][n];
        for(int i=0;i<n;i++){ids[0][i]=p.get(i).id;mask[0][i]=1;types[0][i]=p.get(i).type;}
        try(OnnxTensor id=OnnxTensor.createTensor(env,ids);OnnxTensor at=OnnxTensor.createTensor(env,mask);
            OnnxTensor tt=OnnxTensor.createTensor(env,types)){
            Map<String,OnnxTensor> in=new HashMap<>();in.put("input_ids",id);in.put("attention_mask",at);in.put("token_type_ids",tt);
            Set<String> outputs=new HashSet<>(Arrays.asList("intent_logits","slot_logits","decision_logits","authorization_logits"));
            try(OrtSession.Result r=ort.run(in,outputs)){
                float[] intent=row(r.get("intent_logits").get().getValue(),intents.length);
                float[] dl=row(r.get("decision_logits").get().getValue(),decisions.length);
                float[] al=row(r.get("authorization_logits").get().getValue(),authLabels.length);
                Object slots=r.get("slot_logits").get().getValue();
                if(!(slots instanceof float[][][])||((float[][][])slots).length!=1)throw new IOException("Unexpected slot batch");
                float[][] logits=((float[][][])slots)[0];
                if(logits.length!=n)throw new IOException("Unexpected slot sequence");
                for(float[] scores:logits)finite(scores,tags.length);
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
