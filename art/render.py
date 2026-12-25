import bpy, numpy as np, math, time, sys
from skimage.measure import marching_cubes
from cat import *
from mathutils import Matrix, Vector
def sample_local(P,meta,dens,rng):
    ids=[];U=[]
    for i,p in enumerate(P):
        if p[17]>.5: continue
        if p[0]<.5:
            L,ra,rb=p[13:16]; A=2*math.pi*(ra+rb)/2*L+2*math.pi*(ra*ra+rb*rb); n=int(A*dens); t=rng.rand(n)*(L+ra+rb)-ra; a=rng.rand(n)*2*math.pi
            tt=np.clip(t/L,0,1); r=ra+(rb-ra)*tt; ex=np.where(t<0,t/ra,np.where(t>L,(t-L)/rb,0)); r=r*np.sqrt(np.clip(1-ex**2,0,1)); u=np.stack([t,r*np.cos(a),r*np.sin(a)],1)
        else:
            a=p[13:16]; A=4*math.pi*((( a[0]*a[1])**1.6+(a[0]*a[2])**1.6+(a[1]*a[2])**1.6)/3)**(1/1.6); n=int(A*dens); u=norm(rng.randn(n,3))*a
        ids.append(np.full(n,i)); U.append(u)
    return np.concatenate(ids),np.concatenate(U)
def world(P,ids,U):
    R=P[:,4:13].reshape(-1,3,3); return P[ids,1:4]+np.einsum('nji,nj->ni',R[ids],U)
NC=len(COATS)
def attr_mat(name,rough,hair):     # แสงเงาเรนเดอร์ครั้งเดียว + เก็บสีของขนทุกพันธุ์เป็น pass แยก
    m=bpy.data.materials.new(name); m.use_nodes=True; nt=m.node_tree; nt.nodes.clear(); o=nt.nodes.new('ShaderNodeOutputMaterial'); a=nt.nodes.new('ShaderNodeAttribute'); a.attribute_name='col'
    if hair:
        b=nt.nodes.new('ShaderNodeBsdfHairPrincipled'); b.parametrization='COLOR'; b.inputs['Roughness'].default_value=.38; b.inputs['Radial Roughness'].default_value=.45; b.inputs['Coat'].default_value=.05; nt.links.new(a.outputs['Color'],b.inputs['Color'])
    else:
        b=nt.nodes.new('ShaderNodeBsdfPrincipled'); b.inputs['Roughness'].default_value=rough; nt.links.new(a.outputs['Color'],b.inputs['Base Color'])
        if name=='eye': b.inputs['Specular IOR Level'].default_value=0; b.inputs['Coat Weight'].default_value=1; b.inputs['Coat Roughness'].default_value=.02
    nt.links.new(b.outputs[0],o.inputs['Surface'])
    for i in range(NC+1):
        x=nt.nodes.new('ShaderNodeAttribute'); x.attribute_name='c%d'%i; y=nt.nodes.new('ShaderNodeOutputAOV'); y.aov_name='c%d'%i; nt.links.new(x.outputs['Color'],y.inputs['Color'])
    return m
def paint(d,dom,col,cs):
    for n,c in [('col',col)]+[('c%d'%i,c) for i,c in enumerate(cs)]: a=d.attributes.new(n,'FLOAT_COLOR',dom); a.data.foreach_set('color',np.c_[c,np.ones(len(c))].astype('f4').ravel())
def mesh(name,v,f,col,mat,cs):
    me=bpy.data.meshes.new(name); me.from_pydata(v.tolist(),[],f.tolist()); me.polygons.foreach_set('use_smooth',[True]*len(f))
    paint(me,'POINT',col,cs); ob=bpy.data.objects.new(name,me); ob.data.materials.append(mat); bpy.context.collection.objects.link(ob); return ob
def curves(name,pts,rad,col,mat,cs):
    n,k=pts.shape[:2]; h=bpy.data.hair_curves.new(name); h.add_curves([k]*n); h.attributes['position'].data.foreach_set('vector',pts.astype('f4').ravel())
    r=h.attributes.get('radius') or h.attributes.new('radius','FLOAT','POINT'); r.data.foreach_set('value',rad.astype('f4').ravel())
    paint(h,'CURVE',col,cs); ob=bpy.data.objects.new(name,h); h.materials.append(mat); bpy.context.collection.objects.link(ob); return ob
def ball(c,R,r,n=40):
    u,v=np.meshgrid(np.linspace(0,math.pi,n),np.linspace(0,2*math.pi,2*n,endpoint=False),indexing='ij'); L=np.stack([np.cos(u),np.sin(u)*np.cos(v),np.sin(u)*np.sin(v)],-1).reshape(-1,3)
    f=[(i*2*n+j,(i+1)*2*n+j,(i+1)*2*n+(j+1)%(2*n),i*2*n+(j+1)%(2*n)) for i in range(n-1) for j in range(2*n)]; return c+(L*r)@R.T,np.array(f),L
G5=np.full(3,.5)
def build(pose,geo='adult',climb=False,dens=30,pupil=.44,seed=3,**kw):
    rng=np.random.RandomState(seed); S,c,R=POSES[pose](geo,**kw); size=GEO[geo][1]; ez=GEO[geo][2]; S0,_,_=POSES['stand']('adult')
    if climb: S,c,R=spin(S,c,R)
    P,P0=S.arr(),S0.arr(); lookup={}
    for i,(p,_,_) in enumerate(S0.meta): lookup.setdefault(p,[]).append(i)
    cnt={}; m0=[]
    for i,(p,_,_) in enumerate(S.meta): j=cnt.get(p,0); cnt[p]=j+1; l=lookup.get(p,[0]); m0.append(l[min(j,len(l)-1)])
    m0=np.array(m0); parts=np.array([m[0] for m in S.meta]); flows=np.array([norm(m[1]) for m in S.meta]); furs=np.array([m[2] for m in S.meta])*(1 if geo=='adult' else .95); tl=np.zeros(len(P)); acc=0
    for i in range(len(P)):
        if parts[i]=='tail': tl[i]=acc; acc+=P0[m0[i],13]
    def colour(ids,U,X):
        s0=P0[m0[ids],13:16]/P[ids,13:16]; q=world(P0,m0[ids],U*np.where((P[ids,0]>.5)[:,None],s0,np.c_[s0[:,0],s0[:,1],s0[:,1]])); hl=(X-c)@R/size
        hw=hl.copy(); ey=(np.abs(hl[:,1])<3.4)&(hl[:,0]>1.4); return [coat(n,q,parts[ids],hw,tl[ids]+U[:,0]*s0[:,0]) for n in COATS],hl,q
    def grey(hl,pt): h=np.isin(pt,['head','nose','muz','chin']); return np.where(h,np.clip(smooth(4.6,2.2,np.hypot(hl[:,1],hl[:,2]+1.6))*smooth(.5,3,hl[:,0])*.85+.15,0,1),.10)
    shut=pose=='curl' or kw.get('eye_open',1)<=.3
    def face(hl):
        d=np.hypot(np.abs(hl[:,1])-1.83,(hl[:,2]-.36)*1.2)/ez; e=np.exp(-(np.maximum(d-1.04,0)/.15)**2)*(hl[:,0]>1.6); y=np.abs(hl[:,1])
        if shut: u=(y-1.9)/1.15; e=np.exp(-((hl[:,2]-.12-.30*u*u-.10*u)/.13)**2)*smooth(1.12,.85,np.abs(u))*(hl[:,0]>1.6); d=np.where(e>.25,1.1,9.)
        ml=np.exp(-((hl[:,2]+2.12+.28*np.sin(np.clip(y/1.5,0,1)*math.pi)-.25*(y>1.3)*(y-1.3))/.10)**2)*(y<1.75)*(hl[:,0]>2.6); ph=np.exp(-(y/.07)**2)*(hl[:,2]>-2.1)*(hl[:,2]<-1.2)*(hl[:,0]>4)
        return (1-.92*e)*(1-.8*np.maximum(ml,ph)),(hl[:,0]>4.9)&(y<.75)&(hl[:,2]>-1.45)&(hl[:,2]<-.45),d
    A=P[P[:,17]<.5]; lo=(A[:,1:4]-7).min(0); hi=(A[:,1:4]+7).max(0); st=.3; n=np.ceil((hi-lo)/st).astype(np.int64); Gd=grid(P,lo,st,n); v,f,_,_=marching_cubes(Gd,0.,allow_degenerate=False); v=v*st+lo; f=f[:,::-1]
    R3=P[:,4:13].reshape(-1,3,3); vi=weights(P,v,.6).argmax(1); vu=np.einsum('nij,nj->ni',R3[vi],v-P[vi,1:4]); vc,vh,_=colour(vi,vu,v); fm,_,_=face(vh); nrm=grad(P,v)
    pink=np.char.startswith(parts[vi].astype(str),'ear')&((nrm@R)[:,0]>.2)
    for i,cc in enumerate(vc): cc[pink]=cc[pink]*.35+hexc('d08d80')*.65*(.45 if COATS[i] in('black','copper','siamese','korat') else 1)
    mouth=(vh[:,0]>2.6)&(np.abs(vh[:,1])<1.4)&(vh[:,2]<-2.2)&(vh[:,2]>-3.4)&(kw.get('mouth',0)>.05)
    for cc in vc: cc[mouth]=hexc('8c3a3a')
    mesh('skin',v,f,np.tile(G5,(len(v),1))*.75*fm[:,None],attr_mat('skin',.7,False),vc+[np.repeat(grey(vh,parts[vi])[:,None],3,1)])
    ids,U=sample_local(P,S.meta,dens,rng); N0=len(ids); rn=rng.rand(N0,4); rg=rng.randn(N0,3); small=np.isin(parts[ids],['head','nose','muz','chin'])|np.char.startswith(parts[ids].astype(str),'ear'); X=world(P,ids,U); d=sdf(P,X)
    sel=(small|(rn[:,0]<.62))&(d>-1.6); ids,U,X,rn,rg,small=[a[sel] for a in(ids,U,X,rn,rg,small)]
    for _ in range(4): X=X-grad(P,X)*sdf(P,X)[:,None]
    cs,hl,q=colour(ids,U,X); fm,ns,ed=face(hl); Nn=grad(P,X); ear=np.char.startswith(parts[ids].astype(str),'ear'); inner=ear&((Nn@R)[:,0]>.2)
    ok=(np.abs(sdf(P,X))<.05)&~((small&(hl[:,0]>1.6)&(ed<1.05))|(ns&small)|(inner&(rn[:,1]<.75))); ids,X,rn,rg,H,hl,q,fm,ed,N,ear,inner=[a[ok] for a in(ids,X,rn,rg,small,hl,q,fm,ed,Nn,ear,inner)]; cs=[a[ok] for a in cs]
    W=weights(P,X,1.0); F=norm(W@flows); L=W@furs; L=np.where(H&(hl[:,0]>1.6),L*np.clip((ed-.85)*1.1,.28,1),L); L=np.where(inner,.8,np.where(ear,L*.75,L)); L=L*(.65+.6*rn[:,2])*(size if geo=='adult' else 1.)
    for a in cs: a[inner]=a[inner]*.4+hexc('efe0cf')*.6*(.5 if a[inner].mean()<.15 else 1)
    nz=np.stack([noise(q+o,.55) for o in(0,31,67)],1)-.5; nz2=np.stack([noise(q+o,1.7) for o in(5,41,77)],1)-.5; T=F-N*(F*N).sum(1)[:,None]; T=norm(T+nz*.75+nz2*.55+rg*.10); T=norm(T-N*(T*N).sum(1)[:,None])
    s=np.linspace(0,1,6)[None,:,None]; pts=X[:,None]+(T[:,None]*(s*.80+.12*s*s)+N[:,None]*(.62*s-.38*s*s))*L[:,None,None]-N[:,None]*.05
    if not climb: pts[:,:,2]=np.maximum(pts[:,:,2],.03)
    rad=np.linspace(1,.12,6)[None]*np.where(H,.030,.042)[:,None]*(30/dens)**.5; hm=attr_mat('hair',.4,True)
    curves('fur',pts,rad,G5*((.82+.36*rn[:,3])*fm)[:,None],hm,cs+[np.repeat(grey(hl,parts[ids])[:,None],3,1)])
    em=attr_mat('eye',.15,False); z=size
    if not shut:
        for sd in(-1,1):
            Re=R@rot(sd*13,0); v2,f2,L2=ball(c+R@(V(2.70 if ez==1 else 2.55,sd*1.80,.38)*z),Re,1.27*z*ez,90); y,zz=L2[:,1],L2[:,2]; rr=np.hypot(y,zz); an=np.arctan2(zz,y); pu=np.hypot(y/pupil,zz/max(.62,pupil)); hole=(pu<1)|(rr>.84)|(L2[:,0]<0)
            lum=(1-.45*smooth(.35,.85,rr))*(.8+.4*noise(np.c_[np.cos(an)*6,np.sin(an)*6,rr*1.2],1.)); cc=[]
            for i in range(NC):
                e1,e2=EYES[i]
                if COATS[i]=='white' and sd>0: e1,e2='f0c040','b07a18'          # ขาวมณีตาสองสี
                w=smooth(.35,.85,rr)[:,None]; t=hexc(e1)*(1-w)+hexc(e2)*w; cc.append(np.where(hole[:,None],.30,t*1.3))
            mesh('eye%d'%sd,v2,f2,np.where(hole,.003,lum)[:,None]*np.ones(3),em,cc+[np.zeros((len(v2),3))])
    nm=attr_mat('nose',.38,False); vN,fN,LN=ball(V(0,0,0),np.eye(3),1.); wd=.42+.36*smooth(-.8,.7,LN[:,2]); vN=np.c_[LN[:,0]*.42,LN[:,1]*wd,LN[:,2]*.42]; nd=np.exp(-((np.abs(vN[:,1])-.36)**2+(vN[:,2]+.12)**2)/.018)*(LN[:,0]>0)
    mesh('nose',c+((vN+V(5.18,0,-.98))*z)@R.T,fN,G5*(1-.85*nd[:,None]),nm,[np.tile(hexc(x),(len(vN),1)) for x in NOSES]+[np.zeros((len(vN),3))])
    w=[]; rng=np.random.RandomState(11)
    for sd in(-1,1):
        for i in range(11):
            r1,r2,r3=rng.rand(3); p=V(4.3,sd*(1.35+.35*r1),-1.5-.7*r2); dr=norm(V(.05-.5*r3,sd*1.,.28-.12*(i%4)-.1*r2)); ln=5.5+3*r1; g=np.linspace(0,1,6)[:,None]; w.append(c+((p+dr*g*ln+V(-.7,0,-1.0)*g*g*ln*.16)*z)@R.T)
        for i in range(0): p=V(2.6,sd*(1.2+.4*i),1.9); g=np.linspace(0,1,6)[:,None]; w.append(c+((p+norm(V(.5,sd*.35,1))*g*2.8)*z)@R.T)
    w=np.array(w); o=np.ones((len(w),3)); curves('wh',w,np.linspace(1,.2,6)[None]*np.full((len(w),1),.04*z),o*.9,hm,[o]*NC+[o*0]); return c
def gpu(sc):         # ใช้ Metal ถ้ามี ไม่มีก็ใช้ CPU
    p=bpy.context.preferences.addons['cycles'].preferences
    try: p.compute_device_type='METAL'
    except TypeError: return
    p.get_devices()
    for d in p.devices: d.use=d.type=='METAL'
    sc.cycles.device='GPU'
def scene(res=340,spp=40,span=52,cx=0,az=24,el=7,cz=None):
    bpy.ops.wm.read_factory_settings(use_empty=True); sc=bpy.context.scene; sc.render.engine='CYCLES'; cy=sc.cycles; cy.samples=spp; cy.use_denoising=True; cy.max_bounces=8; gpu(sc); cy.use_adaptive_sampling=True; cy.adaptive_threshold=.03
    sc.render.film_transparent=True; sc.render.resolution_x=sc.render.resolution_y=res; sc.render.image_settings.media_type='MULTI_LAYER_IMAGE'; sc.render.image_settings.file_format='OPEN_EXR_MULTILAYER'
    for i in range(NC+1): sc.view_layers[0].aovs.add().name='c%d'%i
    sc.render.use_persistent_data=False
    w=bpy.data.worlds.new('w'); sc.world=w; w.use_nodes=True; w.node_tree.nodes['Background'].inputs[0].default_value=(.75,.85,1,1); w.node_tree.nodes['Background'].inputs[1].default_value=.55
    cam=bpy.data.cameras.new('c'); cam.type='ORTHO'; cam.ortho_scale=span; co=bpy.data.objects.new('c',cam); sc.collection.objects.link(co); sc.camera=co
    a,e=math.radians(az),math.radians(el); d=Vector((math.sin(a)*math.cos(e),-math.cos(a)*math.cos(e),math.sin(e))); tgt=Vector((cx,0,span/2-2 if cz is None else cz)); co.location=tgt+d*120; co.rotation_euler=(-d).to_track_quat('-Z','Y').to_euler()
    for loc,pw,sz,colr in(((45,-70,75),70000,35,(1,.95,.88)),((-60,-45,35),16000,50,(.8,.9,1)),((-25,70,60),60000,30,(1,.97,.92))):
        l=bpy.data.lights.new('l','AREA'); l.energy=pw; l.size=sz; l.color=colr; o=bpy.data.objects.new('l',l); sc.collection.objects.link(o); o.location=loc; o.rotation_euler=(Vector((0,0,14))-Vector(loc)).to_track_quat('-Z','Y').to_euler()
import OpenEXR
from PIL import Image
def layers(p):
    ch={k:v for pt in OpenEXR.File(p,separate_channels=True).parts for k,v in pt.channels.items()}; g=lambda pre,ks:np.stack([ch[k].pixels for k in ks],-1).astype(float); K=list(ch); find=lambda n,x:next(k for k in K if k.endswith('%s.%s'%(n,x)))
    S=g('',[find('Combined',x) for x in 'RGBA']); return S,[g('',[find('c%d'%i,x) for x in 'RGB']) for i in range(NC+1)]
def tone(x):       # โค้งแสงแบบฟิล์มอ่อนๆ
    x=x*1.02; y=np.where(x<.55,x,.55+.45*(1-np.exp(-(np.maximum(x,.55)-.55)/.45))); y=np.clip(y,0,1); return np.where(y<=.0031308,12.92*y,1.055*np.maximum(y,1e-9)**(1/2.4)-.055)
def compose(S,A,i,senior=False,gain=1.75):
    a=np.clip(S[...,3:],0,1); m=np.maximum(a,1e-4); L=S[...,:3]/m; al=A[i]/m
    if senior: g=np.clip(A[NC]/m,0,1); al=al*(1-g*.62)+np.array([.62,.61,.60])*g*.62
    lum=L.mean(-1,keepdims=True); rgb=L*gain*(al*.97+.010)
    return Image.fromarray((np.concatenate([tone(rgb),a],-1)*255+.5).astype('u1'))
def shot(path): bpy.context.scene.render.filepath=path; t=time.time(); bpy.ops.render.render(write_still=True); return time.time()-t
if __name__=='__main__':
    T=[('stand','adult',{}),('sit','adult',{}),('curl','adult',{}),('hang','adult',dict(pupil=.62)),('walk','adult',dict(ph=.1)),('walk','adult',dict(ph=.35,climb=True,crouch=2,reach=2,yaw=-20,pitch=14)),('sit','kitten',{}),('walk','kitten',dict(ph=.6)),('sit','adult',dict(down=.4,mouth=1.,pitch=-22))]
    ims=[]
    for n,(p,g,k) in enumerate(T):
        t0=time.time(); cl=k.get('climb'); scene(**(dict(cx=-24,cz=0) if cl else {})); build(p,g,**k); b=time.time()-t0; r=shot('/tmp/f%d.exr'%n); print(p,'build %.1f render %.1f'%(b,r)); S,A=layers('/tmp/f%d.exr'%n); ims.append(compose(S,A,n))
    W=Image.new('RGB',(340*5,680),(143,166,178))
    for n,m in enumerate(ims): W.paste(m,(n%5*340,n//5*340),m)
    W.save('/tmp/cats.png')
