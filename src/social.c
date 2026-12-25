#include "social.h"
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/types.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <net/if.h>
#include <ifaddrs.h>

#define LOST 9.0
static void emit(Social *s,SoKind k,uint64_t id){ if(s->qn<16){ s->q[s->qn].kind=k; s->q[s->qn++].id=id; } }
int so_next(Social *s,SoEvent *e){ if(!s->qn) return 0; *e=s->q[0]; s->qn--; memmove(s->q,s->q+1,sizeof(SoEvent)*(size_t)s->qn); return 1; }
Peer *so_find(Social *s,uint64_t id){ if(id) for(int i=0;i<s->n;i++) if(s->peer[i].p.id==id) return &s->peer[i]; return 0; }

void so_name(char out[NAMELEN],const char *in){
  char t[NAMELEN]; int o=0;
  for(int i=0;i<NAMELEN-1 && in[i];){
    unsigned char c=(unsigned char)in[i]; int n = c<0x80?1 : (c>>5)==6?2 : (c>>4)==14?3 : (c>>3)==30?4 : 0;
    if(!n){ i++; continue; }
    int ok = i+n<=NAMELEN-1; for(int k=1;ok&&k<n;k++) if(((unsigned char)in[i+k]&0xC0)!=0x80) ok=0;
    if(!ok){ i++; continue; }
    if(n>1 || (c>=32&&c!=127)) { if(o+n>NAMELEN-1) break; memcpy(t+o,in+i,(size_t)n); o+=n; }
    i+=n;
  }
  memset(out,0,NAMELEN); memcpy(out,t,(size_t)o);
}
void so_init(Social *s,uint64_t id){ memset(s,0,sizeof *s); memcpy(s->me.magic,"MEW1",4); s->me.id=id; s->fd=-1; }

static void drop(Social *s,int i){
  Peer x=s->peer[i]; s->peer[i]=s->peer[--s->n];
  if(x.guest) emit(s,SO_GUEST_OUT,x.p.id);
  if(s->me.kick==x.p.id) s->me.kick=0;
  if(s->me.visiting==x.p.id){ s->me.visiting=0; emit(s,SO_VISIT_END,x.p.id); }
}
static void marry(Social *s,uint64_t id){ s->me.spouse=id; s->me.propose=0; s->splitAt=0; s->nextSend=0; emit(s,SO_MARRIED,id); }

void so_receive(Social *s,const void *buf,int len,double now){
  Packet p; if(len!=(int)sizeof p) return;
  memcpy(&p,buf,sizeof p);
  if(memcmp(p.magic,"MEW1",4) || !p.id || p.id==s->me.id || p.stage>4) return;
  char nm[NAMELEN]; p.name[NAMELEN-1]=0; so_name(nm,p.name); memcpy(p.name,nm,NAMELEN);
  Peer *e=so_find(s,p.id);
  if(!e){ if(s->n>=MAXPEER) return; e=&s->peer[s->n++]; memset(e,0,sizeof *e); s->nextSend=0; }
  if(e->p.life!=p.life) e->asked=0;
  e->p=p; e->seen=now;
  uint64_t me=s->me.id;
  // แขกมา/กลับ
  int guests=0; for(int i=0;i<s->n;i++) guests+=s->peer[i].guest;
  if(p.visiting==me){
    if(!e->guest && s->me.kick!=p.id){
      if((s->me.flags&(F_NOGUEST|F_RIP)) || guests>=4) { s->me.kick=p.id; s->nextSend=0; }
      else { e->guest=1; emit(s,SO_GUEST_IN,p.id); }
    }
  } else { if(e->guest){ e->guest=0; emit(s,SO_GUEST_OUT,p.id); } if(s->me.kick==p.id) s->me.kick=0; }
  if(p.kick==me && s->me.visiting==p.id){ s->me.visiting=0; s->nextSend=0; emit(s,SO_KICKED,p.id); }
  // แต่งงาน
  int can = !s->me.spouse && s->me.stage>=3 && !(s->me.flags&F_RIP);
  if(s->me.propose==p.id && can && (p.spouse==me || p.propose==me)) marry(s,p.id);
  else if(p.propose==me && can && !e->asked && p.stage>=3){ e->asked=1; emit(s,SO_PROPOSAL,p.id); }
  if(p.propose!=me) e->asked=0;
  if(s->me.spouse==p.id){
    if(p.spouse==me || p.propose==me) s->splitAt=0;
    else if(!s->splitAt) s->splitAt=now+12;
  }
}
void so_time(Social *s,double now){
  for(int i=0;i<s->n;) if(now-s->peer[i].seen>LOST) drop(s,i); else i++;
  if(s->me.visiting && now>s->visitEnd){ uint64_t x=s->me.visiting; s->me.visiting=0; s->nextSend=0; emit(s,SO_VISIT_END,x); }
  if(s->me.propose && now>s->proposeEnd){ uint64_t x=s->me.propose; s->me.propose=0; emit(s,SO_NO_ANSWER,x); }
  if(s->splitAt && now>s->splitAt){ uint64_t x=s->me.spouse; s->splitAt=0; s->me.spouse=0; if(x) emit(s,SO_SPLIT,x); }
}
int so_visit(Social *s,uint64_t id,double now,double secs){ Peer *e=so_find(s,id); if(!e||s->me.visiting||(e->p.flags&(F_NOGUEST|F_RIP))) return 0;
  s->me.visiting=id; s->visitEnd=now+secs; s->nextSend=0; return 1; }
void so_come_home(Social *s){ uint64_t x=s->me.visiting; if(x){ s->me.visiting=0; s->nextSend=0; emit(s,SO_VISIT_END,x);} }
int so_propose(Social *s,uint64_t id,double now){ Peer *e=so_find(s,id);
  if(!e||s->me.spouse||e->p.spouse||s->me.stage<3||e->p.stage<3||(e->p.flags&F_RIP)) return 0;
  s->me.propose=id; s->proposeEnd=now+300; s->nextSend=0;
  if(e->p.propose==s->me.id) marry(s,id);
  return 1; }
int so_accept(Social *s,uint64_t id){ Peer *e=so_find(s,id); if(!e||s->me.spouse||s->me.stage<3||e->p.propose!=s->me.id) return 0; marry(s,id); return 1; }
void so_send_home(Social *s,uint64_t id){ Peer *e=so_find(s,id); if(e&&e->guest){ e->guest=0; s->me.kick=id; s->nextSend=0; emit(s,SO_GUEST_OUT,id);} }

int so_open(Social *s){
  if(s->fd>=0) return 1;
  int fd=socket(AF_INET,SOCK_DGRAM,0), on=1; if(fd<0) return 0;
  setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&on,sizeof on);
#ifdef SO_REUSEPORT
  setsockopt(fd,SOL_SOCKET,SO_REUSEPORT,&on,sizeof on);
#endif
  setsockopt(fd,SOL_SOCKET,SO_BROADCAST,&on,sizeof on);
  struct sockaddr_in a; memset(&a,0,sizeof a); a.sin_family=AF_INET; a.sin_port=htons(SOCIAL_PORT); a.sin_addr.s_addr=htonl(INADDR_ANY);
  if(bind(fd,(struct sockaddr*)&a,sizeof a)<0){ close(fd); return 0; }
  fcntl(fd,F_SETFL,O_NONBLOCK); s->fd=fd; s->nextSend=0; return 1;
}
void so_close(Social *s){ if(s->fd>=0) close(s->fd); s->fd=-1; while(s->n) drop(s,0); s->me.visiting=s->me.propose=s->me.kick=0; }
static void send_all(Social *s){
  struct ifaddrs *l,*i; if(getifaddrs(&l)) return;
  for(i=l;i;i=i->ifa_next) if(i->ifa_addr && i->ifa_addr->sa_family==AF_INET && (i->ifa_flags&IFF_UP) && (i->ifa_flags&IFF_BROADCAST) && i->ifa_broadaddr){
    struct sockaddr_in a; memcpy(&a,i->ifa_broadaddr,sizeof a); a.sin_port=htons(SOCIAL_PORT);
    sendto(s->fd,&s->me,sizeof s->me,0,(struct sockaddr*)&a,sizeof a); }
  freeifaddrs(l);
}
void so_poll(Social *s,double now){
  if(s->fd<0) return;
  unsigned char b[512]; for(int k=0;k<64;k++){ ssize_t n=recv(s->fd,b,sizeof b,0); if(n<0) break; so_receive(s,b,(int)n,now); }
  so_time(s,now);
  if(now>=s->nextSend){ s->nextSend=now+2; send_all(s); }
}
