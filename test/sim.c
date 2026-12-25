// จำลอง 20 ชั่วโมงเกม พร้อมหน้าต่างที่ถูกลาก ปิด เปิด สลับ แล้วเช็กว่าไม่หลุดจอ/ไม่ค้าง
#include "../src/pet.h"
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>
int main(void){ int seen[14]={0},ev[9]={0}; long bad=0; double stuck=0,maxstuck=0,interval=0,steps=0;
 for(int g=0;g<40;g++){ srand(g); Pet p; PetArea a={g%2?-1440:0,38,1512,870}; pet_init(&p,(uint32_t)rand()*7u+g,a,1); p.stage=g/2%5;   // ครบทุกวัย (แรกเกิดปีนไม่ได้)
  PetWin w[6]; int n=4,id=10; for(int i=0;i<6;i++) w[i]=(PetWin){id++,a.x+rand()%900,60+rand()%400,400+rand()%500,250+rand()%450};
  double T=0,poll=0; PetState ls=99; stuck=0;
  while(T<1800){ double dt=pet_interval(&p); T+=dt; poll+=dt; interval+=dt; steps++;
   p.idleSec = fmod(T,600)>500?200:1; p.typing=fmod(T,300)>270;
   if(poll>0.2){ int r=rand()%400; int i=rand()%n;
     if(r<30){ w[i].x+=rand()%300-150; w[i].y+=rand()%100-50; } else if(r<32) w[i].id=id++,w[i].x=a.x+rand()%1000,w[i].y=60+rand()%500;
     else if(r<34){PetWin t=w[0];w[0]=w[i];w[i]=t;} else if(r==35) n=n>1?n-1:5; else if(r==36&&n<6)n++;
     pet_set_windows(&p,w,n,poll); poll=0; }
   if(rand()%60000==1){ pet_set(&p,ST_DRAG,0); p.wall=0;p.onWin=0; p.x+=100; p.y-=200; pet_release(&p,rand()%3000-1500,rand()%2000-1000);} 
   pet_step(&p,dt); seen[p.st]++; ev[pet_take_event(&p)]++;
   if(p.st!=ls){stuck=0;ls=p.st;} else stuck+=dt; if(stuck>maxstuck&&p.st!=ST_SLEEP)maxstuck=stuck;
   if(p.x<a.x-1||p.x>a.x+a.w+1||p.y<a.y-30||p.y>a.y+a.h+1){ if(bad++<5)printf("bad g%d st%d x%.0f y%.0f\n",g,p.st,p.x,p.y);} 
   PetPose o; pet_pose(&p,&o); if(!o.name||o.n<0||o.n>11||(o.set=='x')!=(p.st==ST_EGG)) bad++; } }
 printf("bad=%ld longest=%.0fs avg updates/s=%.1f\nstates",bad,maxstuck,steps/interval); for(int i=0;i<14;i++)printf(" %d",seen[i]); printf("\nevents"); for(int i=0;i<9;i++)printf(" %d",ev[i]); puts(""); return bad!=0; }
