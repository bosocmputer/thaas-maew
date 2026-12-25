// ทดสอบบน Mac จริง: ใช้หน้าต่างจริงของอีกโปรเซส (รันตัวเองซ้ำด้วย "win") แล้วดูว่าแมวปีน เกาะตาม ร่วง โดนชน และกินไฟล์ได้
// cc -fobjc-arc test/mac_test.m src/pet.c src/social.c -framework Cocoa -framework IOKit -o /tmp/mt && /tmp/mt
#define main realmain
#import "../src/main.m"
#undef main
static int fail; static double T0; static NSFileHandle *cmd; static NSTask *helper;
#define CHK(c) do{ int r_=!!(c); printf("%5.1f %s %s\n",now()-T0,r_?"ok  ":"FAIL",#c); fflush(stdout); fail|=!r_; }while(0)
static void tell(NSString *s){ [cmd writeData:[[s stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding]]; }
static void windowProcess(void){      // คำสั่ง: "x y w h" ย้าย, "close" ปิด (พิกัดมุมซ้ายบนแบบ pet.h)
  [NSApplication sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  NSWindow *w=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,400,300) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
  [w setReleasedWhenClosed:NO]; [w setTitle:@"cat test"];
  dispatch_async(dispatch_get_global_queue(0,0),^{ char b[128]; while(fgets(b,sizeof b,stdin)){ NSString *s=@(b);
      dispatch_async(dispatch_get_main_queue(),^{ double x,y,W,H; if(sscanf([s UTF8String],"%lf %lf %lf %lf",&x,&y,&W,&H)==4){
          [w setFrame:NSMakeRect(x,primaryHeight()-y-H,W,H) display:YES]; [w orderFrontRegardless]; } else [w orderOut:nil]; }); }
    exit(0); });
  [NSApp run];
}
@interface T:NSObject{@public App *a; int s,wid; double x,y,w,h,until;} @end
@implementation T
- (PetWin*)mine { for(int i=0;i<a->pet.nwin;i++) if(fabs(a->pet.win[i].w-w)<1&&fabs(a->pet.win[i].h-h)<1) return &a->pet.win[i]; return NULL; }
- (void)put { tell([NSString stringWithFormat:@"%f %f %f %f",x,y,w,h]); }
- (void)next { s++; until=now()+12; }
- (void)go:(NSTimer*)t {
  Pet *p=&a->pet; double L=now(); p->idleSec=0; if(p->st==ST_WORK||p->st==ST_SLEEP) pet_set(p,ST_IDLE,.1);
  #define WAIT(c) if(!(c)){ if(L>until){ CHK(c); [self next]; } return; } CHK(c)
  switch(s){
  case 0: a->win.alphaValue=1; pet_init(p,p->dna,p->area,0); p->stage=AGE_ADULT; a->age=10;
          w=463; h=317; x=p->area.x+p->area.w/2-200; y=p->area.y+p->area.h-h-60; [self put]; [self next]; break;
  case 1: WAIT([self mine]!=NULL); wid=[self mine]->id; p->x=x-60; p->y=p->area.y+p->area.h; p->onWin=p->wall=0;     // เริ่มปีนเหมือน choose()
          p->plan=1; p->planWin=wid; p->target=x-3; p->climbTo=1; p->face=1; pet_set(p,ST_WALK,60); [self next]; break;
  case 2: WAIT(p->st==ST_CLIMB&&p->onWin==wid); [self shot:@"climb"]; [self next]; break;
  case 3: WAIT(p->onWin==wid&&!p->wall); [self shot:@"top"]; pet_set(p,ST_IDLE,30); x+=60; y-=40; [self put]; [self next]; break;
  case 4: WAIT(p->onWin==wid&&fabs(p->y-y)<1); tell(@"close"); [self next]; break;                                   // เกาะตามหน้าต่าง
  case 5: WAIT(p->st==ST_FALL&&a->falls>0); [self shot:@"fall"]; [self next]; break;                               // ปิดหน้าต่าง = ร่วง
  case 6: WAIT(p->y>p->area.y+p->area.h-1); p->x=p->area.x+p->area.w*.6; pet_set(p,ST_IDLE,30); x=p->x-w-90; [self put]; [self next]; break;
  case 7: WAIT([self mine]!=NULL); pet_set(p,ST_IDLE,30); y=p->area.y+p->area.h-h-2; x+=150; [self put]; [self next]; break;    // ลากมาชน
  case 8: WAIT(a->bumps>0); tell(@"close"); [self next]; break;
  case 9: { WAIT(p->st==ST_IDLE||p->st==ST_WALK); BOOL old=[[a d] boolForKey:@"okEat"]; [[a d] setBool:YES forKey:@"okEat"];
      NSString *f=[NSTemporaryDirectory() stringByAppendingPathComponent:@"thaasmaew-test-food.txt"]; [@"hi" writeToFile:f atomically:YES encoding:NSUTF8StringEncoding error:NULL];
      NSFileManager *m=[NSFileManager defaultManager]; [a mouthOpen]; CHK(p->st==ST_MOUTH); [self shot:@"mouth"]; [a feedFiles:@[f]];
      CHK(![m fileExistsAtPath:f]&&a->eaten==1&&p->st==ST_EAT); [self shot:@"eat"]; [a spit:nil]; CHK([m fileExistsAtPath:f]); [m removeItemAtPath:f error:NULL];
      [a feedFiles:@[NSTemporaryDirectory()]]; CHK(a->eaten==1); [[a d] setBool:old forKey:@"okEat"]; [self next]; break; }
  case 10: { for(int i=0;i<5;i++) for(int k=0;k<4;k++){ static const PetState q[]={ST_IDLE,ST_WALK,ST_SLEEP,ST_HAPPY}; p->stage=i; p->face=1; pet_set(p,q[k],30); p->t=.4; [a redraw:p on:a->view]; [self shot:[NSString stringWithFormat:@"age%d-%d",i,k]]; }
      a->dead=YES; [a tomb]; [a redraw:p on:a->view]; [self shot:@"rip"]; [a showCard:nil]; [self snap:[[a->card contentView] subviews][0] as:@"card"]; [self next]; break; }
  default: printf("  %s\n%s\n",[[a usage] UTF8String],fail?"FAILED":"ALL OK"); [helper terminate]; exit(fail); }
}
- (void)shot:(NSString*)n { [a redraw:&a->pet on:a->view]; [self snap:a->view as:n]; }
- (void)snap:(NSView*)v as:(NSString*)n { const char *o=getenv("SHOTS"); if(!o) return;
  NSBitmapImageRep *r=[v bitmapImageRepForCachingDisplayInRect:[v bounds]]; [v cacheDisplayInRect:[v bounds] toBitmapImageRep:r];
  [[r representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[NSString stringWithFormat:@"%s/%@.png",o,n] atomically:YES]; }
@end
int main(int c,char **v){ @autoreleasepool{ if(c>1){ windowProcess(); return 0; }
  helper=[[NSTask alloc] init]; NSPipe *in=[NSPipe pipe]; [helper setExecutableURL:[NSURL fileURLWithPath:@(v[0])]]; [helper setArguments:@[@"win"]]; [helper setStandardInput:in]; cmd=[in fileHandleForWriting];
  [helper launchAndReturnError:NULL]; [NSApplication sharedApplication]; [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
  static App *a; a=[[App alloc] init]; [NSApp setDelegate:a]; static T *t; t=[[T alloc] init]; t->a=a; T0=now();
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{ [NSTimer scheduledTimerWithTimeInterval:.05 target:t selector:@selector(go:) userInfo:nil repeats:YES]; }); [NSApp run]; } return 0; }
