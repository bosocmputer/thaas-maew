import sys,time; O=sys.argv[1]
from render import *
T=[('sit',{},24,8,16),('sit',dict(eye_open=.05),24,8,16),('curl',{},7,8,20),('sit',dict(geo='kitten'),12,4,30),('sit',dict(geo='kitten',eye_open=.05),12,4,30),('stand',dict(air=((5,3),(-7,3)),crouch=-3,tailup=.4,yaw=-30,pitch=6),24,0,52)]
W=Image.new('RGB',(1500,1000),(143,166,178)); 
for n,(p,k,cz,cx,sp) in enumerate(T):
    scene(res=500,span=sp,cz=cz,cx=cx); g=k.pop('geo','adult'); build(p,g,**k); shot(O+'/t.exr'); L,A=layers(O+'/t.exr'); m=compose(L,A,[3,1,8,5,4,8][n]); W.paste(m,(n%3*500,n//3*500),m)
W.save(O+'/t2.png')
