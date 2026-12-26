# One trial: python trial.py <main|fix> <named|drawn> <quiet|corners|beside> -> one JSON line
import json, os, re, subprocess as sp, sys, time
sys.path.insert(0,'/tmp/ffspeed/main/app/scripts'); R='/tmp/ffspeed'
os.environ['HOME']=open(R+'/home').read().strip(); os.environ['FREEFALL_PORT']='8791'
from brain_ctl import call
def trial(build, kind, scene, clip=None, limit=45, task='Click the green tile.'):
    hits=R+'/hits.log'; open(hits,'w').close(); clog=f'{R}/client.log'
    ps=[sp.Popen([R+'/Stage',scene,str(limit+25)])]; time.sleep(.5)
    ps.append(sp.Popen([R+'/ButtonPad',kind,hits,str(limit+24)])); time.sleep(.9)
    env=dict(os.environ, FF_TEST_DISPLAY='1')
    ps.append(sp.Popen([f'{R}/{build}/app/.build/release/freefall-client','connect','--brain','ws://127.0.0.1:8791','--mode','background','--target-app','ButtonPad','--capture','screen','--full-display','--overlay','--once',str(limit+20)],stdout=open(clog,'w'),stderr=sp.STDOUT,env=env))
    r={'build':build,'kind':kind,'scene':scene}
    if clip:
        rl=open(R+'/rec.log','w'); ps.append(sp.Popen([R+'/Rec',clip],stdout=rl)); r['clip']=os.path.basename(clip)
    try:
        time.sleep(3.2)
        g=sp.run([R+'/main/.venv/bin/python',R+'/guard.py',scene],capture_output=True,text=True); r['guard']=g.returncode
        if g.returncode: r['why']=(g.stdout+g.stderr)[-300:]; return r
        mark=len(open(clog).read()); t0=time.time(); r['t0']=round(t0,3); out=call('run_task',text=task); r['task']=str(out)[:80] if 'error' in out else 'ok'
        while time.time()-t0<limit:
            m=re.search(r'^([\d.]+) hit Green',open(hits).read(),re.M)
            if m: r['seconds']=round(float(m.group(1))-t0,2); break
            now=open(clog).read()[mark:]
            if re.search(r'error \w+: ',now) or re.search(r'task \d+ (done|stopped|failed)',now):
                time.sleep(.25)
                if 'hit Green' in open(hits).read(): continue
                e=re.search(r'error (\w+): (.*)',now); r['gave_up']=round(time.time()-t0-.25,2); r['ended']=(e.group(0)[:160] if e else 'task ended without the click'); break
            time.sleep(.05)
        time.sleep(1.6 if clip else .3); log=open(clog).read()[mark:]
        th=re.search(r'\[ *([\d.]+)\] label Thinking',log); z=float(th.group(1)) if th else 0
        r['events']=[[round(float(a)-z,2),'refused' if 'stale_target' in c else ('sent' if b=='ok' else 'failed'),re.sub(r'  via=.*','',c)] for a,b,c in re.findall(r'\[ *([\d.]+)\] cmd \S+ (ok|FAIL) (.*)',log)]
        r['log']=log[-2500:]
        r['refused']=len(re.findall(r' FAIL .*error=stale_target',log)); r['other_fail']=re.findall(r' FAIL (.*?)  via=\S+ error=(\S+)',log)[:3] if 'FAIL' in log else []
        r['cmds']=[c for c in re.findall(r'cmd \S+ (?:ok|FAIL) (.*?)  via=',log)][:6]; r['wrong']=len(re.findall(r'hit (?!Green)',open(hits).read()))
        return r
    finally:
        if clip:
            ps[-1].terminate(); ps[-1].wait(); m=re.search(r'start ([\d.]+)',open(R+'/rec.log').read()); r['rec0']=float(m.group(1)) if m else None
        for p in reversed(ps): p.terminate()
        for p in ps: p.wait()
        time.sleep(.6)
if __name__=='__main__': print(json.dumps(trial(*sys.argv[1:4], clip=sys.argv[4] if len(sys.argv)>4 else None)))
