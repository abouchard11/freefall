import base64, io, json, sys, os
sys.path.insert(0, '/tmp/ffspeed/main/app/scripts')
from brain_ctl import call
from PIL import Image
kind = sys.argv[1]
v = call('observe')['value']; im = Image.open(io.BytesIO(base64.b64decode(v['jpeg']))).convert('RGB')
W, H = im.size; sx = W / 1352; px = im.load()
ref = px[int(700*sx), int(60*sx)]
allowed = [(1352/2-150-45, 878/2-135-70, 1352/2+270+45, 878/2+130+55), (1315,0,1352,28)]  # ButtonPad with title bar, top-left points
if kind in ('corners','light'): allowed += [(4,4,256,76),(1096,802,1348,874)]
if kind.startswith('beside'): allowed += [(4,162,346,734)]
if kind == 'blinkclock': allowed += [(1096,802,1348,874)]
if kind == 'besideclock': allowed += [(1096,34,1348,96)]
bad = 0; tot = 0; box = None
for y in range(0, H, 2):
    for x in range(0, W, 2):
        X, Y = x/sx, y/sx
        if any(a<=X<=c and b<=Y<=d for a,b,c,d in allowed): continue
        tot += 1; p = px[x, y]
        if max(abs(p[i]-ref[i]) for i in range(3)) > 14:
            bad += 1; box = (min(box[0],X),min(box[1],Y),max(box[2],X),max(box[3],Y)) if box else (X,Y,X,Y)
print(json.dumps({'frame':[W,H],'backdrop':ref,'outside_pixels':tot,'unexpected':bad,'where':box and [round(b) for b in box]}))
sys.exit(1 if bad else 0)
