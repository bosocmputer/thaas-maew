import numpy as np, math
from numba import njit, prange
# หน่วยเป็นเซนติเมตร: x = หน้า, y = ซ้าย, z = บน
V=lambda *a: np.array(a,float)
def norm(v): return v/(np.linalg.norm(v,axis=-1,keepdims=True)+1e-9)
def rot(yaw,pitch,roll=0):
    cy,sy,cp,sp,cr,sr=[f(math.radians(a)) for a in (yaw,pitch,roll) for f in (math.cos,math.sin)]
    Z=np.array([[cy,-sy,0],[sy,cy,0],[0,0,1]]); Y=np.array([[cp,0,-sp],[0,1,0],[sp,0,cp]]); X=np.array([[1,0,0],[0,cr,-sr],[0,sr,cr]])
    return Z@Y@X
class Prims:
    def __init__(s,g=(1,1,1)): s.P=[]; s.meta=[]; s.g=g; s.raw=False
    def pt(s,p): p=np.asarray(p,float); return p if s.raw else p*V(s.g[0],(s.g[0]+s.g[2])/2,s.g[1])
    def rr(s): return 1. if s.raw else s.g[2]
    def add(s,kind,A,R,r,k,part,flow,fur,sub=0): # kind 0 roundcone: A=a, R frame (x=axis), r=(len,ra,rb); 1 ellipsoid: A=center
        s.P.append(np.concatenate([[kind],A,R.T.ravel(),r,[k,sub]])); s.meta.append((part,np.asarray(flow,float),fur))
    def cone(s,a,b,ra,rb,k,part,fur,flow=None,up=(0,1,0)):
        a=s.pt(a);b=s.pt(b); ra*=s.rr(); rb*=s.rr(); L=np.linalg.norm(b-a); x=(b-a)/max(L,1e-6); y=np.asarray(up,float); y=y-x*(x@y)
        if np.linalg.norm(y)<.1: y=np.array([0,0,1.])-x*x[2]
        y/=np.linalg.norm(y); z=np.cross(x,y); s.add(0,a,np.stack([x,y,z],1),(max(L,1e-3),ra,rb),k,part,x if flow is None else flow,fur)
    def ell(s,c,R,r,k,part,fur,flow,sub=0): s.add(1,s.pt(c),R,np.asarray(r,float)*s.rr(),k,part,flow,fur,sub)
    def arr(s): return np.array(s.P)

@njit(fastmath=True)
def _one(p,x,y,z):
    dx=x-p[1];dy=y-p[2];dz=z-p[3]
    u=p[4]*dx+p[5]*dy+p[6]*dz; v=p[7]*dx+p[8]*dy+p[9]*dz; w=p[10]*dx+p[11]*dy+p[12]*dz
    if p[0]<.5:
        h=p[13];r1=p[14];r2=p[15]; q=math.sqrt(v*v+w*w); b=(r1-r2)/h
        if b>.98:b=.98
        if b<-.98:b=-.98
        a=math.sqrt(1-b*b); k=-b*q+a*u
        if k<0: return math.sqrt(q*q+u*u)-r1
        if k>a*h: return math.sqrt(q*q+(u-h)**2)-r2
        return q*a+u*b-r1
    a,b,c=p[13],p[14],p[15]
    k0=math.sqrt((u/a)**2+(v/b)**2+(w/c)**2); k1=math.sqrt((u/a**2)**2+(v/b**2)**2+(w/c**2)**2)
    return k0*(k0-1)/k1 if k1>1e-9 else -min(a,b,c)
@njit(fastmath=True)
def _sdf(P,x,y,z):
    d=1e9
    for i in range(P.shape[0]):
        e=_one(P[i],x,y,z); k=P[i,16]
        if P[i,17]>.5:
            e=-e; h=max(k-abs(d-e),0.)/k; d=max(d,e)+h*h*k*.25
        else:
            h=max(k-abs(d-e),0.)/k; d=min(d,e)-h*h*k*.25
    return d
@njit(parallel=True,fastmath=True)
def sdf(P,X):
    o=np.empty(len(X))
    for i in prange(len(X)): o[i]=_sdf(P,X[i,0],X[i,1],X[i,2])
    return o
@njit(parallel=True,fastmath=True)
def grid(P,o,st,n):
    G=np.empty((n[0],n[1],n[2]),np.float32)
    for i in prange(n[0]):
        for j in range(n[1]):
            for k in range(n[2]): G[i,j,k]=_sdf(P,o[0]+i*st,o[1]+j*st,o[2]+k*st)
    return G
@njit(parallel=True,fastmath=True)
def weights(P,X,k):
    W=np.zeros((len(X),P.shape[0]))
    for i in prange(len(X)):
        for j in range(P.shape[0]):
            if P[j,17]<.5: W[i,j]=math.exp(-max(_one(P[j],X[i,0],X[i,1],X[i,2]),-.5)/k)
        W[i]/=W[i].sum()+1e-12
    return W
def grad(P,X,e=.05):
    g=np.stack([sdf(P,X+d)-sdf(P,X-d) for d in np.eye(3)*e],1); return norm(g)

# ---------- โครงแมว ----------
def head(S,c,R,size=1.,mouth=0.,earup=1.,eye_open=1.,lid=0.):
    h=lambda x,y,z: c+R@(V(x,y,z)*size); z=size; back=lambda *f: R@V(*f)
    S.ell(h(-.5,0,.2),R,V(4.7,4.35,4.0)*z,1.0,'head',.75,back(-1,0,.15))
    S.ell(h(1.3,0,1.3),R,V(3.0,3.2,2.2)*z,1.2,'head',.45,back(-1,0,.6))
    for s in(-1,1):
        S.ell(h(.7,s*2.75,-1.3),R,V(2.7,1.95,2.1)*z,1.6,'head',1.1,back(-1,s*.5,-.5))
    S.cone(h(2.2,0,.9),h(4.75,0,-.75),1.35*z,.78*z,1.1,'nose',.22,flow=back(-1,0,.55))
    for s in(-1,1): S.ell(h(4.05,s*.88,-1.75),R,V(1.45,1.2,.98)*z,.55,'muz',.32,back(-.6,s*.9,-.35))
    S.ell(h(3.55,0,-2.85-mouth*.9),R,V(1.25,1.15,.75)*z,.6,'chin',.4,back(-.7,0,-.6))
    if mouth>.05: S.ell(h(4.6,0,-2.45-mouth*.35),R,V(1.5,1.0,.35+.55*mouth)*z,.25,'x',0,back(1,0,0),sub=1)
    for s in(-1,1):   # เบ้าตา
        if eye_open>.3: S.ell(h(3.55,s*1.88,.38),R@rot(s*26,0)@rot(0,0,s*10),V(1.4,1.05,.92)*z,.3,'x',0,back(1,0,0),sub=1)
        if eye_open>.3: S.ell(h(2.95,s*1.95,1.66+lid),R@rot(s*24,0)@rot(0,0,-s*9),V(1.42,1.4,.55)*z,.25,'head',.3,back(-1,0,.6))   # เปลือกตาบน
    for s in(-1,1):   # หู: กรวยแบน มีแอ่งด้านหน้า
        Re=R@rot(s*28,0)@rot(0,-12)@rot(0,0,-s*(17+30*(1-earup)))
        b=h(-.9,s*2.35,2.5)
        S.cone(b,b+Re@V(-.2,0,4.3)*z,2.05*z,.22*z,.7,'ear%+d'%s,.28,flow=Re@V(-.1,0,1),up=Re@V(0,1,0))
        S.ell(b+Re@V(1.35,0,1.6)*z,Re,V(1.45,1.35,2.5)*z,.3,'x',0,back(1,0,0),sub=1)
def leg(S,js,rs,part,fur,paw_dir,k=1.2,paw=1.):
    for i in range(len(js)-1): S.cone(js[i],js[i+1],rs[i],rs[i+1],k,part,fur if i==0 else fur*.55)
    d=norm(np.asarray(paw_dir,float)); p=np.asarray(js[-1]); y=np.cross(V(0,0,1),d); R=np.stack([d,y,np.cross(d,y)],1)
    S.ell(p+d*.7*paw+V(0,0,-.25),R,V(2.0,1.45,1.15)*paw,.8,'paw',.3,d)
    for t in(-.75,0,.75): S.ell(p+d*1.9*paw+y*t*paw+V(0,0,-.5),R,V(.75,.48,.65)*paw,.35,'paw',.22,d)
def tail(S,pts,r0=1.45,r1=.95):
    n=len(pts)-1
    for i in range(n): S.cone(pts[i],pts[i+1],r0+(r1-r0)*i/n,r0+(r1-r0)*(i+1)/n,.8,'tail',1.3)


GEO=dict(adult=((1,1,1),1.12,1.),kitten=((.74,.76,.84),1.17,1.16))
def ik(a,b,l1,l2,sgn):   # ข้อต่อกลางของขา 2 ท่อน ในระนาบ xz
    a=np.asarray(a,float);b=np.asarray(b,float); d=b-a; D=np.linalg.norm(d); D2=min(D,(l1+l2)*.995); x=(l1*l1-l2*l2+D2*D2)/(2*D2); h=math.sqrt(max(l1*l1-x*x,0)); u=d/D; n=V(-u[2],0,u[0]); n=n*(sgn if n[0]>0 else -sgn); return a+u*x+n*h
def torso(S,ch,hp,c,sag=0,flowz=-.3):
    ch=np.asarray(ch,float);hp=np.asarray(hp,float); m=(ch+hp)/2+V(0,0,-.6-sag); f=norm(hp-ch)
    S.cone(ch,m,4.8,4.9,2.5,'body',1.5,flow=f+V(0,0,flowz)); S.cone(m,hp,4.9,4.8,2.5,'body',1.5,flow=f+V(0,0,flowz))
    S.ell(ch+V(.5,0,-1.8),np.eye(3),V(4.0,3.9,4.7),2.5,'chest',1.6,(-.2,0,-1)); S.cone(ch+V(.5,0,1.9),c,4.1,3.1,2.5,'neck',1.6,flow=(-1,0,-.5))
CLIMBQ=np.array([[0,0,-1.],[0,1,0],[1,0,0]])
def hd(S,c,yaw,pitch,roll=0,size=1.12,upright=False,**k):
    R=rot(yaw,pitch,roll)
    if upright: R=CLIMBQ.T@R
    S.raw=True; head(S,c,R,size,**k); S.raw=False; return R
def neckend(S,c): return c/V(S.g[0],1,S.g[1])
def start(g): return Prims(GEO[g][0])
def walk(g='adult',ph=None,yaw=-36,pitch=-4,crouch=0,reach=0,tailup=1.,air=None,**k):
    S=start(g); w=0 if ph is None else math.sin(ph*4*math.pi)*.35; zb=16.6-crouch+w; hs=GEO[g][1]
    ch=V(9,0,zb+.1); hp=V(-9,0,zb+.4-w*2); hc=V(16.6,0,zb+8.4+w*.6)
    if reach: hc=V(18.5,0,zb+5.5)
    c=S.pt(hc)+V(0,0,(hs-1.12)*10); torso(S,ch,hp,neckend(S,c)+V(-2.0,0,-1.6))
    for i,(s_,fr,off) in enumerate(((1,0,0.),(1,1,.25),(-1,0,.5),(-1,1,.75))):
        if ph is None: dx,lz=s_*(1.4 if fr else -1.6),0
        else:
            t=(ph+off)%1.; st=.62
            if t<st: dx,lz=7-14*t/st,0
            else: u=(t-st)/(1-st); dx=-7+14*(u*u*(3-2*u)); lz=math.sin(u*math.pi)*3.2
        if air is not None: dx,lz=air[0 if fr else 1]; lz=lz+s_*.8
        if fr:
            sh=V(8.8,s_*2.7,14.6-crouch+w); paw=V(9+dx+reach,s_*2.5,1.5+lz); bend=lz*.45; wr=paw+V(-.3-bend*.8,0,2.3); el=ik(sh,wr,6.0,6.6,-1)
            leg(S,[sh,el,wr,paw],[3.1,1.65,1.08,1.05],'fleg',.8,norm(V(1,0,-.35*bend)))
        else:
            h=V(-8.6,s_*2.7,15.4-crouch-w); paw=V(-9.6+dx,s_*2.8,1.5+lz); lag=max(0,-dx)*.10+lz*.35; hk=paw+V(-1.7-lag*.5,0,4.0+lag*.3); kn=ik(h,hk,7.6,7.2,1)
            leg(S,[h,kn,hk,paw],[4.6,2.4,1.05,1.0],'hleg',.9,norm(V(1,0,-.3*lag)))
    sw=0 if ph is None else math.sin(ph*2*math.pi); a=np.linspace(0,1,8); base=V(-13,0,zb+1.4)
    pts=[base+V(-9.*math.sin(t*1.75)*1.0,sw*2.2*t*t,(17*t**1.5*tailup-1.2*math.sin(t*3.1)*(1-tailup)*4)) for t in a]
    tail(S,pts); R=hd(S,c,yaw,pitch,size=hs,**k); return S,c,R
def stand(g='adult',**k): return walk(g,None,**k)
def sit(g='adult',yaw=-40,pitch=-5,roll=0,br=0.,tw=0.,paw=0.,down=0.,**k):
    S=start(g); hs=GEO[g][1]; b=1+br*.018
    S.cone((4.2,0,14.5),(-1,0,10),4.7*b,5.7*b,2.5,'body',1.5,flow=(-.8,0,-1)); S.cone((-1,0,10),(-6,0,5.8),5.7*b,5.6,2.5,'body',1.5,flow=(-.8,0,-1))
    S.ell((4.9,0,13.2),np.eye(3),V(3.9,4.1,5.4)*b,2.5,'chest',1.9,(.1,0,-1))
    c=S.pt(V(7.6+down*5.5,0,24.6-down*8+br*.12))+V(0,0,(hs-1.12)*10); S.cone((4.4,0,17-down*2),neckend(S,c)+V(-1.6,0,-2),4.1,3.2,2.5,'neck',1.7,flow=(-.5,0,-1))
    for s_ in(-1,1):
        p=max(paw*(-s_),0); leg(S,[(5.6,s_*2.5,12),(5.3+p*1.2,s_*2.7,7.5+p*.8),(6.4+p*3.2,s_*2.2,3.4+p*3.4),(6.5+p*5,s_*2.2,1.5+p*3.6)],[2.9,1.65,1.1,1.05],'fleg',.8,(1,s_*.05,-.4*p))
        S.ell((-3.4,s_*4.1,5.6),rot(0,18),V(5.6,2.9,5.0),1.8,'hleg',1.1,(-.3,0,-1))
        leg(S,[(-3.5,s_*5.2,2.2),(.9,s_*5.0,1.55)],[1.7,1.2],'hleg',.5,(1,s_*.1,0))
    a=np.linspace(0,1,9); pts=[V(-10.5+17.5*t,-1-7.8*math.sin(min(t*1.25,1)*math.pi*.62),1.9-.35*t+tw*3.2*max(t-.6,0)**1.2) for t in a]
    tail(S,pts); R=hd(S,c,yaw,pitch,roll,size=hs,**k); return S,c,R
def curl(g='adult',br=0.,**k):
    S=start(g); hs=GEO[g][1]; b=1+br*.03; th=np.radians(np.linspace(205,-5,6)); P=[V(8.2*math.cos(t),3+5.5*math.sin(t),5.0*b) for t in th]
    for i in range(5): S.cone(P[i],P[i+1],(5.3 if i<3 else 4.9)*b,(5.3 if i<2 else 4.7)*b,2.5,'body',1.6,flow=P[i]-P[i+1]+V(0,0,-1.5))
    S.ell((-6.5,-1.6,4.6),np.eye(3),V(5.2,4.2,4.6),2,'hleg',1.2,(.3,-.5,-1)); leg(S,[(-4.5,-4.6,2.),(1.5,-5.6,1.4)],[1.7,1.2],'hleg',.6,(1,-.1,0))
    c=S.pt(V(7.2,-4.2,5.6))+V(0,0,(hs-1.12)*10-.4); S.cone(P[5]+V(.3,-1,.3),neckend(S,c)+V(.6,1.6,0),4.4,3.6,2.5,'neck',1.6,flow=(-.3,1,-.3))
    leg(S,[(6,-3.5,2.6),(3.5,-8.6,1.5)],[2.2,1.2],'fleg',.7,(-1,-.3,0))
    a=np.linspace(0,1,9); tail(S,[V(-12.5+15.5*t,-2.5-7.6*math.sin(t*2.0),1.9-.4*t) for t in a]); R=hd(S,c,-82,-14,-12,size=hs,eye_open=.05,**k); return S,c,R
def hang(g='adult',sw=0.,**k):
    S=start(g); hs=GEO[g][1]; ch=V(1,0,21); hp=V(-1.5+sw,0,10); S.cone(ch,(ch+hp)/2,4.5,4.6,2.5,'body',1.5,flow=(0,0,-1)); S.cone((ch+hp)/2,hp,4.6,4.8,2.5,'body',1.5,flow=(0,0,-1)); S.ell(ch+V(1.4,0,-1),np.eye(3),V(3.6,3.9,5),2.5,'chest',1.7,(.1,0,-1))
    c=S.pt(V(4.4,0,31))+V(0,0,(hs-1.12)*10); S.cone(ch+V(.4,0,2),neckend(S,c)+V(-1.6,0,-2),4.2,3.2,2.5,'neck',1.6,flow=(-.3,0,-1))
    for s_ in(-1,1):
        leg(S,[(2.8,s_*2.6,19),(5.2+sw*.3,s_*3.2,14.6),(8.0+sw*.4,s_*3.0,11.4),(8.9+sw*.4,s_*3.0,10.2)],[2.9,1.65,1.08,1.05],'fleg',.8,(.75,0,-.65))
        leg(S,[(-1+sw,s_*2.7,10),(3.6+sw*1.5,s_*3.8,7.6),(2.4+sw*2,s_*3.4,3.2),(4.2+sw*2,s_*3.4,1.9)],[4.5,2.4,1.05,1.0],'hleg',.9,(.9,0,-.4))
    a=np.linspace(0,1,8); tail(S,[V(-4.6-3.2*math.sin(t*2.4)+sw*(1+2*t),0,8.4-6.4*t+2.5*max(t-.7,0)) for t in a]); R=hd(S,c,-42,-6,size=hs,**k); return S,c,R
POSES=dict(stand=stand,walk=walk,sit=sit,curl=curl,hang=hang)
def spin(S,c,R):       # หมุนทั้งตัวให้ไต่ผนังทางขวา: หน้า->บน, เท้า->ขวา
    Q=CLIMBQ
    for i,p in enumerate(S.P): p[1:4]=Q@p[1:4]; p[4:13]=(Q@p[4:13].reshape(3,3).T).T.ravel(); a,f,l=S.meta[i]; S.meta[i]=(a,Q@f,l)
    return S,Q@c,Q@R

# ---------- ลายขน (คิดจากตำแหน่งบนตัวตอนยืนนิ่ง) ----------
_r=np.random.RandomState(7); _T=_r.rand(32,32,32)
def noise(q,f):
    p=q*f+100; i=np.floor(p).astype(int); t=p-i; t=t*t*(3-2*t); o=0
    for a in(0,1):
        for b in(0,1):
            for c in(0,1): o=o+_T[(i[:,0]+a)%32,(i[:,1]+b)%32,(i[:,2]+c)%32]*(t[:,0] if a else 1-t[:,0])*(t[:,1] if b else 1-t[:,1])*(t[:,2] if c else 1-t[:,2])
    return o
def hexc(h): c=np.array([int(h[i:i+2],16)/255 for i in(0,2,4)]); return np.where(c<.04045,c/12.92,((c+.055)/1.055)**2.4)
def smooth(a,b,x): t=np.clip((x-a)/(b-a),0,1); return t*t*(3-2*t)
def coat(name,q,part,hl,t):   # q=ตำแหน่งท่ายืน, hl=พิกัดเทียบหัว, t=ระยะตามกระดูกหาง
    n=len(q); part=np.asarray(part); mix=lambda A,B,w: A*(1-w[:,None])+B*w[:,None]
    H=np.isin(part,['head','nose','muz','chin'])|np.char.startswith(part.astype(str),'ear'); w1=noise(q,.22)-.5; w2=noise(q,.7)-.5
    leg=np.isin(part,['fleg','hleg','paw']); tl=part=='tail'; body=~(H|leg|tl)
    under=np.where(body,smooth(14.5,11,q[:,2]+w1*3),0)
    face=H&(hl[:,0]>-1.5); ears=np.char.startswith(part.astype(str),'ear'); r=np.hypot(np.abs(hl[:,1]),hl[:,2]+.6); sock=np.where(leg,smooth(3.4,2.2,q[:,2]),0)
    muz=np.maximum(np.where(H,smooth(-1.0,-1.7,hl[:,2])*smooth(2.4,3.6,hl[:,0]),0),np.where(part=='chin',1.,0))
    ring=np.where(H,np.exp(-((np.hypot(np.abs(hl[:,1])-1.85,(hl[:,2]-.45)*1.1)-1.45)/.35)**2)*smooth(1.5,2.5,hl[:,0]),0)
    def tabby():
        s=np.zeros(n); s=np.where(body,smooth(.1,.75,np.sin(q[:,0]*1.25+w1*5+np.abs(q[:,1])*.15)+w2*.8)*smooth(10,14,q[:,2]),s); s=np.where(body&(np.abs(q[:,1])<1.3)&(q[:,2]>17),.85,s)
        s=np.where(leg,smooth(.2,.8,np.sin(q[:,2]*1.7+w1*4))*.8*smooth(3,6,q[:,2]),s); s=np.where(tl,smooth(0,.6,np.sin(t*2.6+w1)),s); s=np.where(tl&(t>17),.95,s)
        fh=(hl[:,2]>1.2)&(hl[:,0]>-1.5); s=np.where(H&fh,smooth(.15,.75,np.cos(hl[:,1]*3.1)+w2*.6)*.85,s); ck=(hl[:,2]<=.8)&(np.abs(hl[:,1])>2.5); return np.where(H&ck,smooth(.2,.8,np.sin(hl[:,2]*2.4-hl[:,0]*.7+.8))*.75,s)
    def patch(A,B,base,seed,th):
        o=np.array([seed*7.1,seed*3.3,seed*5.7]); a=noise(q+o,.13)+w2*.12; b=noise(q-o,.12)+w2*.12; c=np.tile(base,(n,1)); up=np.where(body,smooth(11.5,14.,q[:,2]+w1*3),np.where(leg,smooth(8,11,q[:,2]),1.))
        c=mix(c,A,smooth(th,th+.05,a)*up); return mix(c,B,smooth(th+.03,th+.08,b)*up)
    if name=='orange':
        c=mix(np.tile(hexc('d98a45'),(n,1)),hexc('a8541c'),tabby()); return mix(c,hexc('f3dcbc'),np.maximum.reduce([under,muz,sock*.8,ring*.6]))
    if name=='tabby':
        c=mix(np.tile(hexc('a08c70'),(n,1)),hexc('352a22'),tabby()); return mix(c,hexc('d9c9ae'),np.maximum.reduce([under*.7,muz,ring*.7]))
    if name=='siamese':
        m=np.maximum(np.where(H,smooth(3.9,2.3,r+w2*.8)*smooth(-.5,1.6,hl[:,0]),0),np.where(ears,1.,0)); m=np.maximum(m,np.where(leg,smooth(9.5,4.5,q[:,2]+w1*2),0)); m=np.maximum(m,np.where(tl,smooth(-2,2.5,t),0))
        c=mix(np.tile(hexc('e9d8bd'),(n,1)),hexc('c9a983'),np.where(body,smooth(15,20,q[:,2]+w1*3)*.7,.15)); return mix(c,hexc('3f2a21'),m)
    if name=='korat': return np.tile(hexc('7d8794'),(n,1))*(.9+.25*(w1+.5))[:,None]
    if name=='white': return np.tile(hexc('f6f3ec'),(n,1))
    if name=='copper': return mix(np.tile(hexc('7c4527'),(n,1)),hexc('54290f'),np.where(H|tl|leg,.45,0.))
    if name=='black': return np.tile(hexc('2b272b'),(n,1))*(.9+.3*(w1+.5))[:,None]
    if name=='calico':
        O,K,Wt=hexc('d5803a'),hexc('2c2628'),hexc('f7f2e8'); c=patch(O,K,Wt,2.,.50); c=np.where(tl[:,None],mix(np.tile(O,(n,1)),K,smooth(-.1,.2,np.sin(t*.55+w1))),c)
        top=np.where(H,smooth(-.2,.6,hl[:,2]+np.abs(hl[:,1])*.35+w2*.7),0); c=np.where(H[:,None],Wt,c); c=mix(c,O,top*(hl[:,1]<-.35)); return mix(c,K,top*(hl[:,1]>.35))
    if name=='cow':
        K,Wt=hexc('242126'),hexc('f7f4ee'); c=patch(K,K,Wt,5.,.52); c=np.where(tl[:,None],K,c); top=np.where(H,smooth(-.1,.4,hl[:,2]-.2+(np.abs(hl[:,1])-1.0)*.8+w2*.6),0); c=np.where(H[:,None],Wt,c); return mix(c,K,top)
    raise KeyError(name)
COATS=['siamese','korat','white','copper','orange','calico','black','tabby','cow']      # ลำดับเดียวกับในเกม
EYES=[('5fa8e8','2c62a8'),('a8c84a','5c8a28'),('66b0ee','3570b0'),('e8b030','a86a14'),('c2b050','74802c'),('a9c050','5f8030'),('f0c030','b07a10'),('b4c050','6a8430'),('a9c050','5f8030')]
NOSES=['4a322b','5b5f68','e6a59b','6b3a2c','cf8172','dd968a','1d1a1c','a5604f','d98f88']
