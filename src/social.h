// social.h - แมวคุยกันใน LAN ผ่าน UDP broadcast (ไม่มีเซิร์ฟเวอร์กลาง)
// ทุกเครื่องประกาศ "สถานะ" ของตัวเองซ้ำๆ แพ็กเก็ตหายบ้างก็ไม่เพี้ยน
// ส่งเฉพาะข้อมูลแมวใน Packet นี้เท่านั้น ไม่มีไฟล์หรือข้อมูลการใช้เครื่อง
#ifndef SOCIAL_H
#define SOCIAL_H
#include <stdint.h>
#define SOCIAL_PORT 47831
#define MAXPEER 32
#define NAMELEN 48
enum { F_NOGUEST=1, F_RIP=2 };
typedef struct __attribute__((packed)) {
  char magic[4]; uint64_t id; uint32_t life, dna; uint8_t stage, flags;
  uint64_t visiting, propose, spouse, kick; char name[NAMELEN];
} Packet;
typedef struct { Packet p; double seen; int guest, asked; } Peer;
typedef enum { SO_NONE, SO_GUEST_IN, SO_GUEST_OUT, SO_VISIT_END, SO_KICKED, SO_PROPOSAL, SO_MARRIED, SO_SPLIT, SO_NO_ANSWER } SoKind;
typedef struct { SoKind kind; uint64_t id; } SoEvent;
typedef struct {
  Packet me; Peer peer[MAXPEER]; int n;
  double visitEnd, proposeEnd, splitAt, nextSend; int fd;
  SoEvent q[16]; int qn;
} Social;
void so_init(Social*, uint64_t id);
int  so_open(Social*);                 // 1 = สำเร็จ
void so_close(Social*);
void so_poll(Social*, double now);     // รับ + ส่ง + จัดการเวลา
void so_receive(Social*, const void *buf, int len, double now);   // แยกไว้ให้ทดสอบ
void so_time(Social*, double now);
int  so_next(Social*, SoEvent*);
Peer *so_find(Social*, uint64_t id);
int  so_visit(Social*, uint64_t id, double now, double secs);
void so_come_home(Social*);
int  so_propose(Social*, uint64_t id, double now);
int  so_accept(Social*, uint64_t id);
void so_send_home(Social*, uint64_t id);
void so_name(char out[NAMELEN], const char *in);   // ตัดชื่อให้ปลอดภัยและไม่ขาดกลางตัวอักษร
#endif
