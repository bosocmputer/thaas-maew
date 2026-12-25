#include "../src/pet.h"
#include <stdio.h>
#define R 9
#define C 16
int main(void){ static unsigned char im[R*36][C*36][3]; for(int y=0;y<R*36;y++)for(int x=0;x<C*36;x++){im[y][x][0]=110;im[y][x][1]=145;im[y][x][2]=165;}
  // 5 คอลัมน์แรก = เดินทั้ง 5 วัย, ที่เหลือ = ท่าต่างๆ
  int st[C]={2,2,2,2,2,1,1,1,1,1,4,5,9,11,12,7}, ag[C]={0,1,2,3,4,0,1,2,3,4,3,2,3,1,3,3};
  for(int r=0;r<R;r++)for(int c=0;c<C;c++){ Pet p; PetArea a={0,0,1000,700}; uint32_t dna=(uint32_t)r|((r%4)<<8)|0x4000; pet_init(&p,dna,a,0);
    p.st=(PetState)st[c]; p.stage=ag[c]; p.t=1.0; p.clock=1; p.wall=st[c]==4?1:0; if(r==8&&c==0)p.st=ST_EGG,p.t=5; if(r==8&&c==5)p.st=ST_RIP;
    uint8_t o[GRID*GRID]; float pal[NCOL][3]; pet_draw(&p,o); pet_palette(dna,pal);
    for(int y=0;y<32;y++)for(int x=0;x<32;x++) if(o[y*32+x]) for(int k=0;k<3;k++) im[r*36+2+y][c*36+2+x][k]=(unsigned char)(pal[o[y*32+x]][k]*255); }
  printf("P6 %d %d 255\n",C*36,R*36); fwrite(im,1,sizeof im,stdout); }
