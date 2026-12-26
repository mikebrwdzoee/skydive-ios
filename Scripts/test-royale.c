// Host tests for the same routines linked into the iPhone target.
#include "../Examples/CellUseDemo/RoyaleVision.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { W = 720, H = 1560, S = W * 4 + 64, N = ROYALE_FEATURE_COUNT };
static uint8_t frame[H*S];
static void fill(int start,int end) {
    for(int y=1459;y<1467;y++) for(int x=start;x<end;x++) {
        uint8_t *p=frame+y*S+4*x;
        p[0]=203; p[1]=64; p[2]=212;
    }
}
static int meter(void) { return royale_meter(frame,W,H,S,0.20,0.95,1463.0/H); }
int main(void) {
    assert(royale_priority(8,2,4,9,3,2,0,0,0)>=0);
    assert(royale_priority(8,2,4,8,3,2,0,0,0)<0);
    assert(royale_priority(8,2,4,10,3,2,1,2,0)<0);
    assert(royale_priority(4,2,1,8,2,1,1,1,0)<0);
    assert(royale_priority(5,0,3,8,2,1,1,2,0)>royale_priority(3,1,2,8,2,1,1,2,0));
    uint8_t deck[N*8]={0}, test[N]={0};
    assert(!royale_sample(frame,W,H,S,0.3,0.85,0.1,test));
    memset(frame,128,sizeof frame);
    assert(!royale_sample(frame,W,H,S,0.3,0.85,0.1,test));
    assert(!royale_sample(frame,W,H,S,NAN,0.85,0.1,test));
    assert(!royale_sample(frame,W,H,S,0.99,0.85,0.1,test));
    assert(!royale_sample(frame,W,H,200,0.3,0.85,0.1,test));
    assert(!royale_sample(NULL,W,H,S,0.3,0.85,0.1,test));
    // Four distinct manufactured patterns and shaded copies at shifted centers.
    for(int i=0;i<4;i++) {
        int cx=216+122*i, cy=1326;
        for(int y=-55;y<55;y++) for(int x=-48;x<48;x++) {
            uint8_t *p=frame+(cy+y)*S+4*(cx+x);
            int bright=(i==0 ? x>0 : i==1 ? y>0 : i==2 ? y<0 : x<0);
            p[0]=p[1]=p[2]=bright ? 210 : 40;
        }
        assert(royale_sample(frame,W,H,S,(double)cx/W,0.85,0.1,deck+N*i));
    }
    for(int i=0;i<4;i++) {
        assert(royale_sample(frame,W,H,S,(217.0+122*i)/W,0.85,0.1,test));
        for(int j=0;j<N;j++) test[j]-=12;
        assert(royale_match(test,deck,4)==i);
    }
    // High-frequency synthetic portrait, dimmed by 35% with a five-pixel diagonal error.
    for(int y=-64;y<=64;y++) for(int x=-50;x<=50;x++) {
        uint8_t *p=frame+(1050+y)*S+4*(360+x);
        int tile=(((x+60)/12)+((y+72)/12))%2;
        p[0]=tile ? 240 : 42; p[1]=tile ? 193 : 30; p[2]=tile ? 130 : 31;
    }
    assert(royale_sample(frame,W,H,S,0.5,1050.0/H,0.10,deck+4*N));
    for(int y=-64;y<=64;y++) for(int x=-50;x<=50;x++) {
        uint8_t *p=frame+(1050+y)*S+4*(360+x);
        for(int c=0;c<3;c++) p[c]=(uint8_t)(p[c]*65/100);
    }
    int checked=0, missed=0;
    for(int x=-5;x<=5;x+=5) for(int y=-5;y<=5;y+=5) {
        double u=(360.0+x)/W, v=(1050.0+y)/H;
        if (!royale_sample(frame,W,H,S,u,v,0.10,test)) memset(test,0,N);
        if(royale_match(test,deck,5)!=4) missed++;
        assert(royale_recognize(frame,W,H,S,u,v,test,deck,5)==4);
        checked++;
    }
    assert(checked==9 && missed>0);
    printf("PASS: %d/9 shifted, dimmed portraits (%d recovered from center-only misses)\n",checked,missed);
    memcpy(deck+5*N,deck+4*N,N);
    assert(royale_recognize(frame,W,H,S,365.0/W,1055.0/H,test,deck,6)==-1);
    assert(royale_recognize(frame,W,H,S,0.5,0.7,test,deck,9)==-1);
    memcpy(deck+4*N,deck,N);
    assert(royale_match(deck,deck,5)==-1);
    assert(royale_match(deck,deck,9)==-1);
    assert(royale_match(deck,deck,0)==-1);
    memset(test,120,sizeof test);
    assert(royale_match(test,deck,4)==-1);
    assert(meter()==-1);
    for(int level=1;level<=10;level++) {
        fill(144,144+54*level);
        assert(meter()==level);
        assert(royale_meter(frame,W,H,S,0.20,0.95,1468.0/H)==level);
        assert(royale_meter(frame,W,H,S,0.20,0.95,1458.0/H)==level);
    }
    memset(frame,0,sizeof frame);
    fill(193,684);
    assert(meter()==10); // full bar with the leading counter covering 9 percent
    memset(frame,0,sizeof frame);
    fill(193,468);
    assert(meter()==-1); // do not guess for a partial bar
    for(int level=2;level<=8;level++){
        memset(frame,0,sizeof frame);
        int edge=144+54*level;
        fill(144,155); fill(182,edge);
        for(int y=1459;y<1467;y++){
            for(int x=edge;x<684;x++){
                uint8_t *pixel=frame+y*S+4*x;
                pixel[0]=125;pixel[1]=52;pixel[2]=9;
            }
        }
        assert(meter()==-1);
        for(int y=1459;y<1467;y++) memset(frame+y*S+4*157,245,4*18);
        assert(meter()==level);
    }
    puts("PASS: compressed counter over partial elixir with blue track validation");
    memset(frame,0,sizeof frame);
    fill(144,295);fill(304,468);
    assert(meter()==6); // small divider
    fill(550,680);
    assert(meter()==-1); // distant magenta region
    assert(royale_meter(frame,W,H,S,0.8,0.2,0.94)==-1);
    assert(royale_meter(frame,W,H,S,0.2,0.95,INFINITY)==-1);
    assert(royale_meter(frame,W,H,S,0.2,0.95,0.3)==-1);
    int32_t c[]={4,5,2,0},r[]={1,2,3,0};
    assert(royale_choice(c,r,7,3,1)==0);
    assert(royale_choice(c,r,7,3,2)==-1);
    assert(royale_choice(c,r,8,3,2)==1);
    assert(royale_choice(c,r,8,3,3)==2);
    assert(royale_choice(c,r,1,0,3)==-1);
    assert(royale_choice(c,r,-1,0,2)==-1);
    assert(royale_choice(c,r,11,0,1)==-1);
    for(int e=0;e<=10;e++) for(int reserve=0;reserve<=10;reserve++) for(int intent=1;intent<=3;intent++) {
        int i=royale_choice(c,r,e,reserve,intent);
        assert(i==-1 || (i>=0 && i<3 && e-c[i]>=reserve && r[i]==intent));
    }
    puts("PASS: portraits, ambiguity, meter bounds, dividers and coaching (363 budget cases)");
    return 0;
}
