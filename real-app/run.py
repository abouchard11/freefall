import json, os, random, sys
sys.path.insert(0,'/tmp/ffspeed'); from trial import trial
O='/tmp/ffspeed/out'; out=O+'/trials.jsonl'; os.makedirs(O+'/clips-gmail-light',exist_ok=True); random.seed(3212)
plan=[(b,s,i) for s,bs,n in (('blink',('main','fix','new'),5),('blinkclock',('main','fix','new'),5),('corners',('new',),5),('besideclock',('new',),3)) for i in range(n) for b in bs]; random.shuffle(plan)
for b,s,i in plan:
    clip=f'{O}/clips-gmail-light/{b}-{s}-{i+1}.mp4'
    if os.path.exists(clip): os.remove(clip)
    r=trial(b,'drawn',s,clip=clip); r['model']='openai-gpt-61-terra'; r['n']=i+1
    print(b,s,i+1,'guard',r['guard'],r.get('why','')[-160:],'s',r.get('seconds'),'refused',r.get('refused'),r.get('ended'),r.get('cmds'),flush=True)
    if i<90: open(out,'a').write(json.dumps(r)+'\n')
open('/tmp/ffspeed/gmail.done','w').write('x')
