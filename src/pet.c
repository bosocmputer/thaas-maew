#include "pet.h"
#include <math.h>
#include <string.h>

#define GRAV 1900.0
#define WALK_V 46.0
#define CLIMB_V 52.0
#define FLOOR(p) ((p)->area.y + (p)->area.h)
#define LEFT(p)  ((p)->area.x)
#define RIGHT(p) ((p)->area.x + (p)->area.w)
#define SZ (pet_size(p))
#define HALF (56*SZ)          // ครึ่งความยาวตัว
#define REACH (70*SZ)         // จากกลางตัวถึงจมูก: ระยะที่หยุดหน้าผนังก่อนกระโดดเกาะ
#define STRIDE (67*SZ)        // ระยะต่อรอบก้าวของภาพ walk (ต้องตรงกับ art/bake.py)
#define UP (70*SZ)            // ตอนเกาะผนัง กลางตัวอยู่สูงจากพื้นเท่านี้

static double rnd(Pet *p){ p->rng ^= p->rng<<13; p->rng ^= p->rng>>17; p->rng ^= p->rng<<5; return (p->rng & 0xffffff)/16777216.0; }
static double between(Pet *p,double a,double b){ return a+(b-a)*rnd(p); }
static double clampd(double v,double a,double b){ return v<a?a:v>b?b:v; }
static int inside(const PetWin *w,double x,double y){ return x>=w->x && x<=w->x+w->w && y>=w->y && y<=w->y+w->h; }
static int find(const PetWin *w,int n,int id){ for(int i=0;i<n;i++) if(w[i].id==id) return i; return -1; }

void pet_set(Pet *p, PetState s, double dur){ p->st=s; p->t=0; p->dur=dur; }

void pet_init(Pet *p, uint32_t dna, PetArea a, int egg){
  memset(p,0,sizeof *p);
  p->dna=dna; p->rng=dna*2654435761u ^ 0x9e3779b9u; if(!p->rng) p->rng=1;
  p->area=a; p->face=1; p->x=a.x+a.w*0.5; p->y=a.y+a.h;
  if(egg) pet_set(p,ST_EGG,6); else { p->y=a.y+90; pet_set(p,ST_FALL,0); }
}

// ขอบบนของหน้าต่าง i ยืนได้ที่ตำแหน่ง x ไหม (ไม่โดนหน้าต่างอื่นบัง และมีที่ว่างเหนือหัว)
static int top_ok(const Pet *p,int i,double x){
  const PetWin *w=&p->win[i];
  if(x<w->x || x>w->x+w->w) return 0;
  if(w->y < p->area.y+88*SZ || w->y > FLOOR(p)-24) return 0;
  for(int j=0;j<i;j++) if(inside(&p->win[j],x,w->y)) return 0;
  return 1;
}
static int side_ok(const Pet *p,int i,int wall,double y){
  const PetWin *w=&p->win[i];
  double ex = wall>0 ? w->x : w->x+w->w;
  double body = ex - wall*45*SZ;
  if(ex<LEFT(p) || ex>RIGHT(p) || body<LEFT(p)+10 || body>RIGHT(p)-10) return 0;
  if(y<w->y || y>w->y+w->h) return 0;
  for(int j=0;j<i;j++) if(inside(&p->win[j],ex,y)) return 0;
  return 1;
}

static void fall(Pet *p,double vx,double vy,PetEvent e){
  p->onWin=0; p->vx=vx; p->vy=vy; p->plan=0; pet_set(p,ST_FALL,0); if(e) p->ev=e;
}
static void idle(Pet *p){ p->vx=p->vy=0; p->plan=0; pet_set(p,ST_IDLE,between(p,1.5,4.5)); }

static int attached(PetState s){ return !(s==ST_FALL||s==ST_JUMP||s==ST_DRAG); }

void pet_set_windows(Pet *p,const PetWin *nw,int n,double dt){
  if(n>MAXWIN) n=MAXWIN;
  if(dt<0.01) dt=0.01;
  PetWin old[MAXWIN]; int on=p->nwin; memcpy(old,p->win,sizeof(PetWin)*(size_t)on);
  memcpy(p->win,nw,sizeof(PetWin)*(size_t)n); p->nwin=n;
  if(p->st==ST_EGG||p->st==ST_DRAG||p->st==ST_RIP) return;

  if(p->onWin && attached(p->st)){
    int a=find(old,on,p->onWin), b=find(p->win,n,p->onWin);
    if(b<0){ fall(p,0,p->wall?0:-260,EV_LOST_FLOOR); return; }   // หน้าต่างถูกปิด/ย่อ
    if(a>=0){
      const PetWin *o=&old[a],*w=&p->win[b];
      double dx = p->wall<0 ? (w->x+w->w)-(o->x+o->w) : w->x-o->x, dy=w->y-o->y;
      double v=hypot(dx,dy)/dt;
      if(v>2600){ fall(p,clampd(-dx/dt*0.15,-500,500),-420,EV_BUMPED); return; }  // กระชากแรงจนหลุด
      p->x+=dx; p->y+=dy; p->target+=dx; p->climbTo+=dy;
    }
    int ok = p->wall ? side_ok(p,b,p->wall,p->y) : top_ok(p,b,p->x);
    if(!ok){ fall(p,p->wall?-p->wall*90:0,-120,EV_LOST_FLOOR); return; }
    if(p->x<LEFT(p)||p->x>RIGHT(p)){ fall(p,0,-200,EV_LOST_FLOOR); return; }
    return;
  }
  // หน้าต่างถูกลากมาชน
  if(p->st!=ST_MOUTH && p->st!=ST_EAT) for(int i=0;i<n;i++){
    int a=find(old,on,p->win[i].id); if(a<0) continue;
    const PetWin *w=&p->win[i],*o=&old[a];
    double dx=w->x-o->x, dy=w->y-o->y;
    if(fabs(w->w-o->w)>1||fabs(w->h-o->h)>1) continue;
    if(hypot(dx,dy)<6) continue;
    double cy=p->y-40*SZ;
    if(inside(w,p->x,cy) && !inside(o,p->x,cy)){
      double vx=clampd(dx/dt*0.9,-950,950);
      if(fabs(vx)<160) vx = dx<0?-160:160;
      p->face = vx>0?1:-1; p->wall=0;
      fall(p,vx,-480,EV_BUMPED); return;
    }
  }
}

static void choose(Pet *p){
  double r=rnd(p);
  double nap = p->stage==AGE_NEWBORN?0.35 : p->stage==AGE_SENIOR?0.22 : p->tired?0.25 : 0.04;
  if(p->tired) nap+=0.1;
  if(rnd(p)<nap){ pet_set(p,ST_SLEEP,between(p,20,50)); p->ev=EV_SLEEP; return; }
  int climber = p->stage==AGE_NEWBORN ? 0 : p->stage==AGE_SENIOR ? r<0.15 : r<0.62;
  if(!p->onWin && climber){
    // หาขอบหน้าต่างที่กระโดดเกาะถึง
    int best=-1,bw=0,seen=0;
    for(int i=0;i<p->nwin;i++) for(int wall=-1;wall<=1;wall+=2){
      const PetWin *w=&p->win[i];
      double gy=fmin(w->y+w->h-34,FLOOR(p)-UP), need=FLOOR(p)-gy;
      if(need>380 || w->y<p->area.y+88*SZ || !side_ok(p,i,wall,gy)) continue;
      seen++; if(rnd(p)*seen<1){ best=i; bw=wall; }
    }
    if(best>=0){
      const PetWin *w=&p->win[best];
      p->plan=1; p->planWin=w->id; p->wall=0;
      p->target = bw>0 ? w->x-REACH : w->x+w->w+REACH; p->target=clampd(p->target,LEFT(p)+2,RIGHT(p)-2); p->climbTo=bw;
      p->face = p->target>p->x?1:-1; pet_set(p,ST_WALK,60); return;
    }
    if(r<0.22){
      p->plan=2; p->target = rnd(p)<0.5 ? LEFT(p)+REACH : RIGHT(p)-REACH;
      p->face = p->target>p->x?1:-1; pet_set(p,ST_WALK,60); return;
    }
  }
  if(r>0.88){ idle(p); p->face=-p->face; return; }
  p->plan=0;
  p->target=p->x+(rnd(p)<0.5?-1:1)*between(p,60,340);
  p->target=clampd(p->target,LEFT(p)+HALF,RIGHT(p)-HALF);
  p->face=p->target>p->x?1:-1;
  pet_set(p,ST_WALK,20);
}

static void start_climb(Pet *p,int wall,int win,double to){
  p->wall=wall; p->face=wall; p->onWin=win; p->climbTo=to; p->vx=p->vy=0; p->plan=0;
  pet_set(p,ST_CLIMB,0);
}

// กระโดดเกาะผนังที่ x=ex ความสูง gy: ขยับเข้าหาผนังระหว่างลอย ภาพจะได้ต่อกับท่าปีน
static void leap(Pet *p,int wall,double ex,double gy){
  double h=p->y-gy+14; if(h<20) h=20;
  p->wall=wall; p->face=wall; p->vy=-sqrt(2*GRAV*h); p->target=gy;
  p->vx=(ex-wall*45*SZ-p->x)/(-p->vy/GRAV); pet_set(p,ST_JUMP,1.5);
}

void pet_step(Pet *p,double dt){
  if(dt>0.25) dt=0.25;
  p->t+=dt; p->clock+=dt;
  switch(p->st){
  case ST_EGG: if(p->t>p->dur){ p->ev=EV_HATCH; p->vy=0; pet_set(p,ST_HAPPY,2.5);} break;   // กล่องเปิด
  case ST_DRAG: case ST_MOUTH: case ST_RIP: break;
  case ST_IDLE:
    if(p->idleSec>150){ pet_set(p,ST_SLEEP,0); p->ev=EV_SLEEP; break; }
    if(p->typing && p->t>0.8){ pet_set(p,ST_WORK,between(p,8,20)); break; }
    if(p->t>p->dur) choose(p);
    break;
  case ST_WORK: if(p->t>p->dur || (!p->typing && p->t>3)){ if(p->t>p->dur) choose(p); else idle(p);} break;
  case ST_SLEEP:
    if(p->dur>0 ? p->t>p->dur : p->idleSec<2){ p->ev=EV_WAKE; idle(p); }
    break;
  case ST_EAT: if(p->t>p->dur){ p->ev=EV_ATE; pet_set(p,ST_HAPPY,1.6);} break;
  case ST_NOPE: case ST_HAPPY: case ST_DIZZY:
    if(p->t>p->dur){ if(p->wall) fall(p,-p->wall*80,-60,EV_NONE),p->wall=0; else idle(p);} break;
  case ST_WALK: {
    static const double pace[]={0.4,1.15,1.35,1.0,0.6};
    double v = (p->plan?1.5:1)*WALK_V*pace[p->stage];
    p->x+=p->face*v*dt; p->dist+=v*dt;
    int arrived = p->face>0 ? p->x>=p->target : p->x<=p->target;
    if(p->onWin){
      int i=find(p->win,p->nwin,p->onWin);
      if(i<0 || !top_ok(p,i,p->x+p->face*22*SZ)){
        // ถึงขอบ: กลับตัว หรือกระโดดลง
        if(i>=0 && rnd(p)<0.55){ p->x-=p->face*8; p->face=-p->face; p->target=p->x+p->face*between(p,60,260);
          if(!top_ok(p,i,p->x)) fall(p,p->face*60,-150,EV_NONE); }
        else fall(p,p->face*150,-330,EV_NONE);
        break;
      }
    }
    if(p->x<LEFT(p)+2) { p->x=LEFT(p)+2; arrived=1; }
    if(p->x>RIGHT(p)-2){ p->x=RIGHT(p)-2; arrived=1; }
    if(arrived){
      if(p->plan==1){
        int i=find(p->win,p->nwin,p->planWin), wall=p->climbTo>0?1:-1;
        if(i<0){ idle(p); break; }
        const PetWin *w=&p->win[i]; double ex=wall>0?w->x:w->x+w->w, bottom=w->y+w->h;
        if(fabs(ex-p->x)>REACH+12 || ex<LEFT(p) || ex>RIGHT(p)){ idle(p); break; }
        leap(p,wall,ex,fmin(bottom-34,FLOOR(p)-UP));
      } else if(p->plan==2){
        int wall = p->x > p->area.x+p->area.w/2 ? 1 : -1;
        p->planWin=0; leap(p,wall,wall>0?RIGHT(p):LEFT(p),FLOOR(p)-UP);
      } else if(p->plan==3){ p->plan=0; pet_set(p,ST_HAPPY,2.2); }
      else idle(p);
    } else if(p->t>p->dur) idle(p);
    break; }
  case ST_JUMP: {
    p->vy+=GRAV*dt; p->y+=p->vy*dt; p->x=clampd(p->x+p->vx*dt,LEFT(p),RIGHT(p));
    int i=find(p->win,p->nwin,p->planWin);
    if(p->y<=p->target+4 || p->vy>-60){
      if(!p->planWin){ p->x = p->wall>0?RIGHT(p):LEFT(p); start_climb(p,p->wall,0,p->area.y+p->area.h*between(p,0.14,0.6)); }
      else if(i>=0 && side_ok(p,i,p->wall,p->y)){
        const PetWin *w=&p->win[i];
        p->x = p->wall>0?w->x:w->x+w->w; start_climb(p,p->wall,w->id,w->y);
      } else if(p->vy>0){ p->wall=0; fall(p,0,p->vy,EV_NONE); }
    }
    break; }
  case ST_CLIMB:
    // ปีนๆ หยุดๆ
    if(fmod(p->t,3.2)<2.5){ p->y-=CLIMB_V*dt; p->dist+=CLIMB_V*dt; }
    if(p->onWin){
      int i=find(p->win,p->nwin,p->onWin);
      if(i<0){ int w=p->wall; p->wall=0; fall(p,-w*60,0,EV_LOST_FLOOR); break; }
      const PetWin *w=&p->win[i];
      if(p->y<=w->y+6){
        double nx=p->x+p->wall*34*SZ;
        if(top_ok(p,i,nx)){ p->x=nx; p->y=w->y; p->wall=0; p->ev=EV_ON_TOP; idle(p); }
        else { int s=p->wall; p->wall=0; fall(p,-s*220,-200,EV_NONE); }
      } else if(!side_ok(p,i,p->wall,p->y)){ int s=p->wall; p->wall=0; fall(p,-s*160,-80,EV_NONE); }
    } else if(p->y<=p->climbTo){                       // ขอบจอ: ถีบตัวออกไป
      int s=p->wall; p->wall=0; p->face=-s; fall(p,-s*between(p,220,620),-260,EV_NONE);
    }
    break;
  case ST_FALL: {
    double oy=p->y;
    p->wall=0;
    p->vy+=GRAV*dt; if(p->vy>1700) p->vy=1700;
    p->x+=p->vx*dt; p->y+=p->vy*dt;
    if(p->x<LEFT(p)+HALF){ p->x=LEFT(p)+HALF; p->vx=fabs(p->vx)*0.6; }
    if(p->x>RIGHT(p)-HALF){ p->x=RIGHT(p)-HALF; p->vx=-fabs(p->vx)*0.6; }
    if(p->y<p->area.y+100*SZ && p->vy<0){ p->y=p->area.y+100*SZ; p->vy=0; }
    if(p->vy>0){
      double land=FLOOR(p); int id=0;
      for(int i=0;i<p->nwin;i++){ double ty=p->win[i].y;
        if(ty>=oy-1 && ty<=p->y && ty<land && top_ok(p,i,p->x)){ land=ty; id=p->win[i].id; } }
      if(p->y>=land){
        p->y=land; p->onWin=id;
        double impact=p->vy; p->vx=p->vy=0;
        if(impact>1350){ pet_set(p,ST_DIZZY,2.6); p->ev=EV_DIZZY; } else idle(p);
      }
    }
    break; }
  }
  if(!isfinite(p->x)||!isfinite(p->y)){ p->x=p->area.x+p->area.w/2; p->y=p->area.y+100; p->vx=p->vy=0; }
}

void pet_release(Pet *p,double vx,double vy){
  p->x=clampd(p->x,LEFT(p)+HALF,RIGHT(p)-HALF);
  p->y=clampd(p->y,p->area.y+40,FLOOR(p));
  p->wall=0; if(fabs(vx)>30) p->face=vx>0?1:-1;
  fall(p,clampd(vx,-1500,1500),clampd(vy,-1300,900),EV_NONE);
}
PetEvent pet_take_event(Pet *p){ PetEvent e=p->ev; p->ev=EV_NONE; return e; }

double pet_interval(const Pet *p){
  switch(p->st){
    case ST_FALL: case ST_JUMP: case ST_DRAG: return 1/40.0;
    case ST_WALK: case ST_CLIMB: return 1/15.0;
    case ST_SLEEP: return 1.0;
    case ST_IDLE: return 1/5.0;
    default: return 1/8.0;
  }
}
void pet_box(const Pet *p,double *l,double *t){
  if(p->wall && p->st!=ST_JUMP){ *l = p->wall>0 ? p->x-BOX+WALL : p->x-WALL; *t=p->y-BOX/2.0; }
  else { *l=p->x-BOX/2.0; *t=p->y-BOX+FOOT; }
}

int pet_goto(Pet *p,double x){
  if(p->onWin||p->wall||p->plan||!(p->st==ST_IDLE||p->st==ST_WALK)) return 0;
  x=clampd(x,LEFT(p)+HALF,RIGHT(p)-HALF);
  p->target=x; p->face = x>p->x?1:-1; p->plan=3; pet_set(p,ST_WALK,60); return 1;
}

// ---------- พันธุกรรม ----------
// ไบต์ 0 = ลายขน, บิต 8-9 = หาง, บิต 10-12 = เฉดสี, ที่เหลือ = ความสุ่มของลาย
int pet_coat(uint32_t d){ return (int)((d&0xff)%NCOAT); }
const char *pet_coat_name(uint32_t d){
  static const char *n[NCOAT]={"วิเชียรมาศ","สีสวาด","ขาวมณี","ศุภลักษณ์","แมวส้ม","สามสี","โกนจา","ลายสลิด","แมววัว"};
  return n[pet_coat(d)];
}
uint32_t pet_mix(uint32_t a,uint32_t b,uint32_t r){
  static const uint32_t gene[4]={0xff,0x300,0x1c00,0xffffe000u};
  uint32_t o=0; for(int i=0;i<4;i++) o|=((r>>i)&1?a:b)&gene[i];
  if(((r>>8)&15)==0) o=(o&~0xffu)|((r>>16)&0xff);     // กลายพันธุ์ 1 ใน 16
  return o;
}

// ---------- เลือกภาพ ----------
double pet_size(const Pet *p){ static const double z[]={0.62,0.76,0.88,1.0,0.97}; return z[p->stage]; }

void pet_pose(const Pet *p, PetPose *o){
  static const char set[]={'n','k','a','a','s'};
  static const double scale[]={0.82,1.0,0.88,1.0,0.97};      // ภาพชุดลูกแมวตัวเล็กอยู่แล้ว
  int g=p->stage, nb=g==AGE_NEWBORN; double t=p->t; PetState s=p->st;
  memset(o,0,sizeof *o); o->set=set[g]; o->scale=scale[g]; o->flip=p->face<0; o->name="sit";
  if(s==ST_EGG){ o->set='x'; o->name="box"; o->n=t>4.4; o->scale=1; o->flip=0; if(t>2) o->tilt=sin(t*14)*(t>4?0.05:0.02); return; }
  if(s==ST_RIP){ o->set='x'; o->name="rip"; o->scale=1; o->flip=0; return; }
  if(p->wall && s!=ST_JUMP){ o->wall=1; o->flip=p->wall<0; o->name="climb"; o->n=(int)(p->dist/STRIDE*6)%6; if(nb) o->set='k'; return; }
  switch(s){
    case ST_WALK: o->name="walk"; o->n=(int)(p->dist/STRIDE*12)%12; break;
    case ST_CLIMB: break;
    case ST_JUMP: o->name="fall"; o->n=0; break;
    case ST_FALL: o->name="fall"; o->n=p->vy>250; break;
    case ST_DRAG: o->name="hang"; o->n=fmod(t,0.9)>0.45; break;
    case ST_SLEEP: { static const int q[]={0,1,2,1}; o->name="curl"; o->n=q[(int)t%4]; o->fx=FX_SLEEP; break; }
    case ST_HAPPY: o->name="happy"; o->n=nb?0:(int)(t*4)%2; o->lift=g==AGE_SENIOR?0:fabs(sin(t*7))*9*pet_size(p); o->fx=FX_HEART; break;
    case ST_EAT: o->name="eat"; o->n=(int)(t*5.5)%2; break;
    case ST_MOUTH: o->name="mouth"; break;
    case ST_WORK: o->name="work"; o->n=(int)(t*5)%2; break;
    case ST_NOPE: o->name="nope"; break;
    case ST_DIZZY: o->name="nope"; o->tilt=sin(t*5)*0.06; o->fx=FX_DIZZY; break;
    default:   // นั่งพัก: หายใจช้าๆ กะพริบตา กระดิกหางเป็นพักๆ
      if(!nb && fmod(p->clock,4.3)<0.18) o->n=2;
      else if(!nb && fmod(p->clock,11)>10.2) o->n=3;
      else o->n=fmod(p->clock,3.2)<1.4;
  }
  // แรกเกิดตายังปิด เรนเดอร์ไว้เฉพาะท่าที่ใช้บ่อย ที่เหลือยืมของลูกแมว
  if(nb){ if(s==ST_WORK||s==ST_NOPE||s==ST_DIZZY){ o->name="sit"; o->n=0; }
          else if(s==ST_JUMP||s==ST_FALL||s==ST_DRAG||s==ST_SLEEP) o->set='k'; }
}
