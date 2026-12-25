// main.m - ทาสแมว: ชั้นที่คุยกับ macOS (หน้าต่าง เมาส์ ไฟล์ เมนู)
#import <Cocoa/Cocoa.h>
#import <sys/resource.h>
#include <math.h>
#include "pet.h"
#include "social.h"
#ifdef __APPLE__
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#import <mach/mach.h>
#endif

#if __has_feature(objc_arc)
#define KEEP(x) (x)
#else
#define KEEP(x) [(x) retain]   // เฉพาะตอนทดสอบบน GNUstep
#endif

#ifndef __APPLE__   // ชื่อเก่าของ API เดียวกัน (ใช้ตอนทดสอบเท่านั้น)
#define NSBezelStyleRounded NSRoundedBezelStyle
#define NSBitmapImageFileTypePNG NSPNGFileType
#endif

@class App;
static double primaryHeight(void){ return NSHeight([[[NSScreen screens] objectAtIndex:0] frame]); }
static double now(void){ return [NSDate timeIntervalSinceReferenceDate]; }

// ---------- กล่องคำพูด ----------
@interface BubbleView : NSView { NSString *text; NSDictionary *attrs; }
- (NSSize)setText:(NSString*)t;
@end
@implementation BubbleView
- (NSSize)setText:(NSString*)t {
  text=[t copy];
  attrs=[[NSDictionary alloc] initWithObjectsAndKeys:[NSFont systemFontOfSize:13],NSFontAttributeName,
         [NSColor colorWithDeviceRed:0.15 green:0.13 blue:0.2 alpha:1],NSForegroundColorAttributeName,nil];
  [self setNeedsDisplay:YES];
  NSSize s=[text sizeWithAttributes:attrs];
  return NSMakeSize(ceil(s.width)+22,ceil(s.height)+12);
}
- (void)drawRect:(NSRect)r {
  [[NSColor clearColor] set]; NSRectFill([self bounds]);
  NSBezierPath *p=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect([self bounds],1.5,1.5) xRadius:9 yRadius:9];
  [[NSColor whiteColor] set]; [p fill];
  [[NSColor colorWithDeviceRed:0.15 green:0.13 blue:0.2 alpha:1] set]; [p setLineWidth:2]; [p stroke];
  [text drawAtPoint:NSMakePoint(11,6) withAttributes:attrs];
}
@end

// ---------- ตัวสัตว์เลี้ยง ----------
@interface PetView : NSView {
  @public uint8_t px[GRID*GRID]; NSColor *pal[NCOL]; App *app; Pet *guest;   // guest = NULL คือแมวของเราเอง
}
- (void)loadPalette:(uint32_t)dna;
- (void)paintAt:(NSPoint)o scale:(int)k;
@end

// แมวของเพื่อนที่มาเที่ยว
@interface Guest : NSObject { @public Pet pet; NSPanel *win; PetView *view; uint64_t id; }
@end
@implementation Guest
@end

// การ์ดชีวิต
@interface CardView : NSView { @public PetView *sprite; NSString *title,*sub; NSArray *rows; }
@end

@interface App : NSObject <NSApplicationDelegate,NSMenuDelegate> {
  @public
  Pet pet; NSPanel *win,*bub; PetView *view; BubbleView *bview; NSStatusItem *item; NSMenu *menu;
  double last,lastPoll,lastSlow,fastUntil,bubUntil,started,fullness,fedAt,nextChat;
  BOOL hiddenByUser, grabbing, dead, fast, lan; int eaten,snacks,pets,falls,bumps,climbs,throws,visits,hosted,gen;
  double age,lifespan,ageT,nextMeet; uint32_t spouseDNA; NSString *name,*spouseName; NSWindow *card;
  Social so; NSMutableArray *guests; uint64_t proposer;
  NSPoint grabOff,lastMouse; double lastMouseT,mvx,mvy,rub,rubT;
  NSMutableArray *belly;     // คู่ [ที่เดิม, ที่อยู่ในถังขยะ]
}
- (void)tick:(NSTimer*)t;
- (void)say:(NSString*)s;
- (void)grabStart; - (void)grabMove; - (void)grabEnd;
- (void)rubBy:(double)d;
- (void)mouthOpen; - (void)mouthClose; - (void)feedFiles:(NSArray*)paths;
- (void)showCard:(id)s; - (void)placeWindow;
@end

@implementation PetView
- (void)loadPalette:(uint32_t)dna {
  float c[NCOL][3]; pet_palette(dna,c);
  for(int i=0;i<NCOL;i++) pal[i]=KEEP([NSColor colorWithDeviceRed:c[i][0] green:c[i][1] blue:c[i][2] alpha:1]);
  [self setNeedsDisplay:YES];
}
- (BOOL)isOpaque { return NO; }
- (BOOL)acceptsFirstMouse:(NSEvent*)e { return YES; }
- (void)drawRect:(NSRect)r { [[NSColor clearColor] set]; NSRectFill([self bounds]); [self paintAt:NSZeroPoint scale:PX]; }
- (void)paintAt:(NSPoint)o scale:(int)k {
  for(int y=0;y<GRID;y++) for(int x=0;x<GRID;){
    int c=px[y*GRID+x], n=1; while(x+n<GRID && px[y*GRID+x+n]==c) n++;
    if(c){ [pal[c] set]; NSRectFill(NSMakeRect(o.x+x*k,o.y+(GRID-1-y)*k,n*k,k)); }
    x+=n;
  }
}
- (void)mouseDown:(NSEvent*)e { if(guest){ if(guest->st==ST_IDLE||guest->st==ST_WALK) pet_set(guest,ST_HAPPY,1.5); } else [app grabStart]; }
- (void)mouseDragged:(NSEvent*)e { if(!guest) [app grabMove]; }
- (void)mouseUp:(NSEvent*)e { if(!guest) [app grabEnd]; }
- (void)rightMouseDown:(NSEvent*)e { [NSMenu popUpContextMenu:app->menu withEvent:e forView:self]; }
- (void)mouseMoved:(NSEvent*)e { if(!guest) [app rubBy:hypot([e deltaX],[e deltaY])]; }

- (NSArray*)files:(id<NSDraggingInfo>)i {
#ifdef __APPLE__
  NSArray *u=[[i draggingPasteboard] readObjectsForClasses:@[[NSURL class]] options:@{NSPasteboardURLReadingFileURLsOnlyKey:@YES}];
  NSMutableArray *a=[NSMutableArray array];
  for(NSURL *x in u) if([x path]) [a addObject:[[x filePathURL] path] ?: [x path]];
  return a;
#else
  return [[i draggingPasteboard] propertyListForType:NSFilenamesPboardType];
#endif
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)i {
  if([[self files:i] count]==0) return NSDragOperationNone;
  [app mouthOpen];
  return [self draggingUpdated:i];
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)i {
  NSDragOperation m=[i draggingSourceOperationMask];
  return (m & NSDragOperationGeneric) ? NSDragOperationGeneric : (m & NSDragOperationCopy);
}
- (void)draggingExited:(id<NSDraggingInfo>)i { [app mouthClose]; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)i {
  NSArray *f=[self files:i]; if([f count]==0){ [app mouthClose]; return NO; }
  // รอให้การลากจบก่อน แล้วค่อยถาม/เคี้ยว
  [app performSelector:@selector(feedFiles:) withObject:f afterDelay:0.05];
  return YES;
}
@end

@implementation CardView
- (void)text:(NSString*)t at:(double)y size:(double)z bold:(BOOL)b color:(NSColor*)c {
  NSDictionary *a=[NSDictionary dictionaryWithObjectsAndKeys:b?[NSFont boldSystemFontOfSize:z]:[NSFont systemFontOfSize:z],NSFontAttributeName,c,NSForegroundColorAttributeName,nil];
  NSSize s=[t sizeWithAttributes:a]; [t drawAtPoint:NSMakePoint((NSWidth([self bounds])-s.width)/2,y) withAttributes:a];
}
- (void)drawRect:(NSRect)r {
  NSColor *ink=[NSColor colorWithDeviceRed:0.2 green:0.16 blue:0.24 alpha:1], *soft=[NSColor colorWithDeviceRed:0.48 green:0.42 blue:0.5 alpha:1];
  NSRect b=[self bounds]; double H=NSHeight(b);
  [[NSColor colorWithDeviceRed:1 green:0.96 blue:0.9 alpha:1] set]; NSRectFill(b);
  [[NSColor colorWithDeviceRed:0.98 green:0.86 blue:0.76 alpha:1] set]; NSRectFill(NSMakeRect(0,H-168,NSWidth(b),168));
  [sprite paintAt:NSMakePoint((NSWidth(b)-GRID*5)/2,H-168) scale:5];
  [self text:title at:H-208 size:22 bold:YES color:ink];
  [self text:sub at:H-232 size:13 bold:NO color:soft];
  for(int i=0;i<(int)[rows count];i++) [self text:[rows objectAtIndex:(NSUInteger)i] at:H-266-i*23 size:14 bold:NO color:ink];
}
@end

static NSString *U(const char *c){ return [NSString stringWithUTF8String:c]; }
static const char *STAGE[]={"แรกเกิด","ลูกแมว","วัยรุ่น","โตเต็มวัย","สูงวัย"};
static const double STAGE_AT[]={0,1,4,9,22};      // เริ่มแต่ละวัยเมื่ออายุกี่วัน
#define FAST_X 8640.0                             // โหมดทดสอบ: 1 วันแมว = 10 วินาที
static int stageOf(double age){ int s=0; for(int i=1;i<5;i++) if(age>=STAGE_AT[i]) s=i; return s; }
static NSString *nameFor(uint32_t dna){
  NSArray *n=[NSArray arrayWithObjects:@"ถุงทอง",@"โมจิ",@"ข้าวปั้น",@"หมูหยอง",@"ชาเย็น",@"ปุยฝ้าย",@"ทองหยอด",@"กะทิ",@"บุญมี",@"เฉาก๊วย",@"ลูกชุบ",@"มะลิ",nil];
  return [n objectAtIndex:(dna>>13)%[n count]];
}

static NSString *pick(NSArray *a){ return [a objectAtIndex:(NSUInteger)(rand()%(int)[a count])]; }

static NSString *flavour(NSString *path){
  NSString *e=[[path pathExtension] lowercaseString];
  if([@[@"png",@"jpg",@"jpeg",@"gif",@"heic",@"webp",@"svg",@"psd"] containsObject:e]) return pick(@[@"หวานเจี๊ยบ! รูปภาพนี่ของหวานชัดๆ",@"อื้อหือ สีสันอร่อยมาก"]);
  if([@[@"pdf"] containsObject:e]) return pick(@[@"แค่กๆ PDF ฝืดคอจัง",@"PDF... เคี้ยวเหมือนกระดาษแข็ง"]);
  if([@[@"xls",@"xlsx",@"csv",@"numbers"] containsObject:e]) return pick(@[@"กรุบๆ เป็นช่องๆ เลย",@"อันนี้รสตัวเลข เค็มๆ"]);
  if([@[@"doc",@"docx",@"txt",@"md",@"pages",@"rtf"] containsObject:e]) return pick(@[@"ตัวหนังสือนุ่มดี",@"อ่านไม่ออก แต่อร่อย"]);
  if([@[@"zip",@"rar",@"7z",@"gz",@"dmg",@"pkg",@"iso"] containsObject:e]) return pick(@[@"แน่นท้องมาก! ข้างในอัดอะไรมา",@"อิ่มไปถึงพรุ่งนี้เลย"]);
  if([@[@"mp3",@"wav",@"m4a",@"flac",@"mp4",@"mov",@"mkv"] containsObject:e]) return pick(@[@"ซู่ซ่า! เต้นอยู่ในปากเลย",@"เคี้ยวแล้วมีเสียงเพลง"]);
  if([@[@"js",@"ts",@"py",@"go",@"dart",@"java",@"cs",@"c",@"swift",@"json",@"vue",@"html",@"css",@"sql"] containsObject:e]) return pick(@[@"เผ็ด! มีบั๊กปนมาด้วยใช่ไหม",@"โค้ดกรอบดี ขอเพิ่ม semicolon"]);
  return pick(@[@"ง่ำๆ รสแปลกดี",@"นี่ไฟล์อะไรเนี่ย อร่อยเฉยเลย",@"หมดแล้ว ขออีก!"]);
}

@implementation App
- (NSUserDefaults*)d { return [NSUserDefaults standardUserDefaults]; }
- (double)food { double h=(now()-fedAt)/3600; if(h<0) h=0; double f=fullness-h*5; return f<0?0:f; }
- (void)addFood:(double)v { fullness=fmin(100,[self food]+v); fedAt=now(); [self save]; }
- (NSArray*)statKeys { return [NSArray arrayWithObjects:@"eaten",@"snacks",@"pets",@"falls",@"bumps",@"climbs",@"throws",@"visits",@"hosted",@"gen",nil]; }
- (int*)stat:(int)i { int *p[]={&eaten,&snacks,&pets,&falls,&bumps,&climbs,&throws,&visits,&hosted,&gen}; return p[i]; }
- (void)save {
  NSUserDefaults *d=[self d]; NSArray *k=[self statKeys];
  for(int i=0;i<(int)[k count];i++) [d setInteger:*[self stat:i] forKey:[k objectAtIndex:(NSUInteger)i]];
  [d setObject:[NSString stringWithFormat:@"%08X",pet.dna] forKey:@"dna"];
  [d setObject:name forKey:@"name"]; [d setObject:spouseName?spouseName:@"" forKey:@"spouseName"];
  [d setObject:[NSString stringWithFormat:@"%llu",(unsigned long long)so.me.spouse] forKey:@"spouse"];
  [d setObject:[NSString stringWithFormat:@"%llu",(unsigned long long)so.me.id] forKey:@"id"];
  [d setInteger:(NSInteger)spouseDNA forKey:@"spouseDNA"];
  [d setDouble:fullness forKey:@"fullness"]; [d setDouble:fedAt forKey:@"fedAt"]; [d setDouble:now() forKey:@"seen"];
  [d setDouble:age forKey:@"age"]; [d setDouble:lifespan forKey:@"lifespan"];
  [d setBool:dead forKey:@"dead"]; [d setBool:lan forKey:@"lan"];
}
- (void)load {
  NSUserDefaults *d=[self d]; NSArray *k=[self statKeys];
  for(int i=0;i<(int)[k count];i++) *[self stat:i]=(int)[d integerForKey:[k objectAtIndex:(NSUInteger)i]];
  name=[[d stringForKey:@"name"] copy]; spouseName=[[d stringForKey:@"spouseName"] copy]; if([spouseName length]==0) spouseName=nil;
  spouseDNA=(uint32_t)[d integerForKey:@"spouseDNA"];
  fullness=[d doubleForKey:@"fullness"]; fedAt=[d doubleForKey:@"fedAt"]; age=[d doubleForKey:@"age"]; lifespan=[d doubleForKey:@"lifespan"];
  dead=[d boolForKey:@"dead"]; lan=[d boolForKey:@"lan"];
  so.me.spouse=strtoull([[d stringForKey:@"spouse"] UTF8String]?:"0",NULL,10);
  // เวลาผ่านไปตอนปิดเครื่องด้วย แต่จะไม่ตายลับหลังเรา: เหลือเวลาให้ลาอย่างน้อยครึ่งชั่วโมง
  double gap=(now()-[d doubleForKey:@"seen"])/86400; if(gap<0) gap=0;
  if(!dead) age=fmax(age,fmin(age+gap,lifespan-0.02));
}
- (void)sync {      // สถานะที่ประกาศให้เพื่อนใน LAN เห็น
  so.me.dna=pet.dna; so.me.stage=(uint8_t)pet.stage; so.me.life=(uint32_t)gen;
  so.me.flags=(uint8_t)((hiddenByUser?F_NOGUEST:0)|(dead?F_RIP:0)); so_name(so.me.name,[name UTF8String]);
}

- (NSScreen*)screenAt:(double)x y:(double)y {
  NSPoint p=NSMakePoint(x,primaryHeight()-y+8);
  for(NSScreen *s in [NSScreen screens]) if(NSPointInRect(p,[s frame])) return s;
  return [[NSScreen screens] objectAtIndex:0];
}
- (PetArea)areaOf:(NSScreen*)s {
  NSRect f=[s visibleFrame];
  PetArea a={ NSMinX(f), primaryHeight()-NSMaxY(f), NSWidth(f), NSHeight(f) }; return a;
}

- (NSPanel*)panel:(NSRect)r {
  NSPanel *w=[[NSPanel alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel
                                          backing:NSBackingStoreBuffered defer:NO];
  [w setOpaque:NO]; [w setBackgroundColor:[NSColor clearColor]]; [w setHasShadow:NO];
  [w setLevel:NSFloatingWindowLevel]; [w setHidesOnDeactivate:NO]; [w setReleasedWhenClosed:NO];
#ifdef __APPLE__
  // ไปทุก Space แต่ไม่ตามเข้าแอปเต็มจอ จะได้ไม่กวนตอนประชุมหรือดูหนัง
  [w setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|
     NSWindowCollectionBehaviorIgnoresCycle|NSWindowCollectionBehaviorFullScreenNone];
#endif
  return w;
}

- (void)applicationDidFinishLaunching:(NSNotification*)n {
  srand((unsigned)time(NULL)); started=now();
  belly=[[NSMutableArray alloc] init];
  guests=[[NSMutableArray alloc] init];
  NSUserDefaults *d=[self d];
  uint64_t me=strtoull([[d stringForKey:@"id"] UTF8String]?:"0",NULL,10);
  while(!me) me=((uint64_t)arc4random()<<32)|arc4random();
  so_init(&so,me);
  NSString *s=[d stringForKey:@"dna"]; unsigned dna=0; BOOL egg=NO;
  if(!s || ![[NSScanner scannerWithString:s] scanHexInt:&dna]){ dna=[self newDNA]; egg=YES; [self newLife:dna]; gen=1; }
  else { [self load]; if(!name) name=[nameFor(dna) copy]; if(lifespan<1) lifespan=30; }
  double away=[d doubleForKey:@"seen"]>0?(now()-[d doubleForKey:@"seen"])/3600:0;

  win=[self panel:NSMakeRect(0,0,BOX,BOX)];
  view=[[PetView alloc] initWithFrame:NSMakeRect(0,0,BOX,BOX)]; view->app=self;
  [win setContentView:view];
#ifdef __APPLE__
  [view registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
  [view addTrackingArea:[[NSTrackingArea alloc] initWithRect:[view bounds]
     options:NSTrackingMouseMoved|NSTrackingActiveAlways|NSTrackingInVisibleRect owner:view userInfo:nil]];
#else
  [view registerForDraggedTypes:[NSArray arrayWithObject:NSFilenamesPboardType]];
#endif
  bub=[self panel:NSMakeRect(0,0,10,10)]; bview=[[BubbleView alloc] initWithFrame:NSMakeRect(0,0,10,10)];
  [bub setContentView:bview]; [bub setIgnoresMouseEvents:YES];

  menu=[[NSMenu alloc] initWithTitle:@"ทาสแมว"]; [menu setDelegate:self]; [menu setAutoenablesItems:NO]; [self menuNeedsUpdate:menu];
  item=KEEP([[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength]);
#ifdef __APPLE__
  item.button.title=@"🐾";
#endif
  [item setMenu:menu];

  pet_init(&pet,dna,[self areaOf:[[NSScreen screens] objectAtIndex:0]],egg);
  [view loadPalette:dna]; pet.stage=stageOf(age);
  if(dead) [self tomb];
  [self save]; [self sync]; if(lan && !so_open(&so)) lan=NO;
  last=lastPoll=ageT=now(); nextChat=now()+90;
  [win orderFrontRegardless];
  if(!egg && !dead && away>8) [self say:@"หายไปไหนมา เมี้ยว! คิดถึงนะ"];
  [self tick:nil];
}
- (void)newLife:(uint32_t)dna {
  eaten=snacks=pets=falls=bumps=climbs=throws=visits=hosted=0;
  age=0; lifespan=28+rand()%5; dead=NO; fullness=60; fedAt=now(); name=[nameFor(dna) copy];
  spouseName=nil; spouseDNA=0; so.me.spouse=0; so.me.propose=0; proposer=0;
}
- (void)tomb { pet.wall=0; pet.onWin=0; pet.plan=0; pet.vx=pet.vy=0; pet.face=1; pet.y=pet.area.y+pet.area.h; pet_set(&pet,ST_RIP,0); }
- (uint32_t)newDNA { return ((uint32_t)rand()<<17) ^ ((uint32_t)rand()<<3) ^ (uint32_t)rand(); }

// ---------- อ่านสภาพแวดล้อม ----------
- (void)pollWindows:(double)dt {
  PetWin w[MAXWIN]; int n=0;
#ifdef __APPLE__
  // ใช้แค่ตำแหน่งและขนาด ไม่อ่านชื่อหรือเนื้อหาในหน้าต่าง จึงไม่ต้องขอสิทธิ์บันทึกหน้าจอ
  NSArray *l=(__bridge_transfer NSArray*)CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly|kCGWindowListExcludeDesktopElements,kCGNullWindowID);
  int me=[[NSProcessInfo processInfo] processIdentifier];
  for(NSDictionary *i in l){
    if(n>=MAXWIN) break;
    if([i[(__bridge NSString*)kCGWindowLayer] intValue]!=0) continue;
    if([i[(__bridge NSString*)kCGWindowOwnerPID] intValue]==me) continue;
    NSNumber *al=i[(__bridge NSString*)kCGWindowAlpha]; if(al && [al doubleValue]<0.1) continue;
    CGRect r; NSDictionary *b=i[(__bridge NSString*)kCGWindowBounds];
    if(!b || !CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)b,&r)) continue;
    if(r.size.width<140||r.size.height<80) continue;
    w[n].id=[i[(__bridge NSString*)kCGWindowNumber] intValue];
    w[n].x=r.origin.x; w[n].y=r.origin.y; w[n].w=r.size.width; w[n].h=r.size.height; n++;
  }
#endif
  // มีหน้าต่างกำลังขยับ -> อ่านถี่ขึ้นชั่วคราว
  for(int i=0;i<n;i++) for(int j=0;j<pet.nwin;j++) if(w[i].id==pet.win[j].id && (w[i].x!=pet.win[j].x||w[i].y!=pet.win[j].y)) fastUntil=now()+0.8;
  pet_set_windows(&pet,w,n,dt);
  for(Guest *g in guests) pet_set_windows(&g->pet,w,n,dt);

  if(!grabbing){
    PetArea a=[self areaOf:[self screenAt:pet.x y:pet.y-10]];
    if(fabs(a.x-pet.area.x)+fabs(a.y-pet.area.y)+fabs(a.w-pet.area.w)+fabs(a.h-pet.area.h)>1){
      pet.area=a; if(pet.st==ST_EGG||pet.st==ST_RIP){ pet.y=a.y+a.h; pet.x=a.x+a.w/2; } else pet_release(&pet,0,0);
    }
  }
}
- (void)pollSlow {
#ifdef __APPLE__
  // รู้แค่ "ผ่านไปกี่วินาทีตั้งแต่กดครั้งล่าสุด" ไม่รู้ว่ากดปุ่มอะไร
  pet.idleSec=CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGAnyInputEventType);
  pet.typing=CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGEventKeyDown)<2.0;
#endif
  pet.hungry=[self food]<25;
  for(Guest *g in guests){ g->pet.idleSec=0; g->pet.tired=pet.tired; }
  [self grow];
  static int k=0; if(k++%60) return;
  int h=(int)[[[NSCalendar currentCalendar] components:NSCalendarUnitHour fromDate:[NSDate date]] hour];
  int low=0;
#ifdef __APPLE__
  CFTypeRef info=IOPSCopyPowerSourcesInfo();
  if(info){ CFArrayRef ps=IOPSCopyPowerSourcesList(info);
    if(ps){ for(CFIndex i=0;i<CFArrayGetCount(ps);i++){
        NSDictionary *s=(__bridge NSDictionary*)IOPSGetPowerSourceDescription(info,CFArrayGetValueAtIndex(ps,i));
        if([s[@kIOPSPowerSourceStateKey] isEqual:@kIOPSBatteryPowerValue] && [s[@kIOPSCurrentCapacityKey] intValue]<=20) low=1; }
      CFRelease(ps); }
    CFRelease(info); }
  if([[NSProcessInfo processInfo] thermalState]>=NSProcessInfoThermalStateSerious) [self say:@"ร้อนจัง เครื่องทำงานหนักไปไหม"];
#endif
  if(low && !pet.tired) [self say:@"แบตจะหมดแล้ว... ง่วง..."];
  pet.tired = low || h>=23 || h<5;
}

- (void)chatter {
  if(now()<nextChat || pet.st!=ST_IDLE) return;
  nextChat=now()+240+rand()%300;
  int h=(int)[[[NSCalendar currentCalendar] components:NSCalendarUnitHour fromDate:[NSDate date]] hour];
  if(pet.hungry) [self say:pick(@[@"หิวแล้ว มีไฟล์ขยะไหม",@"ท้องร้องจ๊อกๆ"])];
  else if(h>=23||h<5) [self say:pick(@[@"ดึกแล้วนะ นอนกันเถอะ",@"หาววว ยังไม่นอนอีกเหรอ"])];
  else [self say:pick(@[@"พักสายตาหน่อยไหม",@"ดื่มน้ำหรือยัง",@"วันนี้เก่งมากเลย",@"หน้าต่างนั้นน่าปีนจัง"])];
}

- (void)handleEvent:(PetEvent)e {
  if(e==EV_LOST_FLOOR||e==EV_DIZZY) falls++;
  if(e==EV_BUMPED) bumps++;
  if(e==EV_ON_TOP) climbs++;
  switch(e){
    case EV_HATCH: [self say:[NSString stringWithFormat:@"เมี้ยว! หนูชื่อ%@",name]]; break;
    case EV_LOST_FLOOR: [self say:pick(@[@"เฮ้ย! พื้นหาย!",@"ว้ากกก",@"ปิดทำไมมม"])]; break;
    case EV_BUMPED: [self say:pick(@[@"โอ๊ย! ขับรถดูทางด้วย",@"ปลิวแล้วววว",@"ชนฉันทำไม!"])]; break;
    case EV_DIZZY: [self say:pick(@[@"ดาวเต็มเลย...",@"มึนนน"])]; break;
    case EV_ON_TOP: if(rand()%3==0) [self say:pick(@[@"ถึงยอดแล้ว!",@"วิวดีจัง"])]; break;
    case EV_WAKE: if(rand()%2) [self say:pick(@[@"อ้าว มาแล้วเหรอ",@"หลับไปแป๊บเดียวเอง"])]; break;
    default: break;
  }
}

// ---------- โตขึ้น แก่ลง จากไป เกิดใหม่ ----------
- (void)grow {
  double t=now(); if(!dead && pet.st!=ST_EGG) age+=fmax(0,t-ageT)/86400*(fast?FAST_X:1); ageT=t;
  if(dead||pet.st==ST_EGG) return;
  int g=stageOf(age);
  if(g!=pet.stage){ pet.stage=g; [self save];
    NSArray *w=[NSArray arrayWithObjects:@"",@"ลืมตาแล้ว! โลกกว้างจัง",@"หนูโตแล้วนะ อย่ามาสั่ง",@"เป็นหนุ่มเป็นสาวแล้ว หาคู่ให้หน่อย",@"เริ่มปวดหลัง... ขอนอนเยอะหน่อยนะ",nil];
    [self say:[w objectAtIndex:(NSUInteger)g]]; }
  if(age>=lifespan && !so.me.visiting && !grabbing && (pet.st==ST_IDLE||pet.st==ST_WALK||pet.st==ST_SLEEP||pet.st==ST_WORK)){
    dead=YES; so.me.spouse=0; so.me.propose=0; [self tomb]; [self save]; [self sync];
    [self say:@"ขอบคุณที่เป็นทาสที่ดีนะ"];
    [self performSelector:@selector(showCard:) withObject:nil afterDelay:3.5];
  }
}
- (NSString*)persona {
  double v[]={eaten*1.0+snacks*0.3,climbs*0.5,pets*0.4,falls*0.4+throws*0.6+bumps*0.4,(visits+hosted)*2.0};
  NSArray *n=[NSArray arrayWithObjects:@"ถังขยะเดินได้",@"นักปีนหน้าต่าง",@"ขวัญใจทาส",@"นักบินไร้ปีก",@"แมวสังคมจัด",nil];
  int b=-1; double m=2; for(int i=0;i<5;i++) if(v[i]>m){ m=v[i]; b=i; }
  return b<0?@"แมวบ้านผู้สงบ":[n objectAtIndex:(NSUInteger)b];
}
- (void)rebirth:(id)s {
  if(!dead) return;
  uint32_t dna = spouseName ? pet_mix(pet.dna,spouseDNA,arc4random()) : [self newDNA];
  BOOL kid = spouseName!=nil; int g=gen+1; PetArea a=pet.area;
  [self newLife:dna]; gen=g; pet_init(&pet,dna,a,1); pet.stage=0; [view loadPalette:dna]; ageT=now();
  [self save]; [self sync]; [card orderOut:nil];
  if(kid) [self say:@"ลูกได้ลายขนจากพ่อแม่ทั้งคู่!"];
}
- (void)showCard:(id)sender {
  const int W=340,H=512;
  CardView *v=[[CardView alloc] initWithFrame:NSMakeRect(0,52,W,H-52)];
  v->sprite=[[PetView alloc] initWithFrame:NSMakeRect(0,0,BOX,BOX)]; [v->sprite loadPalette:pet.dna];
  Pet pose=pet; pose.wall=0; pose.face=1; if(!dead){ pose.st=ST_HAPPY; pose.t=0.7; } pet_draw(&pose,v->sprite->px);
  v->title=[[NSString stringWithFormat:dead?@"RIP  %@":@"%@",name] copy];
  v->sub=[[NSString stringWithFormat:@"%@  ·  %@  ·  รุ่นที่ %d",U(pet_coat_name(pet.dna)),U(STAGE[pet.stage]),gen] copy];
  v->rows=[[NSArray alloc] initWithObjects:
    [NSString stringWithFormat:dead?@"อยู่ด้วยกัน %.1f วัน":@"อายุ %.1f วัน",age],
    [NSString stringWithFormat:@"ฉายา: %@",[self persona]],
    [NSString stringWithFormat:@"กินไฟล์ %d ไฟล์  ·  ขนม %d ชิ้น",eaten,snacks],
    [NSString stringWithFormat:@"ถูกลูบ %d ครั้ง  ·  ปีนถึงยอด %d ครั้ง",pets,climbs],
    [NSString stringWithFormat:@"ร่วง %d  ·  โดนชน %d  ·  โดนโยน %d",falls,bumps,throws],
    [NSString stringWithFormat:@"ไปเที่ยว %d ครั้ง  ·  รับแขก %d ครั้ง",visits,hosted],
    spouseName?[NSString stringWithFormat:@"คู่ชีวิต: %@",spouseName]:@"สถานะ: โสด",nil];
  if(!card){ card=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,W,H) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    [card setReleasedWhenClosed:NO]; [card center]; }
  [card setTitle:@"การ์ดชีวิต"];
  NSView *c=[[NSView alloc] initWithFrame:NSMakeRect(0,0,W,H)]; [c addSubview:v];
  NSButton *b1=[[NSButton alloc] initWithFrame:NSMakeRect(dead?16:95,10,150,32)]; [b1 setTitle:@"บันทึกเป็นรูป"]; [b1 setBezelStyle:NSBezelStyleRounded]; [b1 setTarget:self]; [b1 setAction:@selector(saveCard:)]; [c addSubview:b1];
  if(dead){ NSButton *b2=[[NSButton alloc] initWithFrame:NSMakeRect(174,10,150,32)]; [b2 setTitle:@"เกิดใหม่"]; [b2 setBezelStyle:NSBezelStyleRounded]; [b2 setTarget:self]; [b2 setAction:@selector(rebirth:)]; [c addSubview:b2]; }
  [card setContentView:c]; [NSApp activateIgnoringOtherApps:YES]; [card makeKeyAndOrderFront:nil];
}
- (void)saveCard:(id)s {
  CardView *v=nil; for(NSView *x in [[card contentView] subviews]) if([x isKindOfClass:[CardView class]]) v=(CardView*)x;
  if(!v) return;
  NSBitmapImageRep *r=[v bitmapImageRepForCachingDisplayInRect:[v bounds]]; [v cacheDisplayInRect:[v bounds] toBitmapImageRep:r];
  NSData *png=[r representationUsingType:NSBitmapImageFileTypePNG properties:[NSDictionary dictionary]];
  NSSavePanel *p=[NSSavePanel savePanel]; [p setNameFieldStringValue:@"cat-card.png"];
  if([p runModal]==NSModalResponseOK) [png writeToURL:[p URL] atomically:YES];
}

// ---------- เพื่อนใน LAN ----------
- (NSString*)peerName:(uint64_t)i { Peer *p=so_find(&so,i); NSString *n=p?[NSString stringWithUTF8String:p->p.name]:nil; return [n length]?n:@"แมวเพื่อน"; }
- (void)goAway:(BOOL)away {
  if(away){ [win orderOut:nil]; return; }
  if(dead||hiddenByUser) return;
  pet.wall=0; pet.onWin=0; pet.x=pet.area.x+pet.area.w*(0.2+0.6*(rand()%100)/100.0); pet.y=pet.area.y+70; pet_release(&pet,0,0);
  [self placeWindow]; [win orderFrontRegardless];
}
- (void)social {
  [self sync]; if(!lan) return;
  so_poll(&so,now());
  for(Guest *g in guests){ Peer *p=so_find(&so,g->id); if(p) g->pet.stage=p->p.stage; }
  SoEvent e; while(so_next(&so,&e)){
    NSString *n=[self peerName:e.id]; Peer *p=so_find(&so,e.id);
    switch(e.kind){
      case SO_GUEST_IN: { if(!p) break;
        Guest *g=[[Guest alloc] init]; g->id=e.id; pet_init(&g->pet,p->p.dna,pet.area,0); g->pet.stage=p->p.stage;
        g->pet.x=pet.area.x+pet.area.w*(0.15+0.7*(rand()%100)/100.0); memcpy(g->pet.win,pet.win,sizeof pet.win); g->pet.nwin=pet.nwin;
        g->win=[self panel:NSMakeRect(0,0,BOX,BOX)]; g->view=[[PetView alloc] initWithFrame:NSMakeRect(0,0,BOX,BOX)];
        g->view->app=self; g->view->guest=&g->pet; [g->view loadPalette:p->p.dna]; [g->view setToolTip:n]; [g->win setContentView:g->view];
        [guests addObject:g]; hosted++; nextMeet=now()+5; [self place:&g->pet in:g->win]; [g->win orderFrontRegardless];
        [self say:[NSString stringWithFormat:@"%@ มาเที่ยว!",n]]; break; }
      case SO_GUEST_OUT: for(int i=(int)[guests count]-1;i>=0;i--){ Guest *g=[guests objectAtIndex:(NSUInteger)i]; if(g->id==e.id){ [g->win orderOut:nil]; [guests removeObjectAtIndex:(NSUInteger)i]; } }
        [self say:@"กลับดีๆ นะ เมี้ยว"]; break;
      case SO_VISIT_END: [self goAway:NO]; [self say:@"กลับมาแล้ว! สนุกมาก"]; break;
      case SO_KICKED: [self goAway:NO]; [self say:@"เขาส่งกลับบ้านแล้ว"]; break;
      case SO_PROPOSAL: proposer=e.id; [self badge:YES]; [self say:[NSString stringWithFormat:@"%@ ขอแต่งงาน! ตอบในเมนูอุ้งเท้านะ",n]]; break;
      case SO_MARRIED: spouseName=[n copy]; spouseDNA=p?p->p.dna:0; proposer=0; [self badge:NO]; if(pet.st==ST_IDLE||pet.st==ST_WALK) pet_set(&pet,ST_HAPPY,4);
        [self say:[NSString stringWithFormat:@"แต่งงานกับ %@ แล้ว!",n]]; [self save]; break;
      case SO_SPLIT: if(p && (p->p.flags&F_RIP)) [self say:[NSString stringWithFormat:@"%@ จากไปแล้ว... คิดถึงจัง",spouseName?:n]];
        else { [self say:@"กลับมาโสดแล้ว"]; spouseName=nil; spouseDNA=0; } [self save]; break;
      case SO_NO_ANSWER: [self say:@"เขาไม่ตอบ... อกหักเลย"]; break;
      default: break;
    }
  }
  // แมวเดินเข้าไปทักทายกัน
  if([guests count] && !so.me.visiting && !dead && now()>nextMeet){
    nextMeet=now()+9+rand()%9; Guest *g=[guests objectAtIndex:(NSUInteger)(rand()%(int)[guests count])];
    double m=(pet.x+g->pet.x)/2, k=pet.x<g->pet.x?-30:30;
    if(g->pet.onWin==0 && pet.onWin==0 && !pet.wall && !g->pet.wall && pet_goto(&pet,m+k)) pet_goto(&g->pet,m-k);
  }
}
- (void)badge:(BOOL)on {
#ifdef __APPLE__
  item.button.title=on?@"🐾💍":@"🐾";
#endif
}
- (void)place:(Pet*)p in:(NSPanel*)w {
  double l,tp; pet_box(p,&l,&tp); NSPoint o=NSMakePoint(round(l),round(primaryHeight()-tp-BOX));
  if(!NSEqualPoints(o,[w frame].origin)) [w setFrameOrigin:o];
}
- (void)redraw:(Pet*)p on:(PetView*)v {
  uint8_t b[GRID*GRID]; pet_draw(p,b);
  if(memcmp(b,v->px,sizeof b)){ memcpy(v->px,b,sizeof b); [v setNeedsDisplay:YES]; }
}

// ---------- วงจรหลัก ----------
- (void)tick:(NSTimer*)timer {
  @autoreleasepool {
    double t=now(), dt=t-last, next; last=t; if(dt<0) dt=0;
    BOOL away=so.me.visiting!=0, visible=!hiddenByUser && !(away && [guests count]==0);
#ifdef __APPLE__
    NSPanel *probe = away&&[guests count] ? ((Guest*)[guests objectAtIndex:0])->win : win;
    if(visible && !([probe occlusionState]&NSWindowOcclusionStateVisible) && t-started>3) visible=NO;
#endif
    if(!visible && !grabbing){ next=1.5; [self grow]; [self social]; }
    else {
      double every = pet.st==ST_SLEEP?1.0 : t<fastUntil?0.05 : 0.2;
      if(t-lastPoll>=every-0.005){ [self pollWindows:t-lastPoll]; lastPoll=t; }
      if(t-lastSlow>=1){ [self pollSlow]; lastSlow=t; [self social]; if(!away) [self chatter]; }
      [self noticeCursor];
      if(away) ; else if(!grabbing) pet_step(&pet,dt); else { pet.t+=dt; pet.clock+=dt; }
      [self handleEvent:pet_take_event(&pet)];
      if(!away){ [self redraw:&pet on:view]; [self placeWindow]; }
      next=away?1.0:pet_interval(&pet);
      for(Guest *g in guests){ pet_step(&g->pet,dt); pet_take_event(&g->pet); [self redraw:&g->pet on:g->view]; [self place:&g->pet in:g->win];
        next=fmin(next,pet_interval(&g->pet)); } if(next>every) next=every;
      if(next>0.04 && t<fastUntil) next=0.05;
    }
    if(bubUntil>0 && t>bubUntil){ [bub orderOut:nil]; bubUntil=0; }
    NSTimer *n=[NSTimer timerWithTimeInterval:next target:self selector:@selector(tick:) userInfo:nil repeats:NO];
#ifdef __APPLE__
    [n setTolerance:next*0.2];
#endif
    [[NSRunLoop currentRunLoop] addTimer:n forMode:NSRunLoopCommonModes];
#ifndef __APPLE__
    [[NSRunLoop currentRunLoop] addTimer:n forMode:NSDefaultRunLoopMode];
#endif
  }
}
- (void)placeWindow {
  double l,tp; pet_box(&pet,&l,&tp);
  NSPoint o=NSMakePoint(round(l),round(primaryHeight()-tp-BOX));
  if(!NSEqualPoints(o,[win frame].origin)) [win setFrameOrigin:o];
  if(bubUntil>0){
    NSSize s=[bub frame].size; NSRect f=[[self screenAt:pet.x y:pet.y-10] visibleFrame];
    double x=fmin(fmax(o.x+BOX/2-s.width/2,NSMinX(f)+4),NSMaxX(f)-s.width-4), y=o.y+BOX-6;
    if(y+s.height>NSMaxY(f)) y=o.y-s.height;
    NSPoint q=NSMakePoint(round(x),round(y));
    if(!NSEqualPoints(q,[bub frame].origin)) [bub setFrameOrigin:q];
  }
}
- (void)noticeCursor {   // มีคนลากของเข้ามาใกล้ -> หยุดรอ จะได้ป้อนง่าย
  if(grabbing || !([NSEvent pressedMouseButtons]&1) || !(pet.st==ST_WALK||pet.st==ST_IDLE||pet.st==ST_WORK)) return;
  NSPoint m=[NSEvent mouseLocation]; double dx=m.x-pet.x, dy=(primaryHeight()-m.y)-(pet.y-24);
  if(hypot(dx,dy)<170){ if(pet.st!=ST_IDLE||pet.t>0.5) pet_set(&pet,ST_IDLE,1.0); if(fabs(dx)>12) pet.face=dx>0?1:-1; }
}
- (void)say:(NSString*)s {
  if(hiddenByUser) return;
  NSSize z=[bview setText:s]; [bub setContentSize:z]; [bview setFrame:NSMakeRect(0,0,z.width,z.height)];
  bubUntil=now()+3.2; [self placeWindow]; [bub orderFrontRegardless];
}

// ---------- เมาส์ ----------
- (void)grabStart { grabbing=NO; lastMouse=[NSEvent mouseLocation]; lastMouseT=now(); mvx=mvy=0;
  grabOff=NSMakePoint(pet.x-lastMouse.x, pet.y-(primaryHeight()-lastMouse.y)); }
- (void)grabMove {
  if(pet.st==ST_EGG||pet.st==ST_RIP||pet.st==ST_MOUTH||pet.st==ST_EAT) return;
  NSPoint m=[NSEvent mouseLocation]; double t=now(), dt=t-lastMouseT;
  if(!grabbing){
    if(hypot(m.x-lastMouse.x,m.y-lastMouse.y)<4) return;
    grabbing=YES; if(pet.wall) grabOff=NSMakePoint(0,30);
    pet.wall=0; pet.onWin=0; pet.plan=0; pet_set(&pet,ST_DRAG,0);
  }
  if(dt>0.004){ double k=fmin(1,dt/0.05);
    mvx+=((m.x-lastMouse.x)/dt-mvx)*k; mvy+=(-(m.y-lastMouse.y)/dt-mvy)*k; lastMouse=m; lastMouseT=t; }
  pet.x=m.x+grabOff.x; pet.y=primaryHeight()-m.y+grabOff.y; [self placeWindow];
}
- (void)grabEnd {
  if(!grabbing){   // แค่คลิก = จิ้มเล่น
    if(dead){ [self showCard:nil]; return; }
    pets++;
    if(pet.st==ST_IDLE||pet.st==ST_WALK||pet.st==ST_WORK||pet.st==ST_SLEEP) pet_set(&pet,ST_HAPPY,1.2);
    return; }
  grabbing=NO; if(now()-lastMouseT>0.12) mvx=mvy=0;    // หยุดนิ่งก่อนปล่อย = วาง ไม่ใช่โยน
  pet.area=[self areaOf:[self screenAt:pet.x y:pet.y-10]];
  if(hypot(mvx,mvy)>500) throws++;
  pet_release(&pet,mvx,mvy);
}
- (void)rubBy:(double)d {
  double t=now(); if(t-rubT>0.6) rub=0; rubT=t; rub+=d;
  if(rub>260 && (pet.st==ST_IDLE||pet.st==ST_WALK||pet.st==ST_WORK||pet.st==ST_SLEEP)){ rub=0; pets++; pet_set(&pet,ST_HAPPY,2);
    if(rand()%2) [self say:pick(@[@"ครืดๆๆ (เสียงแมวมีความสุข)",@"ลูบอีกๆ",@"ชอบบบ"])]; }
}

// ---------- กินไฟล์ ----------
- (void)mouthOpen { if(dead||pet.st==ST_EGG||pet.st==ST_EAT||pet.st==ST_MOUTH) return; pet.vx=pet.vy=0; if(pet.st==ST_JUMP) pet.wall=0; pet_set(&pet,ST_MOUTH,0); }
- (void)mouthClose { if(pet.st!=ST_MOUTH) return; if(pet.wall) pet_set(&pet,ST_CLIMB,0); else pet_release(&pet,0,0); }
- (void)refuse:(NSString*)s { [self say:s]; if(pet.st==ST_MOUTH) pet_set(&pet,ST_NOPE,1.5); }

- (BOOL)confirm:(NSString*)title info:(NSString*)info ok:(NSString*)ok {
  NSAlert *a=[[NSAlert alloc] init]; [a setMessageText:title]; [a setInformativeText:info];
  [a addButtonWithTitle:ok]; [a addButtonWithTitle:@"ยกเลิก"];
  [NSApp activateIgnoringOtherApps:YES];
  return [a runModal]==NSAlertFirstButtonReturn;
}
- (void)feedFiles:(NSArray*)paths {
  if(dead||pet.st==ST_EGG) return;
  NSFileManager *fm=[NSFileManager defaultManager]; NSMutableArray *ok=[NSMutableArray array];
  for(NSString *p in paths){ BOOL dir=NO; if([fm fileExistsAtPath:p isDirectory:&dir] && !dir) [ok addObject:p]; }
  if([ok count]==0){ [self refuse:@"โฟลเดอร์กับแอปกินไม่ไหว ขอเป็นไฟล์นะ"]; return; }
  BOOL first=![[self d] boolForKey:@"okEat"];
  if(first || [ok count]>5){
    NSString *what = [ok count]==1 ? [[ok objectAtIndex:0] lastPathComponent] : [NSString stringWithFormat:@"%d ไฟล์",(int)[ok count]];
    if(![self confirm:[NSString stringWithFormat:@"ให้%@กิน %@ ไหม?",name,what]
                 info:@"ไฟล์จะถูกย้ายไปถังขยะ ไม่ได้ลบถาวร สั่งให้คายคืนได้จากเมนูรูปอุ้งเท้า หรือกู้จากถังขยะเอง"
                   ok:@"กินเลย"]){ [self mouthClose]; return; }
    [[self d] setBool:YES forKey:@"okEat"];
  }
  int n=0; NSString *lastPath=nil;
  for(NSString *p in ok){
    NSString *trash=[self trash:p]; if(!trash) continue;
    [belly addObject:[NSArray arrayWithObjects:p,trash,nil]]; n++; lastPath=p;
  }
  if(!n){ [self refuse:@"กลืนไม่ลง ไฟล์นี้ย้ายไปถังขยะไม่ได้"]; return; }
  eaten+=n; [self addFood:n*20]; pet_set(&pet,ST_EAT,1.7);
  [self performSelector:@selector(say:) withObject:(n>1?[NSString stringWithFormat:@"%d ไฟล์รวด! พุงกางแล้ว",n]:flavour(lastPath)) afterDelay:1.7];
}
// ย้ายลงถังขยะเท่านั้น ถ้าย้ายไม่ได้ก็ไม่ทำอะไร (ไม่มีคำสั่งลบถาวรในโปรแกรมนี้)
- (NSString*)trash:(NSString*)p {
#ifdef __APPLE__
  NSURL *out=nil; NSError *err=nil;
  if(![[NSFileManager defaultManager] trashItemAtURL:[NSURL fileURLWithPath:p] resultingItemURL:&out error:&err]) return nil;
  return [out path] ?: @"";
#else
  NSString *q=[@"/tmp/trash-test" stringByAppendingPathComponent:[p lastPathComponent]];
  return [[NSFileManager defaultManager] moveItemAtPath:p toPath:q error:NULL]?q:nil;
#endif
}
- (void)spit:(id)s {
  NSArray *a=[belly lastObject]; if(!a) return;
  NSError *e=nil;   // moveItem ไม่เขียนทับไฟล์ที่มีอยู่แล้ว
  if([[NSFileManager defaultManager] moveItemAtPath:[a objectAtIndex:1] toPath:[a objectAtIndex:0] error:&e]){
    [belly removeLastObject]; [self say:[NSString stringWithFormat:@"แหวะ! คืน %@",[[a objectAtIndex:0] lastPathComponent]]];
  } else [self say:@"คายไม่ออก ลองดูในถังขยะนะ"];
}

// ---------- เมนู ----------
- (NSMenuItem*)add:(NSString*)t to:(NSMenu*)m act:(SEL)a {
  NSMenuItem *i=[[NSMenuItem alloc] initWithTitle:t action:a keyEquivalent:@""]; [i setTarget:self]; [i setEnabled:a!=NULL]; [m addItem:i]; return i;
}
- (void)menuNeedsUpdate:(NSMenu*)m {
  static BOOL busy; if(busy||m!=menu) return; busy=YES; [self buildMenu:m]; busy=NO;
}
- (void)buildMenu:(NSMenu*)m {
  while([m numberOfItems]>0) [m removeItemAtIndex:0];
  int f=(int)round([self food]/10); if(f>10) f=10; BOOL away=so.me.visiting!=0;
  NSMutableString *bar=[NSMutableString string]; for(int i=0;i<10;i++) [bar appendString:i<f?@"●":@"○"];
  [self add:[NSString stringWithFormat:@"%@  ·  %@  ·  %@  ·  %.1f วัน",name,U(pet_coat_name(pet.dna)),U(dead?"RIP":STAGE[pet.stage]),age] to:m act:NULL];
  if(!dead) [self add:[NSString stringWithFormat:@"ความอิ่ม  %@",bar] to:m act:NULL];
  if(spouseName) [self add:[NSString stringWithFormat:@"คู่ชีวิต: %@",spouseName] to:m act:NULL];
  [self add:[self usage] to:m act:NULL];
  [m addItem:[NSMenuItem separatorItem]];
  if(dead) [self add:spouseName?@"เกิดใหม่ (ลูกของทั้งคู่)":@"เกิดใหม่" to:m act:@selector(rebirth:)];
  else [self add:@"ให้ขนม" to:m act:away?NULL:@selector(snack:)];
  [self add:@"คายไฟล์ล่าสุดคืนที่เดิม" to:m act:[belly count]?@selector(spit:):NULL];
  [self add:@"การ์ดชีวิต" to:m act:@selector(showCard:)];
  [self add:@"ตั้งชื่อ..." to:m act:@selector(rename:)];
  [m addItem:[NSMenuItem separatorItem]];
  [[self add:@"เชื่อมกับเพื่อนใน LAN" to:m act:@selector(toggleLan:)] setState:lan?NSControlStateValueOn:NSControlStateValueOff];
  if(away) [self add:[NSString stringWithFormat:@"เรียกกลับจากบ้าน %@",[self peerName:so.me.visiting]] to:m act:@selector(comeHome:)];
  if(lan && so.n==0) [self add:@"   ยังไม่เจอแมวเพื่อน" to:m act:NULL];
  if(lan) for(int i=0;i<so.n;i++){
    Peer *p=&so.peer[i]; NSNumber *pid=[NSNumber numberWithUnsignedLongLong:p->p.id];
    NSMenuItem *h=[self add:[NSString stringWithFormat:@"   %@ (%@, %@)%@",[self peerName:p->p.id],U(pet_coat_name(p->p.dna)),U((p->p.flags&F_RIP)?"RIP":STAGE[p->p.stage]),p->p.id==so.me.spouse?@" ♥":@""] to:m act:NULL];
    NSMenu *sub=[[NSMenu alloc] initWithTitle:@""]; [sub setAutoenablesItems:NO]; [h setEnabled:YES]; [m setSubmenu:sub forItem:h];
    BOOL open=!(p->p.flags&(F_NOGUEST|F_RIP));
    [[self add:open?@"ไปเที่ยวหา (3 นาที)":@"ตอนนี้ไม่รับแขก" to:sub act:(open&&!away&&!dead&&!hiddenByUser&&pet.st!=ST_EGG)?@selector(visit:):NULL] setRepresentedObject:pid];
    if(p->guest) [[self add:@"ส่งกลับบ้าน" to:sub act:@selector(sendHome:)] setRepresentedObject:pid];
    if(!dead && !so.me.spouse){
      if(p->p.propose==so.me.id && pet.stage>=AGE_ADULT) [[self add:@"💍 ตอบตกลงแต่งงาน" to:sub act:@selector(accept:)] setRepresentedObject:pid];
      else { BOOL can=pet.stage>=AGE_ADULT && p->p.stage>=AGE_ADULT && !p->p.spouse && open && !so.me.propose;
        [[self add:so.me.propose==p->p.id?@"ขอแต่งงานแล้ว รอคำตอบ...":pet.stage<AGE_ADULT||p->p.stage<AGE_ADULT?@"ขอแต่งงาน (ต้องโตเต็มวัยทั้งคู่)":@"ขอแต่งงาน" to:sub act:can?@selector(propose:):NULL] setRepresentedObject:pid]; } }
  }
  [m addItem:[NSMenuItem separatorItem]];
  [self add:hiddenByUser?@"เรียกออกมาเล่น":@"ไปซ่อนก่อน" to:m act:@selector(hide:)];
  [[self add:@"โหมดทดสอบ: ทั้งชีวิตใน 5 นาที" to:m act:@selector(toggleFast:)] setState:fast?NSControlStateValueOn:NSControlStateValueOff];
  [self add:@"ออกจากเกม" to:m act:@selector(quit:)];
}
- (void)toggleFast:(id)s { [self grow]; fast=!fast; }
- (void)toggleLan:(id)s {
  if(lan){ so_close(&so); [self social]; SoEvent e; while(so_next(&so,&e)) if(e.kind==SO_VISIT_END) [self goAway:NO];
    for(Guest *g in guests) [g->win orderOut:nil]; [guests removeAllObjects]; lan=NO; proposer=0; [self badge:NO]; }
  else { lan=so_open(&so)?YES:NO; [self say:lan?@"ใครอยู่แถวนี้บ้าง เมี้ยว~":@"ต่อ LAN ไม่ได้"]; }
  [self save];
}
- (uint64_t)pid:(id)s { return [[s representedObject] unsignedLongLongValue]; }
- (void)visit:(id)s {
  if(grabbing||pet.st==ST_EAT||pet.st==ST_MOUTH) return;
  if(so_visit(&so,[self pid:s],now(),180)){ visits++; pet.plan=0; [self goAway:YES]; [bub orderOut:nil]; bubUntil=0; } }
- (void)comeHome:(id)s { so_come_home(&so); [self social]; }
- (void)sendHome:(id)s { so_send_home(&so,[self pid:s]); [self social]; }
- (void)propose:(id)s { if(so_propose(&so,[self pid:s],now())) [self say:@"ส่งแหวนไปแล้ว ลุ้นๆ"]; }
- (void)accept:(id)s { if(!so_accept(&so,[self pid:s])) [self say:@"ช้าไป เขาถอนคำขอแล้ว"]; [self social]; }
- (void)rename:(id)s {
  NSAlert *a=[[NSAlert alloc] init]; [a setMessageText:@"ตั้งชื่อแมว"]; [a addButtonWithTitle:@"ตกลง"]; [a addButtonWithTitle:@"ยกเลิก"];
  NSTextField *t=[[NSTextField alloc] initWithFrame:NSMakeRect(0,0,220,24)]; [t setStringValue:name];
#ifdef __APPLE__
  [a setAccessoryView:t]; [[a window] setInitialFirstResponder:t];
#endif
  [NSApp activateIgnoringOtherApps:YES];
  if([a runModal]!=NSAlertFirstButtonReturn) return;
  char b[NAMELEN]; so_name(b,[[t stringValue] UTF8String]); NSString *n=[NSString stringWithUTF8String:b];
  if([[n stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] length]){ name=[n copy]; [self save]; [self sync]; }
}
- (NSString*)usage {
  struct rusage r; getrusage(RUSAGE_SELF,&r);
  double cpu=r.ru_utime.tv_sec+r.ru_stime.tv_sec+(r.ru_utime.tv_usec+r.ru_stime.tv_usec)/1e6, up=fmax(1,now()-started), mb=0;
#ifdef __APPLE__
  task_vm_info_data_t v; mach_msg_type_number_t c=TASK_VM_INFO_COUNT;
  if(task_info(mach_task_self(),TASK_VM_INFO,(task_info_t)&v,&c)==KERN_SUCCESS) mb=v.phys_footprint/1048576.0;
#endif
  return [NSString stringWithFormat:@"กินเครื่อง: CPU เฉลี่ย %.1f%%  ·  แรม %.0f MB",cpu/up*100,mb];
}
- (void)snack:(id)s {
  if(dead||pet.wall||pet.st==ST_EGG||pet.st==ST_FALL||pet.st==ST_JUMP||pet.st==ST_DRAG) return;
  if([self food]>95){ [self say:@"อิ่มแล้วววว"]; return; }
  snacks++; [self addFood:15]; pet_set(&pet,ST_EAT,1.7);
}
- (void)hide:(id)s {
  hiddenByUser=!hiddenByUser;
  if(hiddenByUser){ [win orderOut:nil]; [bub orderOut:nil]; bubUntil=0; so_come_home(&so);
    for(int i=0;i<so.n;i++) if(so.peer[i].guest) so_send_home(&so,so.peer[i].p.id); }
  else { last=lastPoll=now(); pet.nwin=0; [self pollWindows:0.2]; [win orderFrontRegardless]; }
}
- (void)quit:(id)s { [NSApp terminate:nil]; }
- (void)applicationWillTerminate:(NSNotification*)n { [self save]; }
@end

int main(void){
  @autoreleasepool {
    [NSApplication sharedApplication];
    static App *app; app=[[App alloc] init];
    [NSApp setDelegate:app];
#ifdef __APPLE__
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
#endif
    [NSApp run];
  }
  return 0;
}
