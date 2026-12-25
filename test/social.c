#include "../src/social.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static int fail; 
#define CHK(c) do{ int r_=!!(c); printf("%s %s\n",r_?"ok  ":"FAIL",#c); fail|=!r_; }while(0)
static Social A,B; static double T; static int seenA[10],seenB[10], loss;
static void run(double s){ for(double e=T+s;T<e;){ T+=1; if(rand()%100>=loss) so_receive(&B,&A.me,sizeof(Packet),T); if(rand()%100>=loss) so_receive(&A,&B.me,sizeof(Packet),T); so_time(&A,T); so_time(&B,T);
  SoEvent e2; while(so_next(&A,&e2)) seenA[e2.kind]++; while(so_next(&B,&e2)) seenB[e2.kind]++; } }
#define ZERO memset(seenA,0,sizeof seenA),memset(seenB,0,sizeof seenB)
int main(int c,char**v){ (void)c;(void)v;
 for(loss=0;loss<=40;loss+=20){ printf("-- packet loss %d%%\n",loss); ZERO; srand(5); so_init(&A,1); so_init(&B,2); A.me.stage=B.me.stage=3; run(6); CHK(A.n==1&&B.n==1);
  CHK(so_visit(&A,2,T,20)); run(8); CHK(seenB[SO_GUEST_IN]==1); run(30); CHK(seenA[SO_VISIT_END]==1&&seenB[SO_GUEST_OUT]==1);
  so_visit(&A,2,T,100); run(8); so_send_home(&B,1); run(12); CHK(A.me.visiting==0&&seenA[SO_KICKED]==1&&B.me.kick==0);
  B.me.flags=F_NOGUEST; run(8); CHK(!so_visit(&A,2,T,9)); B.me.flags=0; run(8);
  A.me.stage=1; CHK(!so_propose(&A,2,T)); A.me.stage=3; run(8);
  CHK(so_propose(&A,2,T)); run(12); CHK(seenB[SO_PROPOSAL]>=1); CHK(so_accept(&B,1)); run(12); CHK(A.me.spouse==2&&B.me.spouse==1&&seenA[SO_MARRIED]==1);
  run(200); CHK(A.me.spouse==2&&B.me.spouse==1); B.me.spouse=0; B.me.life++; run(30); CHK(A.me.spouse==0&&seenA[SO_SPLIT]==1); }
 Packet p=A.me; p.id=9; memset(p.name,0xff,NAMELEN); so_receive(&B,&p,sizeof p,T); CHK(so_find(&B,9)&&!so_find(&B,9)->p.name[0]); so_receive(&B,"x",1,T);
 char o[NAMELEN]; so_name(o,"แมวส้มแมวส้มแมวส้มแมวส้มแมวส้ม"); CHK(strlen(o)%3==0&&strlen(o)<NAMELEN);
 for(int i=0;i<200000;i++){ unsigned char b[sizeof(Packet)]; for(unsigned k=0;k<sizeof b;k++)b[k]=(unsigned char)rand(); memcpy(b,"MEW1",4); so_receive(&B,b,sizeof b,T); if(i%50==0){T+=1;so_time(&B,T);} SoEvent e; while(so_next(&B,&e)); } CHK(B.n<=MAXPEER);
 printf("packet=%zu bytes\n",sizeof(Packet)); return fail; }
