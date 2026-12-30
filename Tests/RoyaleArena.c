#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include "RoyaleVision.h"
#define W 720
#define H 1560
static uint8_t img[H][W][4];
static void bar(int x,int y,int span,int depth){
 for(int j=y;j<y+depth;j++)for(int i=x-span/2;i<x+span/2;i++)img[j][i][2]=255;
}
static int check(const uint8_t *bank,int n){return royale_arena(&img[0][0][0],W,H,W*4,bank,n);}
static void check_monk(void){
 const uint8_t *p=&img[0][0][0];
 const uint8_t cyan[]={250,210,25},gold[]={30,135,220},purple[]={214,45,205};
 memset(img,0,sizeof img);
 assert(!royale_monk_ready(p,W,H,W*4));
 for(int stage=0;stage<3;stage++){
   for(int y=1140;y<1240;y++) for(int x=575;x<681;x++){
     int badge=x<621 && y<1190;
     if(badge && stage<2) continue;
     int d=(x-635)*(x-635)+(y-1196)*(y-1196);
     if(d>=41*41 && !badge) continue;
     const uint8_t *color=badge?purple:(stage && d<24*24?gold:cyan);
     memcpy(img[y*H/1536][x*W/709],color,3);
   }
   assert(royale_monk_ready(p,W,H,W*4)==(stage==2));
 }
 memset(img,0,sizeof img);
 puts("PASS: ability button needs ring, hands and elixir badge");
}
static void check_dimmed(void){
 const uint8_t *p=&img[0][0][0];
 uint8_t bank[10*144]={0};
 for(int y=0;y<H;y++) for(int x=0;x<W;x++){
   uint8_t shade=((x/12+y/12)%2)?95:210;
   memset(img[y][x],shade,3);
 }
 assert(royale_sample(p,W,H,W*4,.5,.88,.10,bank+9*144));
 memcpy(bank+5*144,bank+9*144,144);
 assert(royale_dimmed(p,W,H,W*4,.5,.88,bank,2)==1);
 memcpy(bank,bank+9*144,144);
 assert(royale_dimmed(p,W,H,W*4,.5,.88,bank,2)==-1);
 assert(royale_dimmed(p,W,H,W*4,.5,.88,bank,9)==-1);
 // Two recharge states of one card can recover a half-lit portrait.
 // Splitting those same states across two cards must never synthesize it.
 uint8_t stages[10*144]={0};
 for(int b=0;b<144;b++){
   int value=bank[b];
   stages[b]=b%18<9 ? value : (value>165 ? 255 : value+90);
   stages[144+b]=b%18<9 ? value-90 : value;
 }
 assert(royale_dimmed(p,W,H,W*4,.5,.88,stages,2)==0);
 memcpy(stages+5*144,stages+144,144);
 memset(stages+144,0,144);
 assert(royale_dimmed(p,W,H,W*4,.5,.88,stages,2)==-1);
 memset(img,0,sizeof img);
 assert(royale_dimmed(p,W,H,W*4,.5,.88,bank,2)==-1);
 puts("PASS: dimmed variants, competing identities, bounds and blanks");
}
static void check_health(void){
 const uint8_t *p=&img[0][0][0];
 const uint8_t gold[]={30,190,240},blue[]={250,190,40},red[]={96,44,240};
 const uint8_t blue_empty[]={110,80,60},festive[]={73,83,100},red_empty[]={69,40,85};
 assert(royale_health(NULL,W,H,W*4,0,0)==-1);
 assert(royale_health(p,W,H,W*4,4,0)==-1);
 for(int duo=0;duo<=1;duo++)for(int i=0;i<4;i++){
  int x0=duo?(i%2?514:125):(i%2?527:116);
  int y0=i<2?(duo?972:965):(duo?(i==2?360:335):315);
  int width=duo?89:90;
  for(int percent=0;percent<=100;percent+=20){
   memset(img,0,sizeof img);
   int amount=percent*width/100;
   for(int y=y0+3;y<=y0+7;y++)for(int dx=0;dx<width;dx++){
    const uint8_t *color=dx<amount?(i<2?blue:red):(i<2?blue_empty:red_empty);
    memcpy(img[y*H/1536][(x0+dx)*W/709],color,3);
   }
   assert(royale_health(p,W,H,W*4,i,duo)==-1); // A plain stripe lacks the level badge.
   for(int y=y0+3;y<=y0+7;y++)for(int dx=-18;dx<0;dx++)
    memcpy(img[y*H/1536][(x0+dx)*W/709],gold,3);
   assert(royale_health(p,W,H,W*4,i,duo)==amount*100/width);
  }
 }
 memset(img,0,sizeof img);
 for(int enemy=0;enemy<=1;enemy++){
  int y0=enemy?152:1160;
  for(int hp=10;hp<=100;hp+=10){
   memset(img,0,sizeof img);
   for(int y=y0;y<y0+6;y++)for(int x=313;x<426;x++){
    const uint8_t *color=x-313<hp*113/100?(enemy?red:blue):(enemy?red_empty:festive);
    memcpy(img[y*H/1536][x*W/709],color,3);
   }
   assert(royale_king(p,W,H,W*4,enemy)==-1);
   for(int y=y0;y<y0+6;y++)for(int x=280;x<298;x++)
    memcpy(img[y*H/1536][x*W/709],gold,3);
   assert(abs(royale_king(p,W,H,W*4,enemy)-hp)<=1);
  }
 }
 memset(img,0,sizeof img);
 puts("PASS: 48 Princess and 20 King readings, missing badges and invalid inputs");
}
static void level(int x,int y){
 for(int j=-10;j<=10;j++) for(int i=-10;i<=10;i++){
  int white=j>=-6 && j<=6 && ((i>=-6 && i<=-2) || (i>=2 && i<=6));
  uint8_t *q=img[y+j][x+i];
  q[0]=white?255:62; q[1]=white?255:20; q[2]=white?255:143;
 }
}
static void check_king_swarm(void){
 const uint8_t *p=&img[0][0][0];
 assert(royale_king_swarm(NULL,W,H,W*4)==0);
 for(int i=0;i<2;i++){
  memset(img,0,sizeof img);
  int x=i?426:294;
  for(int n=0;n<4;n++){
   level(x+(n%2)*31,1068+(n/2)*32);
   assert(royale_king_swarm(p,W,H,W*4)==(n==3?1+i:0));
  }
 }
 memset(img,0,sizeof img);
 for(int i=0;i<4;i++)level(120,750+32*i);
 assert(!royale_king_swarm(p,W,H,W*4));
 memset(img,0,sizeof img);
 level(285,1068); level(320,1068); level(396,1068);
 assert(!royale_king_swarm(p,W,H,W*4));
 level(430,1068);
 assert(royale_king_swarm(p,W,H,W*4)==1);
 memset(img,0,sizeof img);
 puts("PASS: King flank swarm, distinct tags, lone troops and bridge exclusions");
}
static void test_deck(void) {
 uint8_t bank[8*288];
 int32_t slots[8];
 unsigned seed=44;
 for(int i=0;i<8;i++){
  double x=(96+171*(i%4))/709.0,y=(514+276*(i/4))/1536.0;
  for(int j=0;j<8;j++)for(int k=0;k<6;k++)for(int c=0;c<3;c++){
   seed=1664525u*seed+1013904223u;
   for(int v=-7;v<=7;v++)for(int u=-7;u<=7;u++)
    img[(int)(y*H+(j-3.5)*(83.0/709)*W/6)+v][(int)(x*W+(k-2.5)*(83.0/709)*W/6)+u][c]=seed>>24;
  }
  assert(royale_sample(&img[0][0][0],W,H,W*4,x,y,83.0/709,bank+(7-i)*288));
  memcpy(bank+(7-i)*288+144,bank+(7-i)*288,144);
 }
 assert(royale_deck(&img[0][0][0],W,H,W*4,bank,8,slots)==8);
 for(int i=0;i<8;i++) assert(slots[i]==7-i);
 memset(bank,0,144);
 assert(royale_deck(&img[0][0][0],W,H,W*4,bank,8,slots)==8);
 memcpy(bank,bank+288,288);
 assert(!royale_deck(&img[0][0][0],W,H,W*4,bank,8,slots));
 memset(img,0,sizeof img);
 assert(!royale_deck(&img[0][0][0],W,H,W*4,bank,8,slots));
 puts("PASS: eight deck slots, ambiguous card and blank screen");
}
static void projectile(int x,int y) {
 for(int j=-5;j<=5;j++) for(int i=-5;i<=5;i++){
  if(i*i+j*j>25) continue;
  uint8_t *q=img[(y+j)*H/208][(x+i)*W/96];
  q[0]=55;q[1]=abs(i)==3?65:110;q[2]=abs(i)==3?68:183;
 }
}

static void flight(void) {
 static int32_t state[ROYALE_FLIGHT_WORDS];
 const int targets[][2]={{20,130},{76,130},{20,144},{76,116},{13,130},{82,130},{48,130},{20,96}};
 for(int caseID=0;caseID<8;caseID++){
  int endX=targets[caseID][0],endY=targets[caseID][1];
  memset(state,0,sizeof state);
  memset(img,0,sizeof img);
  int hit=0;
  for(int t=2;t<12;t++) {
   memset(img,0,sizeof img);
   double fraction=t/12.0;
   int x=(int)(48.5+(endX-48)*fraction);
   int y=(int)(34.5+(endY-128)*fraction+94*fraction*fraction);
   projectile(x,y);
   int side=royale_flight(&img[0][0][0],W,H,W*4,state,120);
   if(caseID>=6 || t<4) assert(side==0);
   if(side){
    assert(side==(endX<48?1:2));
    int *meta=state+96*144;
    if(caseID==2) assert(meta[9]>135);
    if(caseID==3) assert(meta[9]<125);
    if(caseID==4 || caseID==5) assert(abs(meta[8]-48)>31);
    hit++;
   }
  }
  assert(caseID>=6 || hit>0);
  assert(!royale_flight(&img[0][0][0],W,H,W*4,state,500));
 }
 memset(img,0,sizeof img);
 // Sparse capture: predict by the third position, then reject a stalled
 // object near the bridge even if it shifts sideways after the landing.
 const int samples[][2]={{43,32},{37,45},{33,60},{26,86},{23,87}};
 for(int mirror=0;mirror<2;mirror++){
  memset(state,0,sizeof state);
  for(int i=0;i<5;i++){
   memset(img,0,sizeof img);
   projectile(mirror?96-samples[i][0]:samples[i][0],samples[i][1]);
   int side=royale_flight(&img[0][0][0],W,H,W*4,state,350);
   assert(side==((i==2 || i==3)?mirror+1:0));
  }
 }
 memset(img,0,sizeof img);
 // A Fireball crossing the river briefly looked like a right Barrel.
 const int streaks[][3][2]={{{66,68},{69,81},{72,88}},{{51,39},{56,53},{61,60}}};
 for(int k=0;k<2;k++){
  memset(state,0,sizeof state);
  for(int i=0;i<3;i++){
   memset(img,0,sizeof img);
   projectile(streaks[k][i][0],streaks[k][i][1]);
   assert(!royale_flight(&img[0][0][0],W,H,W*4,state,k?200:100));
  }
 }
 // An occluded launch needs a descending arc and visible barrel details.
 const int fragment[][2]={{31,66},{30,71},{29,76},{27,81},{26,88}};
 // Plain, gold with band, green with band, and a gold streak without a band.
 for(int style=0;style<4;style++){
  memset(state,0,sizeof state);
  int hit=0;
  for(int i=0;i<5;i++){
   memset(img,0,sizeof img);
   int x=fragment[i][0],y=fragment[i][1];
   projectile(x,y);
   if(style)for(int j=-2;j<=2;j++)for(int k=-1;k<=1;k++){
    uint8_t *q=img[(y+j)*H/208][(x+k)*W/96];
    if(style!=2){q[2]=255;q[1]=185;}
    else {q[2]=85;q[1]=155;}
   }
   if(style==1 || style==2)for(int j=-3;j<=3;j++)for(int k=-3;k<=3;k+=6)
    memset(img[(y+j)*H/208][(x+k)*W/96],125,3);
   hit|=royale_flight(&img[0][0][0],W,H,W*4,state,100);
  }
  assert(hit==(style==1 || style==2));
 }
 // Replay of a launch over the enemy King that was still airborne at
 // 1.8 seconds. Both directions should predict a center drop before impact.
 const int arc[][2]={{50,32},{52,33},{52,34},{52,35},{54,36},{55,37},{58,38},{58,39},
                     {59,40},{59,41},{60,42},{61,46},{61,49},{63,52},{64,55},{66,59},
                     {67,64},{67,68},{67,73},{69,79},{69,84},{71,91},{72,95},{75,100}};
 for(int mirror=0;mirror<2;mirror++){
  memset(state,0,sizeof state);
  int predicted=0;
  for(int t=0;t<24;t++){
   memset(img,0,sizeof img);
   projectile(mirror?96-arc[t][0]:arc[t][0],arc[t][1]);
   int side=royale_flight(&img[0][0][0],W,H,W*4,state,100);
   if(!side)continue;
   assert(side==2-mirror);
   int *meta=state+96*144;
   if(abs(meta[8]-(mirror?20:76))<=4 && abs(meta[9]-130)<=8 &&
      t*100+meta[5]>=2400 && t*100+meta[5]<=2900) predicted++;
  }
  assert(predicted>=2);
 }
 memset(img,0,sizeof img);
 puts("PASS: both lanes, long and sparse throws, post-impact stalls, central miss and stale frames");
}
static void check_bridge(void){
 const uint8_t *p=&img[0][0][0];
 uint8_t bank[144],matches[1],bridge[1];
 const int cases[][3]={{122,527,1},{540,527,2},{270,527,0},{270,815,0},
                       {85,527,4},{577,527,8},{301,559,16},{301,527,0}};
 for(size_t i=0;i<sizeof cases/sizeof cases[0];i++){
  int x=cases[i][0],y=cases[i][1];
  memset(img,0,sizeof img);
  if(cases[i][2]==16) bar(x,y,44,7); else level(x,y);
  for(int j=15;j<88;j++)for(int k=-34;k<35;k++)
   for(int ch=0;ch<3;ch++)img[y+j][x+k][ch]=((k+36)/9+j/10)%2*180+40;
  assert(royale_sample(p,W,H,W*4,(double)x/W,(y+.06*W)/H,.08,bank));
  bridge[0]=3;
  royale_scan_bridge(p,W,H,W*4,bank,1,NULL,NULL,matches,bridge);
  assert((matches[0]&3)==(x>360?2:1));
  assert(bridge[0]==cases[i][2]);
 }
 memset(img,0,sizeof img);
 puts("PASS: five bridge placements tied to matching targets, off-target contacts excluded");
}
static void check_rider(void){
 const uint8_t *p=&img[0][0][0];
 uint8_t bank[288],hits[2],roles[2]={ROYALE_RIDER,ROYALE_RIDER};
 int32_t rider[4],details[4],counts[2];
 for(int lane=0;lane<2;lane++){
  int x=lane?603:117;
  int y=615;
  memset(img,0,sizeof img);
  level(x,y);
  level(lane?550:170,815); // A different troop is already near the tower.
  for(int j=15;j<88;j++)for(int k=-34;k<35;k++)
   for(int ch=0;ch<3;ch++)img[y+j][x+k][ch]=((k+36)/9+j/10)%2*180+40;
  assert(royale_sample(p,W,H,W*4,(double)x/W,(y+.06*W)/H,.08,bank));
  memcpy(bank+144,bank,144);
  roles[1]=ROYALE_RIDER;
  royale_scan_lanes(p,W,H,W*4,bank,2,counts,details,hits,NULL,roles,rider);
  assert(hits[0]==(1<<lane) && !hits[1]);
  assert(details[lane]>500 && rider[lane]>385 && rider[lane]<405);
  assert(abs(rider[2+lane]-x*1000/W)<12 && !rider[1-lane] && !rider[3-lane]);
  roles[1]=ROYALE_ICE_GOLEM;
  royale_scan_lanes(p,W,H,W*4,bank,2,counts,details,hits,NULL,roles,rider);
  assert(!hits[0] && !hits[1] && !rider[0] && !rider[1]);
 }
 memset(img,0,sizeof img);
 puts("PASS: both rider paths, separate lead badge, same-card variants and cross-card ambiguity");
}
int main(){
 check_king_swarm();
 check_rider();
 check_bridge();
 flight();
 test_deck();
 level(160,708);level(160,745);level(550,647);level(550,684);
 int32_t counts[2], tracked[4];
 level(160,795);
 level(550,300);
 royale_track(&img[0][0][0],W,H,W*4,NULL,0,counts,tracked);
 assert(counts[0]==(3<<10) && counts[1]==(2<<10));
 memset(img,0,sizeof img);
 level(160,708);level(160,745);level(550,647);level(550,684);
 int both=check(NULL,0);
 assert((both&3)==3 && ((both>>16)&3)==3);
 memset(img,0,sizeof img);
 level(260,300);assert(check(NULL,0)==(1<<14));
 memset(img,0,sizeof img);
 puts("PASS: full health enemy badges on both lanes and early warning");
 int32_t details[4];
 level(160,600);
 for(int y=595;y<=605;y++)for(int x=171;x<=210;x++){
  uint8_t *q=img[y][x];
  q[0]=x<179?96:69;q[1]=x<179?44:40;q[2]=x<179?240:85;
 }
 royale_track(&img[0][0][0],W,H,W*4,NULL,0,NULL,details);
 assert(details[0]>370 && details[0]<395 && details[2]>=5 && details[2]<=30 && details[3]==-1);
 // A wounded rear unit must not hide a closer badge with no readable bar.
 for(int y=585;y<=615;y++) memcpy(img[y]+520,img[y]+150,64*sizeof img[0][0]);
 royale_track(&img[0][0][0],W,H,W*4,NULL,0,NULL,details);
 assert(details[3]>=5 && details[3]<=30);
 level(530,800);
 royale_track(&img[0][0][0],W,H,W*4,NULL,0,NULL,details);
 assert(details[1]>500 && details[3]==-1);
 assert(details[0]<395 && details[2]>=5 && details[2]<=30);
 memset(img,0,sizeof img);
 check_monk();
 check_dimmed();
 check_health();
 assert(check(NULL,0)==0);
 // The placement boundary can fragment into short red runs at the river.
 bar(74,714,32,7);bar(487,714,40,7);bar(634,714,38,7);
 assert(check(NULL,0)==0);
 level(160,714);
 assert((check(NULL,0)&3)==1);
 memset(img,0,sizeof img);
 // One right-lane rider. Its bar midpoint crosses the wide-path cutoff.
 level(558,850);bar(589,847,38,7);
 int normal=check(NULL,0);
 assert(((normal>>18)&3)==2 && ((normal>>20)&3)==0);
 level(610,805);
 assert(((check(NULL,0)>>20)&3)==2);
 memset(img,0,sizeof img);
 level(130,775);bar(160,772,36,7);
 assert(((check(NULL,0)>>18)&3)==1 && ((check(NULL,0)>>20)&3)==0);
 level(102,835);
 assert(((check(NULL,0)>>20)&3)==1);
 memset(img,0,sizeof img);
 puts("PASS: river boundary, badge-backed crossing and both lane paths");
 bar(140,780,44,7);assert(check(NULL,0)==(1|(1<<12)|(1<<18)));
 bar(540,890,46,8);assert(check(NULL,0)==(3|(3<<12)|(1<<18)));
 memset(img,0,sizeof img);
 bar(570,800,48,8);assert(check(NULL,0)==(2|(2<<12)|(2<<18)));
 memset(img,0,sizeof img);
 bar(160,798,150,6);bar(500,810,48,40);assert(check(NULL,0)==0);
 memset(img,0,sizeof img);
 bar(180,500,44,7);
 for(int y=512;y<580;y++)for(int x=150;x<210;x++)
 for(int k=0;k<3;k++)img[y][x][k]=((x/9+y/10)%2)*180+40;
 uint8_t bank[288];
 assert(royale_sample(&img[0][0][0],W,H,W*4,.25,(500+.06*W)/H,.08,bank));
 assert(check(bank,1)==(4|1024));
 memcpy(bank+144,bank,144);assert(check(bank,2)==1024);
 memset(bank,0,144);assert(check(bank,2)==(8|1024));
 uint8_t expanded[16*144]={0};
 memcpy(expanded+15*144,bank+144,144);
 int32_t lanes[2];
 assert(royale_track(&img[0][0][0],W,H,W*4,expanded,16,lanes,NULL)==((1<<29)|1024));
 assert(lanes[0]==(1<<29) && lanes[1]==0);
 assert(royale_track(&img[0][0][0],W,H,W*4,expanded,17,lanes,NULL)==0);
 uint8_t large[ROYALE_MAX_RIVALS*144]={0},matches[ROYALE_MAX_RIVALS]={0};
 memcpy(large+255*144,bank+144,144);
 assert(royale_scan(&img[0][0][0],W,H,W*4,large,256,lanes,details,matches)==1024);
 assert(matches[255]==1 && lanes[1]==0);
 // Even references beyond the legacy mask can confirm a river crossing.
 for(int y=486;y<585;y++) memcpy(img[y+213],img[y],sizeof img[y]);
 memset(img+486,0,99*sizeof img[0]);
 assert(royale_scan(&img[0][0][0],W,H,W*4,large,256,lanes,details,matches)==1);
 assert(matches[255]==1);
 for(int y=486;y<585;y++) memcpy(img[y],img[y+213],sizeof img[y]);
 memset(img+699,0,99*sizeof img[0]);
 // Same appearance at tower depth on each side. A bridge match alone
 // must not qualify as a tower hit.
 for(int y=486;y<585;y++){
  memcpy(img[y+450],img[y],sizeof img[y]);
  memcpy(img[y+450]+360,img[y],sizeof img[y]/2);
 }
 royale_scan(&img[0][0][0],W,H,W*4,large,256,lanes,details,matches);
 assert(matches[255]==15);
 memcpy(large,bank+144,144);
 royale_scan(&img[0][0][0],W,H,W*4,large,256,lanes,details,matches);
 assert(!matches[0] && !matches[255]);
 assert(!royale_scan(&img[0][0][0],W,H,W*4,large,257,lanes,details,matches));
 puts("PASS: 256 references, cross-bank ambiguity and upper bound");
 assert(check(NULL,1)==0);
 int32_t costs[]={2,4,5,3},roles[]={3,1,2,1};
 assert(royale_choice(costs,roles,8,3,2)==2);
 assert(royale_choice(costs,roles,7,3,2)==-1);
 assert(royale_choice(costs,roles,3,0,1)==3);
 assert(royale_choice(costs,roles,2,0,1)==-1);
 puts("Lane masks, invalid inputs, sample matching, ambiguity, reserve and defense tests passed");
}
