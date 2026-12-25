// pet.h - สมองและร่างกายของสัตว์เลี้ยง (C ล้วน ไม่ผูกกับ macOS)
// พิกัด: หน่วย point, มุมซ้ายบนของจอหลัก = (0,0), แกน y ชี้ลง
#ifndef PET_H
#define PET_H
#include <stdint.h>

#define BOX 170            // ขนาดหน้าต่างของตัวละคร (ภาพ 340px ที่จอ Retina)
#define FOOT 7.0           // เส้นเท้าอยู่เหนือขอบล่างของภาพ
#define WALL 7.0           // ภาพปีน: ผนังอยู่ห่างจากขอบขวาของภาพ
#define MAXWIN 64
#define NCOAT 9

// ช่วงวัย
enum { AGE_NEWBORN, AGE_KITTEN, AGE_TEEN, AGE_ADULT, AGE_SENIOR };

typedef struct { int id; double x,y,w,h; } PetWin;            // เรียงจากหน้าสุดไปหลังสุด
typedef struct { double x,y,w,h; } PetArea;                    // พื้นที่จอที่เดินได้

typedef enum { ST_EGG, ST_IDLE, ST_WALK, ST_JUMP, ST_CLIMB, ST_FALL, ST_DRAG,
               ST_MOUTH, ST_EAT, ST_SLEEP, ST_DIZZY, ST_HAPPY, ST_WORK, ST_NOPE, ST_RIP } PetState;
typedef enum { EV_NONE, EV_HATCH, EV_LOST_FLOOR, EV_BUMPED, EV_DIZZY, EV_ATE,
               EV_WAKE, EV_SLEEP, EV_ON_TOP } PetEvent;

typedef struct {
  PetState st; double t, dur;          // สถานะ, เวลาที่อยู่ในสถานะ, ระยะเวลาที่ตั้งไว้
  double x,y,vx,vy;                 // จุดที่เท้าแตะพื้นผิว
  int face;                         // 1 = ขวา, -1 = ซ้าย
  int wall;                         // ตอนปีน: ผนังอยู่ด้านไหน 1 = ขวา, -1 = ซ้าย
  int onWin;                        // id หน้าต่างที่เกาะอยู่, 0 = พื้น/ขอบจอ
  double target, climbTo;
  int stage;                        // ช่วงวัย
  int plan, planWin;                // 1 = ไปปีนหน้าต่าง, 2 = ไปปีนขอบจอ, 3 = เดินไปหาเพื่อน
  double dist;                      // ระยะที่เดิน/ปีนมา ใช้เลือกเฟรมไม่ให้เท้าลื่น
  double clock; uint32_t dna, rng;
  PetArea area; PetWin win[MAXWIN]; int nwin;
  double sinceWin;
  // ข้อมูลจากภายนอก
  double idleSec; int typing, tired, hungry;
  PetEvent ev;
} Pet;

void pet_init(Pet*, uint32_t dna, PetArea, int egg);
void pet_set_windows(Pet*, const PetWin*, int n, double dt);   // เรียกเมื่ออ่านตำแหน่งหน้าต่างใหม่
void pet_step(Pet*, double dt);
void pet_set(Pet*, PetState, double dur);
void pet_release(Pet*, double vx, double vy);
PetEvent pet_take_event(Pet*);
double pet_interval(const Pet*);                            // ควรอัปเดตอีกทีในกี่วินาที
void pet_box(const Pet*, double *left, double *top);
double pet_size(const Pet*);                                // ขนาดตัวเทียบกับแมวโตเต็มวัย

// ภาพที่ต้องแสดงตอนนี้ = cats/<พันธุ์>/<set>_<name><n>.webp (เรนเดอร์จาก art/bake.py)
enum { FX_NONE, FX_HEART, FX_SLEEP, FX_DIZZY };
typedef struct {
  char set;                         // a = โต, s = แก่, k = ลูกแมว, n = แรกเกิด, x = กล่อง/ป้าย
  const char *name; int n;
  int flip, wall; double scale, lift, tilt;   // กลับซ้ายขวา, เกาะผนัง, ย่อ, ลอยขึ้น (pt), เอียง (เรเดียน)
  int fx;
} PetPose;
void pet_pose(const Pet*, PetPose*);
int  pet_goto(Pet*, double x);                              // เดินไปหาเพื่อน (คืน 0 ถ้าไม่ว่าง)
int  pet_coat(uint32_t dna);
const char *pet_coat_name(uint32_t dna);
uint32_t pet_mix(uint32_t mom, uint32_t dad, uint32_t rnd);  // DNA ลูก
#endif
