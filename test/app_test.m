// ทดสอบแอปจริง 2 ตัวคุยกันผ่าน UDP บน Linux/GNUstep: WHO=A app_test กับ WHO=B app_test
#define main realmain
#import "../src/main.m"
#undef main
static int fail; static char who;
#define CHK(c) do{ int r_=!!(c); printf("%c %5.1f %s %s\n",who,now()-T0,r_?"ok  ":"FAIL",#c); fflush(stdout); fail|=!r_; }while(0)
static double T0;
@interface T:NSObject{@public App*a; int k;} @end
@implementation T
- (NSMenuItem*)peer { NSMenuItem *i=[[NSMenuItem alloc] init]; [i setRepresentedObject:[NSNumber numberWithUnsignedLongLong:a->so.n?a->so.peer[0].p.id:0]]; return i; }
- (void)go:(NSTimer*)x { double t=now()-T0; static int s=0; NSFileManager*f=[NSFileManager defaultManager];
 #define STEP(n,at) if(s==n && t>=at && ++s)
 STEP(0,2.5){ printf("st=%d t=%.1f\n",a->pet.st,a->pet.t); CHK(a->pet.st==ST_EGG); }
 STEP(1,8.5){ CHK(a->pet.st!=ST_EGG); [a toggleLan:nil]; CHK(a->lan); }
 STEP(2,13){ CHK(a->so.n==1); a->age=10; }
 STEP(3,16){ CHK(a->pet.stage==AGE_ADULT); [a menuNeedsUpdate:a->menu]; if(who=='A') [a visit:[self peer]]; }
 STEP(4,20){ if(who=='A') CHK(a->so.me.visiting!=0); else CHK([a->guests count]==1); }
 STEP(5,34){ if(who=='B') [a sendHome:[self peer]]; }
 STEP(6,39){ CHK(a->so.me.visiting==0 && [a->guests count]==0); if(who=='A') [a propose:[self peer]]; }
 STEP(7,43){ if(who=='B'){ CHK(a->proposer!=0); [a accept:[self peer]]; } }
 STEP(8,47){ CHK(a->so.me.spouse!=0 && a->spouseName!=nil); }
 STEP(9,48){ if(who=='B'){ [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"okEat"]; pet_release(&a->pet,0,0); a->pet.st=ST_IDLE;
   [f createDirectoryAtPath:@"/tmp/trash-test" withIntermediateDirectories:YES attributes:nil error:NULL]; [@"hi" writeToFile:@"/tmp/food.png" atomically:YES];
   [a mouthOpen]; CHK(a->pet.st==ST_MOUTH); [a feedFiles:[NSArray arrayWithObject:@"/tmp"]]; CHK(a->pet.st==ST_NOPE);
   [a feedFiles:[NSArray arrayWithObject:@"/tmp/food.png"]]; CHK(![f fileExistsAtPath:@"/tmp/food.png"]&&a->eaten==1);
   [@"new" writeToFile:@"/tmp/food.png" atomically:YES]; [a spit:nil]; CHK([[NSString stringWithContentsOfFile:@"/tmp/food.png"] isEqual:@"new"]);
   [f removeItemAtPath:@"/tmp/food.png" error:NULL]; [a spit:nil]; CHK([[NSString stringWithContentsOfFile:@"/tmp/food.png"] isEqual:@"hi"]); } }
 STEP(10,53){ if(who=='A') a->age=99; }
 STEP(11,66){ if(who=='A'){ CHK(a->dead && a->pet.st==ST_RIP && a->card); [a save]; } }
 STEP(12,72){ if(who=='B') CHK(a->so.me.spouse==0 && a->spouseName!=nil); else { uint32_t o=a->pet.dna; [a rebirth:nil]; CHK(!a->dead&&a->pet.st==ST_EGG&&a->gen==2&&a->age<0.01); printf("  dna %08X -> %08X\n",o,a->pet.dna);} }
 STEP(13,74){ [a menuNeedsUpdate:a->menu]; for(NSMenuItem*i in [a->menu itemArray]) printf("  %c| %s\n",who,[[i title] UTF8String]); printf("%c %s\n",who,fail?"FAILED":"ALL OK"); exit(fail); }
}
@end
int main(int c,char**v){ @autoreleasepool{ (void)v; who=getenv("WHO")[0]; [NSApplication sharedApplication]; App*a=[[App alloc] init]; [NSApp setDelegate:a]; T*t=[[T alloc] init]; t->a=a; T0=now();
 [NSTimer scheduledTimerWithTimeInterval:0.2 target:t selector:@selector(go:) userInfo:nil repeats:YES]; [NSApp run]; } return c; }
