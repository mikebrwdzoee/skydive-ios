#include "RoyaleVision.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>

static bool valid(const uint8_t *p, int w, int h, int s) {
    return p && w>=120 && w<=8192 && h>=w && h<=16384 && s>=4*w && s<=131072;
}

// Average small patches inside the portrait, away from elixir badges and labels.
bool royale_sample(const uint8_t *p,int w,int h,int s,double x,double y,double span,uint8_t *out) {
    if (!valid(p,w,h,s) || !out || !(span>=0.04 && span<=0.2) ||
        !(x>=span*0.5 && x<=1-span*0.5 && y>=0.64*span && y<=1-0.64*span)) return false;
    int lo=765,hi=0;
    for (int j=0;j<8;j++) for (int i=0;i<6;i++) {
        int u=(int)(x*w+(i-2.5)*span*w/6), v=(int)(y*h+(j-3.5)*span*w/6);
        int d=(int)(span*w/22);
        if (u-d<0 || u+d>=w || v-d<0 || v+d>=h) return false;
        int brightness=0;
        for (int c=0;c<3;c++) {
            int total=0;
            for (int dy=-1;dy<=1;dy++) for (int dx=-1;dx<=1;dx++)
                total+=p[(v+dy*d)*s+4*(u+dx*d)+c];
            int a=total/9;
            *out++=(uint8_t)a;
            brightness+=a;
        }
        if (brightness<lo) lo=brightness;
        if (brightness>hi) hi=brightness;
    }
    return hi-lo>=72;
}

// Score texture after compensating for some of the darkening caused by dimmed cards.
// Penalize large exposure changes. An unrelated or uniform portrait still fails.
typedef struct { int mean, deviation; } Exposure;

static Exposure exposure(const uint8_t *a) {
    const int n=ROYALE_FEATURE_COUNT;
    int mean=0, deviation=0;
    for(int i=0;i<n;i++) mean+=a[i];
    mean/=n;
    for(int i=0;i<n;i++) deviation+=abs(a[i]-mean);
    return (Exposure){mean,deviation};
}

static int adjusted_distance(const uint8_t *a,Exposure ea,const uint8_t *b,Exposure eb) {
    const int n=ROYALE_FEATURE_COUNT;
    int ma=ea.mean, mb=eb.mean, da=ea.deviation, db=eb.deviation;
    if (da<6*n || db<6*n) return 1000000;
    int gain=256*da/db;
    if (gain<144) gain=144;
    if (gain>400) gain=400;
    int error=0;
    for (int i=0;i<n;i++) error+=abs((a[i]-ma)-(b[i]-mb)*gain/256);
    return error+n*abs(ma-mb)/5+n*abs(256-gain)/48;
}

static int distance(const uint8_t *a,const uint8_t *b) {
    return adjusted_distance(a,exposure(a),b,exposure(b));
}

static int winner(const int *scores,int count) {
    const int n=ROYALE_FEATURE_COUNT;
    int best=1000000,second=best,idx=-1;
    for (int k=0;k<count;k++) {
        int error=scores[k];
        if (error<best) { second=best; best=error; idx=k; }
        else if(error<second) second=error;
    }
    return best<23*n && second-best>4*n ? idx : -1;
}

int royale_match(const uint8_t *a,const uint8_t *bank,int count) {
    if (!a || !bank || count<1 || count>8) return -1;
    int scores[8];
    for (int i=0;i<count;i++) scores[i]=distance(a,bank+ROYALE_FEATURE_COUNT*i);
    return winner(scores,count);
}

// Accept the center immediately for a strong, unique match. Otherwise compare
// nearby crops. Competing references are compared across all offsets together.
int royale_recognize(const uint8_t *p,int w,int h,int stride,double cx,double cy,
                     const uint8_t *center,const uint8_t *bank,int count) {
    if (!center || !bank || !valid(p,w,h,stride) || count<1 || count>8) return -1;
    int scores[8];
    const int n=ROYALE_FEATURE_COUNT;
    for (int i=0;i<count;i++) scores[i]=distance(center,bank+n*i);
    int top=winner(scores,count);
    if (top>=0 && scores[top]<9*n) return top;
    for (int y=-1;y<=1;y++) for (int x=-1;x<=1;x++) {
        if (!x && !y) continue;
        uint8_t sample[ROYALE_FEATURE_COUNT];
        if (!royale_sample(p,w,h,stride,cx+0.007*x,cy+0.007*y*w/h,0.10,sample)) continue;
        for (int i=0;i<count;i++) {
            int candidate=distance(sample,bank+n*i)+n;
            if (candidate<scores[i]) scores[i]=candidate;
        }
    }
    return winner(scores,count);
}

// Five dimmed samples per card. Compare different forms of one card
// together so they cannot tie each other or hide a closer rival.
int royale_dimmed(const uint8_t *p,int w,int h,int stride,double cx,double cy,
                  const uint8_t *bank,int count) {
    if(!valid(p,w,h,stride) || !bank || count<1 || count>8) return -1;
    int scores[8];
    for(int i=0;i<count;i++) scores[i]=1000000;
    // The recharge wedge crosses the left half of a gray card. Combine the
    // brighter and darker examples of the same portrait at this boundary.
    const int n=ROYALE_FEATURE_COUNT;
    static const uint8_t blank[ROYALE_FEATURE_COUNT]={0};
    enum { variants=4 };
    uint8_t partial[8][variants][ROYALE_FEATURE_COUNT];
    const uint8_t *refs[8][5+variants];
    int sizes[8]={0};
    for(int i=0;i<count;i++) {
        const uint8_t *forms=bank+i*5*n;
        for(int j=0;j<5;j++) {
            if(memcmp(forms+j*n,blank,n)) refs[i][sizes[i]++]=forms+j*n;
        }
        if(sizes[i]<2) continue;
        for(int b=0;b<n;b++){
            int high=refs[i][0][b],low=high;
            for(int j=1;j<sizes[i];j++){
                int other=refs[i][j][b];
                if(other>high) high=other;
                if(other<low) low=other;
            }
            // Doubled coordinates about the center of the 6 x 8 grid.
            int x=(b/3)%6*2-5, y=b/18*2-7;
            partial[i][0][b]=x<0 ? high : low;
            partial[i][1][b]=x<0 && y < -x ? high : low;
            partial[i][2][b]=x<0 || y < -x ? high : low;
            partial[i][3][b]=x<0 && y < x ? high : low;
        }
        for(int k=0;k<variants;k++) refs[i][sizes[i]++]=partial[i][k];
    }
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
        uint8_t patch[ROYALE_FEATURE_COUNT];
        if(!royale_sample(p,w,h,stride,cx+.007*x,cy+.007*y*w/h,.10,patch)) continue;
        int color=0;
        for(int j=0;j<144;j+=3) color+=abs(patch[j]-patch[j+2]);
        if(color>48*10) continue;
        for(int i=0;i<count;i++) for(int j=0;j<sizes[i];j++) {
            const uint8_t *ref=refs[i][j];
            int score=distance(patch,ref)+(x || y ? ROYALE_FEATURE_COUNT : 0);
            if(score<scores[i]) scores[i]=score;
        }
    }
    return winner(scores,count);
}

// 100 columns with five vertical samples. A few dividers can interrupt a filled bar.
static int meter_strip(const uint8_t *p,int w,int h,int s,double l,double r,double y) {
    if (!valid(p,w,h,s) || !(l>=0 && r<=1 && r-l>=0.25 && y>0.5 && y<0.995)) return -1;
    int mid=(int)(y*h), d=w/600+1, end=0,gap=0,outside=0,masked=0,digits=0,tail=0;
    if (mid-2*d<0 || mid+2*d>=h) return -1;
    for(int i=0;i<100;i++) {
        int x=(int)(w*(l+(r-l)*(i+0.5)/100));
        int hits=0,white=0,blue=0;
        for(int j=-2;j<=2;j++) {
            const uint8_t *q=p+(mid+j*d)*s+x*4;
            white+=q[0]>180 && q[1]>180 && q[2]>180;
            blue+=q[0]>90 && q[0]>q[2]+60 && q[0]>q[1]+38 && q[1]<120;
            hits+=(q[0]>120 && q[2]>120 && q[0]>q[1]+30 && q[2]>q[1]+30);
        }
        if(i<10 && white>0) digits++;
        tail = blue>=3 ? tail+1 : (i>=98 ? tail : 0);
        if (hits>=3) {
            // The two-digit counter can obscure the first segment only.
            if (gap>=5 && i<=10) {masked=1;end=i+1;gap=0;}
            else if (gap>=5) outside++;
            else {end=i+1;gap=0;}
        } else gap++;
    }
    // Compressed numerals can hide five or more columns even at 2 or 6.
    // Bridge that gap only if both the white counter and the unspent
    // blue track agree with the measured end of the pink run.
    if(masked && end<95 && (digits<2 || end<10 || tail<100-end-4)) return -1;
    if(outside>6 || end<5) return -1; // empty and absent bars cannot be distinguished
    return end/10;
}

// Check neighboring strips for a slightly misplaced marker, avoiding a guess
// when two visible regions disagree. Keep the lower adjacent integer at a boundary.
int royale_meter(const uint8_t *p,int w,int h,int s,double l,double r,double y) {
    if (!valid(p,w,h,s) || !(y>0.5 && y<0.995)) return -1;
    double step=(double)(w/200+1)/h;
    int middle=meter_strip(p,w,h,s,l,r,y);
    int above=meter_strip(p,w,h,s,l,r,y-step);
    int below=meter_strip(p,w,h,s,l,r,y+step);
    if (middle>=0) {
        if ((above>=0 && abs(above-middle)>1) || (below>=0 && abs(below-middle)>1)) return -1;
        if (above>=0 && above<middle) middle=above;
        if (below>=0 && below<middle) middle=below;
        return middle;
    }
    if (above>=0 && below>=0) return above==below ? above : -1;
    return above>=0 ? above : below;
}

// Role codes: 0 flexible, 1 defense, 2 pressure, 3 cycle. No phone events.
int royale_choice(const int32_t *cost,const int32_t *role,int e,int keep,int intent) {
    if(!cost || !role || e<0 || e>10 || keep<0 || keep>10 || intent<1 || intent>3) return -1;
    int pick=-1,score=-100;
    for(int i=0;i<4;i++) {
        if(cost[i]<1 || cost[i]>10 || cost[i]+keep>e || role[i]<0 || role[i]>3) continue;
        if(intent==3 && cost[i]>3) continue;
        if(intent!=3 && role[i]!=intent && role[i]!=0) continue;
        int value=(role[i]==intent?12:0)-cost[i];
        if(value>score){pick=i;score=value;}
    }
    return pick;
}

static bool enemy_red(const uint8_t *pixel) {
    return pixel[2]>170 && pixel[1]<77 && pixel[2]>pixel[1]+115 && pixel[2]>pixel[0]+70 && (pixel[0]>pixel[1]+22 || pixel[1]<10);
}

// Level badges remain visible on undamaged troops, before the health bar appears.
// A boosted enemy has golden level digits inside the same ruby frame.
static bool numeral(const uint8_t *q) {
    return q[2]>210 && q[1]>190 && (q[0]>182 || (q[2]>235 && q[0]<130 && q[2]>q[1]+10));
}
static bool ruby(const uint8_t *q) {
    return q[2]>90 && q[1]<96 && q[2]>q[1]+70 && q[2]>q[0]+35 && q[0]>=q[1]+5;
}
static bool badge(const uint8_t *q,int s,int d) {
    // White strokes enclosed on four sides by a dark-edged red badge.
    if (!ruby(q+4*d*4) && !ruby(q-4*d*4)) return false;
    int top=0,bottom=0,left=0,right=0,white=0,dark=0;
    for (int j=-5;j<=5;j++) for (int i=-5;i<=5;i++) {
        const uint8_t *b=q+j*d*s+i*d*4;
        if (abs(i)<=3 && abs(j)<=3 && numeral(b)) white++;
        if (!ruby(b)) continue;
        dark+=b[2]<165;
        top+=j<=-4; bottom+=j>=4;
        left+=i<=-4; right+=i>=4;
    }
    return top>=4 && bottom>=6 && left>=4 && right>=4 && white>=6 && dark>=8 &&
           top+bottom+left+right>=32;
}

// Compressed video blends the badge edges. Look for two red horizontal
// rails above and below a numeral with a dark outline.
static bool rails(const uint8_t *q,int s,int d) {
    if(!numeral(q)) return false;
    bool gold=q[0]<130;
    int top=0,bottom=0,ink=0,edges=0;
    for(int j=-5;j<=5;j++) for(int i=-4;i<=4;i++){
        const uint8_t *b=q+j*d*s+4*i*d;
        int r=b[2],g=b[1],blue=b[0];
        if(abs(j)<=3) ink+=numeral(b);
        if(r>78 && r<216 && g<94 && r>g+58 && r>blue+31 && blue>g-(gold?48:9)){
            top+=j<=-4;bottom+=j>=4;edges+=abs(i)==4 && abs(j)<=3;
        }
    }
    return top>=6 && bottom>=6 && ink>=12 && edges>=2;
}

// The small downward-pointing level tags have a red base and light
// digits, even when the top is obscured by the next unit in the stack.
static bool stacked(const uint8_t *p,int stride,int d) {
    int stroke=0,left=0,right=0,base=0;
    for(int j=-3;j<=3;j++) stroke+=numeral(p+j*d*stride);
    if(stroke<5) return false;
    for(int j=-3;j<=6;j++) for(int i=-6;i<=6;i++) {
        const uint8_t *q=p+j*d*stride+i*d*4;
        if(q[2]<78 || q[2]>210 || q[1]>105 || q[2]<q[1]+56 || q[2]<q[0]+35) continue;
        if(j>=3 && abs(i)<=4) base++;
        if(j<=2 && i<=-2) left++;
        if(j<=2 && i>=2) right++;
    }
    return left>=4 && right>=4 && base>=8;
}
// Stacked enemies at the King can extend below the normal lane scan.
// Count distinct level labels in a small box on each flank.

// Mean green channel from six enemy level-11 badges in the two Dec 29
// replays (yellow and white digits). Sample in 512-wide reference pixels.
static bool flank_badge(const uint8_t *q,int w,int stride) {
    static const uint8_t model[5][7]={
        {34,172,184,115,190,44,15},{41,181,213,25,229,41,15},
        {39,174,207,27,230,36,15},{44,84,76,28,104,31,17},
        {15,20,22,23,23,22,23}
    };
    if(q[1]>105 || q[2]<q[1]+55) return false;
    int loss=0, red=0;
    for(int j=0;j<5;j++){
        const uint8_t *row=q+((j-2)*3*w/512)*stride;
        for(int i=0;i<7;i++){
            const uint8_t *v=row+((i-3)*2*w/512)*4;
            loss+=abs(v[1]-model[j][i]);
            red+=v[2]>95 && v[2]>v[1]+55 && v[2]>v[0]+30;
        }
        if(loss>35*40) return false;
    }
    return red>=16;
}

int royale_king_swarm(const uint8_t *p,int w,int h,int s) {
    if(!valid(p,w,h,s)) return 0;
    int d=(w+177)/355;
    if(d<1) d=1;
    int bx[2][4],by[2][4],count[2]={0};
    for(int y=h*61/100; y<h*73/100; y++) {
        const uint8_t *row=p+y*s;
        for(int x=w/3; x<2*w/3; x++) {
            const uint8_t *q=row+x*4;
            if(!numeral(q) && (w<480 || !flank_badge(q,w,s))) continue;
            if(x>=w/2 && x<=w/2+12*d) {
                int duplicate=0;
                for(int k=0;k<count[0];k++)
                    duplicate |= x-bx[0][k]<=12*d && abs(y-by[0][k])<=9*d;
                if(duplicate) continue;
            }
            int side=x<w/2 ? 0 : 1;
            int i=0;
            while(i<count[side] && (abs(x-bx[side][i])>12*d || abs(y-by[side][i])>9*d)) i++;
            if(i<count[side] || (numeral(q) && !stacked(q,s,d))) continue;
            bx[side][i]=x;
            by[side][i]=y;
            if(++count[side]==4) return 1<<side;
        }
    }
    // A Graveyard can surround the King on both sides.
    if(count[0]+count[1]>=4) return count[0]>=count[1] ? 1 : 2;
    return 0;
}

#include "CrownWeights.h"

uint8_t royale_unit_family(const char *name) {
    if(name) for(size_t j=0;j<sizeof units/sizeof units[0];j++)
        if(!strcmp(name,units[j].name)) return units[j].family;
    return 0;
}

// Only run on enemy level badges rejected by the portrait matcher.
// Sample the same 60x60 window at every resolution, excluding the digits.
static int read_unit(const uint8_t *p,int w,int h,int s,int x,int y) {
    int xx[60], yy[60];
    for(int i=0;i<60;i++){
        xx[i]=x+((i+256-27)*w+256)/512-w/2;
        yy[i]=y+((i+11)*w+256)/512;
        if(xx[i]<0 || xx[i]>=w || yy[i]<0 || yy[i]>=h) return 0;
    }
    int v[144],total=0;
    for(int cell=0;cell<36;cell++){
        int sum[3]={0},dev=0;
        int left=cell%6*10,top=cell/6*10;
        for(int i=0;i<100;i++){
            const uint8_t *q=p+yy[top+i/10]*s+4*xx[left+i%10];
            for(int c=0;c<3;c++) sum[c]+=q[c];
        }
        for(int c=0;c<3;c++){
            v[3*cell+c]=(sum[c]+50)/100;
            total+=v[3*cell+c];
        }
        for(int i=0;i<100;i++){
            const uint8_t *q=p+yy[top+i/10]*s+4*xx[left+i%10];
            for(int c=0;c<3;c++) dev+=abs(q[c]-v[3*cell+c]);
        }
        v[108+cell]=(dev+75)/150;
    }
    for(int i=0;i<108;i++) v[i]-=(total+54)/108;
    int best=-100000000,second=best,id=0;
    for(size_t j=0;j<sizeof units/sizeof units[0];j++){
        int score=units[j].bias;
        for(int i=0;i<144;i++) score+=units[j].weight[i]*v[i];
        if(score>best){second=best;best=score;id=units[j].family;}
        else if(score>second) second=score;
    }
    return best>=32768 && best-second>=36045 ? id : 0;
}

static int identify(const uint8_t *p,int w,int h,int s,int x,int y,const uint8_t *bank,int count,uint8_t *matches,
                    const Exposure *refs,const uint8_t *families,int32_t *rider) {
    int scores[ROYALE_MAX_RIVALS];
    for(int k=0;k<count;k++) scores[k]=1000000;
    for(int j=12;j<=24;j++) for(int i=-3;i<=3;i++) {
        uint8_t patch[ROYALE_FEATURE_COUNT];
        if(!royale_sample(p,w,h,s,(double)x/w+i*.004,(y+j*w/300.0)/h,.08,patch)) continue;
        Exposure sample=exposure(patch);
        for(int k=0;k<count;k++){
            int d=adjusted_distance(patch,sample,bank+k*ROYALE_FEATURE_COUNT,refs[k]);
            if(d<scores[k]) scores[k]=d;
        }
    }
    // Two similar poses of the same troop used to veto each other.
    // Retain the best score in the first slot for stable frame-to-frame IDs.
    if(families) {
        int first[ROYALE_WITCH+1]={0};
        for(int k=0;k<count;k++) {
            int id=families[k];
            if(!id || id>ROYALE_WITCH) continue;
            if(!first[id]) { first[id]=k+1; continue; }
            int i=first[id]-1;
            if(scores[k]<scores[i]) scores[i]=scores[k];
            scores[k]=1000000;
        }
    }
    int best=winner(scores,count);
    int family=families && best>=0 ? families[best] : 0;
    int py=y*1000/h, px=x*1000/w, edgeX=px<500 ? px : 1000-px;
    // The broader threshold applies only to mobile units in a lane.
    // Require a narrow inner tower corridor for the additional Witch poses.
    int laneUnit=family>=ROYALE_RIDER && family<=ROYALE_MUSKETEER &&
                 py>=260 && py<=565 && edgeX>=70 && edgeX<=330;
    // A loose Musketeer match also accepted Archer Queen and Sparky.
    int limit=laneUnit ? (family==ROYALE_MUSKETEER ? 17 : 21) : 15;
    int witchWindow=family==ROYALE_WITCH && abs(edgeX*709/1000-205)<=24 && abs(py*1536/1000-327)<=46;
    if(witchWindow) limit=19;
    if(best<0 || scores[best]>=limit*ROYALE_FEATURE_COUNT) {
        if(!families || !matches) return -1;
        int unit=read_unit(p,w,h,s,x,y);
        if(!unit) return -1;
        // Honor hidden samples. A learned match only supplies lane identity.
        // Tower spells still require a precise visual match in the target zone.
        for(int k=0;k<count;k++) if(families[k]==unit){
            matches[k]|=x<w/2 ? 1 : 2;
            return k;
        }
        return -1;
    }
    if(rider && family==ROYALE_RIDER && laneUnit) {
        int i=x<w/2 ? 0 : 1;
        if(py>rider[i]) { rider[i]=py; rider[i+2]=px; }
    }
    if(matches) {
        int lane=x<w/2 ? 1 : 2;
        matches[best]|=lane;
        // Associate tower proximity with this match, never another troop in the lane.
        int edge=x<w/2 ? x : w-x;
        if(edge>=w*10/100 && edge<=w*34/100 && y*1000/h>=565 && y*1000/h<=665)
            matches[best]|=lane<<2;
        if((family==ROYALE_WITCH && abs(edge*709/w-205)<=23 && abs(y*1536/h-327)<=44) ||
           (abs(edge*709/w-151)<=32 && abs(y*1536/h-377)<=23) ||
           (abs(edge*709/w-209)<=18 && abs(y*1536/h-321)<=30))
            matches[best]|=lane<<4;
        if(edge>=w*12/100 && edge<=w*32/100 && y>=h*48/100 && y<=h*565/1000)
            matches[best]|=lane<<6;
    }
    return best;
}

static int legacy_bit(int best) {
    return best>=0 && best<16 ? 4<<(best<8 ? best : best+12) : 0;
}

static int region(int x,int y,int w,int h) {
    int lane=x<w/2 ? 1 : 2;
    if (y<h*295/1000) return lane<<14;
    if (y<h*36/100) return lane<<10;
    int mask=y>=h/2 ? lane|(lane<<12) : lane;
    // A troop label sits above its feet. Only mark a tower approach
    // in the lane corridor, never at center or already behind a tower.
    int edge=x<w/2 ? x : w-x;
    if (edge>=w*12/100 && edge<=w*32/100 && y>=h*48/100 && y<=h*565/1000) {
        mask|=lane<<18;
        // When the HP bar appears the badge shifts left. A normal
        // left-lane approach can therefore reach 18% of screen width.
        int outsidePercent=lane==1 ? 17 : 19;
        if (edge<w*outsidePercent/100) mask|=lane<<20;
    }
    return mask;
}

// A red level badge anchors the bar. Require a continuous pink run
// followed by a dark remainder on multiple rows. No bar means unknown.
static int troop_hp(const uint8_t *p,int w,int s,int x,int y,int d) {
    if(x+28*d>=w) return -1;
    int sum=0,rows=0;
    for(int j=-2;j<=3;j++) {
        int filled=0,empty=0;
        for(int i=6;i<25;i++) {
            const uint8_t *q=p+(y+j*d)*s+(x+i*d)*4;
            int b=q[0],g=q[1],r=q[2];
            if(!empty && r>=175 && r>g+42 && b>g+8 && b>65) filled++;
            else if(filled && r>=48 && r<=145 && g<=78 && r>g+20 && b>=g+5 && b<120) empty++;
        }
        if(filled>=1 && filled+empty>=17 && empty>=1) {
            rows++;
            sum+=100*filled/(filled+empty);
        }
    }
    return rows>=2 ? sum/rows : -1;
}

int royale_watch(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane) {
    return royale_track(p,w,h,s,bank,count,perLane,NULL);
}

int royale_track(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane,int32_t *details) {
    return royale_scan(p,w,h,s,bank,count,perLane,details,NULL);
}

int royale_scan(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane,int32_t *details,uint8_t *matches) {
    return royale_scan_bridge(p,w,h,s,bank,count,perLane,details,matches,NULL);
}

int royale_scan_bridge(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane,int32_t *details,uint8_t *matches,uint8_t *bridge) {
    return royale_scan_lanes(p,w,h,s,bank,count,perLane,details,matches,bridge,NULL,NULL);
}

int royale_scan_lanes(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane,int32_t *details,
                      uint8_t *matches,uint8_t *bridge,const uint8_t *families,int32_t *rider) {
    if(rider) memset(rider,0,4*sizeof(*rider));
    if(details) {details[0]=details[1]=0;details[2]=details[3]=-1;}
    if (perLane) perLane[0]=perLane[1]=0;
    if (!valid(p,w,h,s) || count<0 || count>(matches?ROYALE_MAX_RIVALS:16) || (count && !bank)) return 0;
    if(matches) for(int k=0;k<count;k++) matches[k]=0;
    if(bridge) for(int k=0;k<count;k++) bridge[k]=0;
    // Reuse each template's statistics across all 91 offsets and all badges.
    Exposure refs[ROYALE_MAX_RIVALS];
    for(int k=0;k<count;k++) refs[k]=exposure(bank+k*ROYALE_FEATURE_COUNT);
    int mask=0, budget=12;
    int d=(w+177)/355;
    if(d<1) d=1;
    int bx[32],by[32],n=0,seen=0;
    for (int y=h*15/100;y<h*68/100;y++) {
        const uint8_t *row=p+y*s;
        for (int x=w*7/100;x<w*93/100;x++) {
            if (!numeral(row+4*x) && !numeral(row+4*(x-d)) && !numeral(row+4*(x+d))) continue;
            // Tower HP labels and level icons are not troops.
            if (y>=h*15/100 && y<h*24/100 && ((x>w/8 && x<w*27/100) || (x>w*73/100 && x<w*87/100))) continue;
            if (!badge(row+4*x,s,d) && (y<h*29/100 || !rails(row+4*x,s,d))) continue;
            // Require a vertical numeral stroke, not a round skull or glint.
            int stroke=0;
            for(int i=-3;i<=3;i++) {
                int hits=0;
                for(int j=-3;j<=3;j++) hits+=numeral(row+j*d*s+4*(x+i*d));
                if(hits>stroke) stroke=hits;
            }
            if(stroke<5 && (!numeral(row+4*x) || row[4*x]>=130 || stroke<4)) continue;
            if (!badge(row+4*x,s,d) && row[4*x]>=130 && row[4*x+1]<220) continue;
            int k=0;
            while (k<n && (abs(bx[k]-x)>10*d || abs(by[k]-y)>8*d)) k++;
            if (k<n || n==32) continue;
            // A compressed skull on a Barrel can resemble another level tag.
            // Suppress a weak second mark immediately under a readable bar.
            if(!badge(row+4*x,s,d) && n && abs(bx[n-1]-x)<9*d &&
               y-by[n-1]>=38*d && y-by[n-1]<=60*d &&
               troop_hp(p,w,s,bx[n-1],by[n-1],d)>=0 && troop_hp(p,w,s,x,y,d)<0) continue;
            bx[n]=x; by[n]=y; n++;
            int lane=x<w/2 ? 0 : 1;
            mask|=region(x,y,w,h);
            if(details && y*1000/h>details[lane]) {
                details[lane]=y*1000/h;
                details[lane+2]=troop_hp(p,w,s,x,y,d);
            }
            if (y>=h*295/1000) {
                if (seen & (1<<lane)) mask|=1<<(16+lane);
                seen|=1<<lane;
                // Sample masks leave bits 10...15 free in each lane.
                // Count distinct badges, never additional rows of a health bar.
                if(perLane && details) perLane[lane]+=1<<10;
            }
            if (count && budget>0) {
                budget--;
                int best=identify(p,w,h,s,x,y,bank,count,matches,refs,families,rider);
                // The badge sits above and left of the building on BOTH sides.
                // Use the exact matched sample rather than another badge in that lane.
                if(bridge && best>=0) {
                    int cx=x*720/w,cy=y*1558/h;
                    if(abs(cy-527)<=16) {
                        if(abs(cx-(lane ? 540 : 122))<=16) bridge[best]|=1<<lane;
                        if(abs(cx-(lane ? 577 : 85))<=16) bridge[best]|=4<<lane;
                    }
                }
                int sample=legacy_bit(best);
                mask|=sample;
                if(perLane) perLane[lane]|=sample;
            }
        }
    }
    int step=w/300+1;
    for (int y=h*295/1000;y<h*68/100;y+=step) {
        const uint8_t *row=p+y*s;
        for (int x=w/20;x<19*w/20;x++) {
            if (!enemy_red(row+4*x)) continue;
            int left=x;
            while (x<w && enemy_red(row+4*x)) x++;
            int span=x-left, mid=left+span/2;
            if (span<w*3/100 || span>w/10 || mid<=w/10 || mid>=9*w/10) continue;
            if (!enemy_red(row+step*s+mid*4) ||
                enemy_red(row-4*step*s+mid*4) || enemy_red(row+4*step*s+mid*4)) continue;
            // While a troop is selected the river boundary fragments into
            // short red runs. In that strip require a badge or visual match.
            int river=y>=h*449/1000 && y<=h*469/1000;
            int flags=region(mid,y,w,h);
            // The health bar extends right of its level badge. On the
            // right lane its midpoint can falsely imply an outside path.
            for(int k=0;k<n;k++) {
                if(abs(by[k]-y)<=6*d && left>=bx[k] && left-bx[k]<=10*d) {
                    flags=region(bx[k],by[k],w,h);
                    break;
                }
            }
            if(!river) mask|=flags;
            if (count && budget>0) {
                budget--;
                int best=identify(p,w,h,s,mid,y,bank,count,matches,refs,NULL,NULL);
                // Inside-left replay has a readable bar but an obscured badge.
                // Its own crop must match. No extrapolation to the other side.
                if(bridge && best>=0 && abs(mid*720/w-301)<=14 && abs(y*1558/h-558)<=12)
                    bridge[best]|=16;
                if(river && best>=0) mask|=flags;
                int sample=legacy_bit(best);
                mask|=sample;
                if(perLane) perLane[mid<w/2 ? 0 : 1]|=sample;
            }
        }
    }
    return mask;
}

int royale_arena(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count) {
    return royale_watch(p,w,h,s,bank,count,NULL);
}

static int surface(const uint8_t *p,int w,int h,int s,const uint8_t *anchors,int bytes,bool alternate) {
    if (!valid(p,w,h,s) || !anchors || bytes != 3*ROYALE_FEATURE_COUNT ||
        fabs((double)h/w-1536.0/709)>0.018) return -1;
    // Check the fixed rail between chat and the hand, never the moving
    // preview. Keep the 432-byte profile format for installed decks.
    int rail=0;
    for(int y=1280;y<=1360;y+=8) {
        const uint8_t *q=p+(y*h/1536)*s+4*(122*w/709);
        rail+=q[0]>80 && q[0]>q[1]+22 && q[1]>q[2]+22;
    }
    if(rail<7) return -1;
    const int px[]={65,0,356},py[]={1326,0,1090};
    for (int k=0;k<(alternate?1:3);k+=2) {
        uint8_t patch[ROYALE_FEATURE_COUNT];
        if(!royale_sample(p,w,h,s,px[k]/709.,py[k]/1536.,0.10,patch) ||
           royale_match(patch,anchors+k*ROYALE_FEATURE_COUNT,1)!=0) return -1;
    }
    if (alternate) {
        // Next varies with the preview portrait. Never use it in this path.
        // The king portrait changes when animated. Check the match clock,
        // solo king level and meter independently of that artwork.
        int white=0,dark=0,gold=0;
        for(int y=h*130/1536;y<h*175/1536;y++) for(int x=w*600/709;x<w*700/709;x++) {
            const uint8_t *q=p+y*s+4*x;
            white+=q[0]>185 && q[1]>185 && q[2]>185;
            dark+=q[0]<80 && q[1]<90 && q[2]<110;
        }
        for(int y=h*1144/1536;y<h*1184/1536;y++) for(int x=w*335/709;x<w*374/709;x++) {
            const uint8_t *q=p+y*s+4*x;
            gold+=q[2]>185 && q[1]>140 && q[0]<125;
        }
        double scale=(double)w*w/(709.*709.);
        // A king activation moves the level left and reveals a cyan HP bar.
        int level=0,blue=0;
        for(int y=h*1140/1536;y<h*1187/1536;y++) {
            for(int x=w*274/709;x<w*438/709;x++) {
                const uint8_t *q=p+y*s+x*4;
                if(x<w*315/709) level+=q[2]>185 && q[1]>140 && q[0]<125;
                else blue+=q[0]>165 && q[1]>125 && q[0]>q[2]+65;
            }
        }
        bool activated=level>=160*scale && blue>=110*scale;
        if(white<180*scale || dark<300*scale || (!activated && gold<180*scale) ||
           royale_meter(p,w,h,s,190./709,685./709,1471./1536)<0) return -1;
    }
    int peak=0;
    for(int y=710*h/1536;y<=757*h/1536;y++){
        int hits=0;
        for(int x=35;x<675;x+=10) {
            const uint8_t *q=p+y*s+4*(x*w/709);
            if(q[2]>195 && q[2]>q[1]+95 && q[2]>q[0]+85) hits++;
        }
        if(hits>peak) peak=hits;
    }
    if(peak>=46) return 1;
    // One fallen enemy Princess Tower produces a step-shaped placement
    // line. Confirm both horizontal segments and the central riser.
    if(peak>=18 && peak<=40) {
        int lower[2]={0},upper[2]={0},riser=0;
        for(int y=510*h/1536;y<=757*h/1536;y++) {
            if(y>580*h/1536 && y<710*h/1536) continue;
            int hits[2]={0};
            for(int x=35;x<675;x+=10) {
                const uint8_t *q=p+y*s+4*(x*w/709);
                if(q[2]>195 && q[2]>q[1]+95 && q[2]>q[0]+85) hits[x>=355]++;
            }
            int *row=y>=710*h/1536?lower:upper;
            for(int i=0;i<2;i++) if(hits[i]>row[i]) row[i]=hits[i];
        }
        for(int x=340*w/709;x<=370*w/709;x++) {
            int hits=0;
            for(int y=585;y<705;y+=5) {
                const uint8_t *q=p+(y*h/1536)*s+4*x;
                hits+=q[2]>195 && q[2]>q[1]+95 && q[2]>q[0]+85;
            }
            if(hits>riser) riser=hits;
        }
        for(int i=0;i<2;i++) if(lower[i]>=18 && lower[1-i]<10 &&
            upper[1-i]>=20 && riser>=14) return 1;
    }
    return peak<9 ? 0 : -1;
}

int royale_surface(const uint8_t *p,int w,int h,int s,const uint8_t *anchors,int bytes) {
    return surface(p,w,h,s,anchors,bytes,false);
}
int royale_solo_hud(const uint8_t *p,int w,int h,int s,const uint8_t *anchors,int bytes) {
    return surface(p,w,h,s,anchors,bytes,true);
}

int royale_priority(int cost,int role,int kind,int e,int reserve,int focus,int defense,int threat,int anticipated) {
    if (kind<0 || kind>5 || cost<1 || cost>e || e>10) return -1;
    if (defense) {
        if (kind>=4 || (threat==1 && kind==1)) return -1;
        int value=45-cost*2+(role==1?10:0);
        if ((threat==1 || threat==3) && (kind==2 || kind==3)) value+=30;
        if (threat==2 && kind==3) value+=42;
        if ((threat==2 || threat==4) && kind==1) value+=25;
        return value;
    }
    if (e<9 && cost+reserve>e) return -1;
    if (e<8 && kind>=4) return -1;
    if (e<8 && role!=focus && role!=0 && !(focus==3 && cost<=3)) return -1;
    int value=50-cost+(role==focus?8:0);
    if (e>=8 && kind==5) value+=18;
    if (e>=9 && kind==4 && !anticipated) value+=26;
    if (anticipated && (kind>=4 || (anticipated==1 && kind==2) || (anticipated==2 && kind==3))) value-=24;
    return value;
}

// Solo only. Scan a narrow band for the level emblem and the colored
// health bar. Never infer a full King from an absent bar.
int royale_king(const uint8_t *p,int w,int h,int s,int enemy) {
    if(!valid(p,w,h,s) || (enemy!=0 && enemy!=1)) return -1;
    int first=enemy?146:1138,last=enemy?209:1188;
    int rows=0,sum=0;
    for(int y=first;y<=last;y++) {
        const uint8_t *row=p+(y*h/1536)*s;
        int gold=0,fill=0,empty=0;
        for(int x=274;x<426;x++) {
            const uint8_t *q=row+4*(x*w/709);
            int b=q[0],g=q[1],r=q[2];
            if(x<313) {gold+=r>180 && g>125 && b<120; continue;}
            if(enemy) {
                fill+=r>175 && r>g+85 && b>g+17;
                empty+=r>50 && r<146 && r>g+22 && g<81 && b<116;
            } else {
                fill+=b>170 && b>r+57 && g>r+39;
                // The depleted part is brown on the festive arena.
                empty+=(b>70 && b<150 && g<110 && b>r+22) ||
                       (r>=81 && r<=119 && g>=65 && g<=100 && b>=54 && b<=95 && r>g && g>b);
            }
        }
        if(gold>=6 && fill>=3 && fill+empty>=103) {
            rows++;
            sum+=100*fill/(fill+empty);
        }
    }
    return rows>=3 ? sum/rows : -1;
}

int royale_health(const uint8_t *p,int w,int h,int s,int index,int duo) {
    if (!valid(p,w,h,s) || index<0 || index>3) return -1;
    int blue=index<2, right=index%2;
    int x0=duo?(right?514:125):(right?527:116);
    int y0=blue?(duo?972:965):(duo?(right?335:360):315);
    int length=duo?89:90;
    int best=-1, amount=-1, run=0;
    for(int y=y0-(duo?13:(blue?13:51));y<=y0+(duo?13:26);y++){
        int visible=0,level=0,gold=0;
        for(int x=-21;x<length;x++){
            const uint8_t *q=p+(y*h/1536)*s+4*((x0+x)*w/709);
            int r=q[2],g=q[1],b=q[0];
            if(x<0){ gold+= r>155 && g>108 && b+46<g; continue; }
            int fill=blue?(b>170 && b>r+57 && g>r+39):(r>175 && r>g+85 && b>g+17);
            int blank=blue?(b>70 && b<150 && b>r+22 && g<110):(r>50 && r<146 && r>g+22 && g<81 && b<116);
            visible+=fill||blank;
            if(fill)level++;
        }
        // Ignore isolated red arena details above the bar.
        run=(gold>=5 && visible>=length*8/10) ? run+1 : 0;
        if(run>=2 && visible+level>best) {
            amount=100*level/visible;
            best=visible+level;
        }
    }
    return amount;
}

// Solo HUD. The one-elixir badge, blue ring and hands must all be
// present. Neither a gray cooldown nor a gold portrait is sufficient.
bool royale_monk_ready(const uint8_t *p,int w,int h,int s) {
    if(!valid(p,w,h,s)) return false;
    int cyan=0,purple=0,gold=0;
    for(int y=1140;y<1240;y+=3) for(int x=575;x<681;x+=3) {
        const uint8_t *q=p+(y*h/1536)*s+4*(x*w/709);
        int b=q[0],g=q[1],r=q[2];
        if(x<621 && y<1190) purple+=r>150 && b>125 && g<92;
        if((x-635)*(x-635)+(y-1196)*(y-1196)<41*41) {
            cyan+=b>160 && g>125 && b>r+75 && g>r+60;
            gold+=r>105 && r>g+20 && g>b+22;
        }
    }
    return cyan>=100 && purple>=45 && gold>=75;
}

// Visible form cues only. Gold trim is not proof that an ability can be used.
int royale_trim(const uint8_t *p,int w,int h,int s,int slot) {
    if(!valid(p,w,h,s) || slot<0 || slot>3) return 0;
    int cx=220+slot*133, purple=0,gold=0;
    for(int y=1258;y<1293;y+=2) for(int dx=-30;dx<=30;dx+=2) {
        const uint8_t *q=p+(y*h/1536)*s+4*((cx+dx)*w/709);
        int b=q[0],g=q[1],r=q[2];
        purple+=b>155 && b>g+65 && r>100 && r>g+35;
        gold+=r>185 && g>110 && g>b+44;
    }
    return purple>=175 ? 2 : (gold>=100 ? 1 : 0);
}

// Calibrated portrait layout. Positive menu codes never mean battle input.
int royale_menu(const uint8_t *p,int w,int h,int stride) {
    if (!valid(p,w,h,stride) || fabs((double)h/w-1536.0/709)>0.018) return 0;
    const int points[][2]={{259,1186},{452,1186},{263,1271},{450,1271},
                           {117,216},{311,222},{370,1520},{438,1516}};
    int mask=0;
    for(int i=0;i<8;i++) {
        const uint8_t *q=p+(points[i][1]*h/1536)*stride+4*(points[i][0]*w/709);
        if(q[2]>170 && q[1]>75 && q[1]<230 && q[0]<125 && q[2]>q[1]+18) mask|=1<<i;
    }
    if ((mask&0xcf)==15) return 1;
    if(mask==0xf0) return 2;
    // Deck tabs can change color. Verify the two rows of elixir badges.
    int badges=0;
    for(int i=0;i<8;i++) {
        const uint8_t *q=p+((442+276*(i/4))*h/1536)*stride+4*((26+171*(i%4))*w/709);
        badges+=q[0]>110 && q[2]>110 && q[1]<60 && abs(q[0]-q[2])<45;
    }
    return badges>=7 ? 2 : 0;
}

// Each reference has a regular and alternate portrait. Compare both
// before choosing a winner, so an ambiguous slot never changes the deck.
int royale_deck(const uint8_t *p,int w,int h,int stride,const uint8_t *bank,int count,int32_t *slots) {
    if (!valid(p,w,h,stride) || !bank || !slots || count<8 || count>16) return 0;
    int used=0;
    for (int i=0;i<8;i++) {
        int scores[16];
        for (int k=0;k<count;k++) scores[k]=1000000;
        for (int dy=-4;dy<=4;dy+=4) for(int dx=-4;dx<=4;dx+=4) {
            uint8_t sample[144];
            double x=(96+171*(i%4)+dx)/709.0,y=(514+276*(i/4)+dy)/1536.0;
            if (!royale_sample(p,w,h,stride,x,y,83.0/709,sample)) continue;
            for (int k=0;k<count*2;k++) {
                int d=distance(sample,bank+144*k);
                if(d<scores[k/2]) scores[k/2]=d;
            }
        }
        int k=winner(scores,count);
        if(k<0 || (used & (1<<k))) return 0;
        used|=1<<k;
        slots[i]=k;
    }
    return 8;
}

// Track a compact, moving wood-and-metal region. Only a sustained fast
// diagonal descent aligned with a Princess Tower can authorize a response.
int royale_flight(const uint8_t *p,int w,int h,int stride,int32_t *state,int ms) {
    if (!valid(p,w,h,stride) || !state) return 0;
    enum {W=96,H=144};
    int32_t *track=state+W*H;
    int warm[H+1][W+1]={{0}},rim[H+1][W+1]={{0}},motion[H+1][W+1]={{0}};
    int total=0;
    for(int y=0;y<H;y++) {
        int row=0,edge=0,changed=0;
        for(int x=0;x<W;x++) {
            const uint8_t *q=p+(y*h/208)*stride+4*(x*w/W);
            int r=q[2],g=q[1],b=q[0],old=state[y*W+x];
            state[y*W+x]=(r<<16)|(g<<8)|b;
            if(abs(r-(old>>16))+abs(g-((old>>8)&255))+abs(b-(old&255))>65) {
                total++;changed++;
            }
            if(r>105 && r>g+17 && g>b+22 && g>52 && g<230) row++;
            if(r<190 && g<190 && b<200 && abs(r-g)<34 && abs(b-g)<38) edge++;
            warm[y+1][x+1]=warm[y][x+1]+row;
            rim[y+1][x+1]=rim[y][x+1]+edge;
            motion[y+1][x+1]=motion[y][x+1]+changed;
        }
    }
    if(ms>420 || ms<=0) {track[2]=0;track[4]=0;}
    if(total<8) {
        if((track[4]+=ms)>350) {track[2]=0;track[4]=0;}
        return 0;
    }
    ms+=track[4];track[4]=0;
    int best=0,bx=0,by=0;
    for(int y=31;y<=134;y++) for(int x=7;x<=89;x++) {
        int wood=warm[y+5][x+5]-warm[y-5][x+5]-warm[y+5][x-5]+warm[y-5][x-5];
        int metal=rim[y+5][x+5]-rim[y-5][x+5]-rim[y+5][x-5]+rim[y-5][x-5];
        int moving=motion[y+5][x+5]-motion[y-5][x+5]-motion[y+5][x-5]+motion[y-5][x-5];
        if(wood<21 || metal<6 || moving<12) continue;
        int score=2*wood+metal+(moving<55?moving:55);
        if(track[2] && (x<48)==(track[0]<48) && abs(x-track[0])<12 && y>track[1] &&
           (y-track[1])*1000<ms*175+3000) score+=85;
        if(score>best) {best=score;bx=x;by=y;}
    }
    if(!best) {track[2]=0;return 0;}
    int lateral=abs(bx-48), dx=lateral-abs(track[0]-48),dy=by-track[1];
    int aligned=track[2] && (bx<48)==(track[0]<48) && ms<=420 &&
        dx>=-1 && dx*1000<=ms*46+1800 && dy>=0 &&
        dy*1000<=ms*180+2500;
    // A stationary patch picked up after impact must not extend the old flight.
    if(track[2]>=3 && track[1]>=58 && dy*1000+2000<ms*32) aligned=0;
    if(!aligned) {
        track[2]=1;track[3]=by;track[6]=lateral;track[7]=0;
        for(int j=10;j<=14;j++) track[j]=0;
    }
    else {track[2]++;track[7]+=ms;}
    track[0]=bx;track[1]=by;
    // Sufficient statistics for a quadratic fit over the entire flight.
    // Centered offsets prevent direction changes from moving the prediction.
    // A full flight from the King includes a slow rise before the descent.
    // Keep the shorter timeout for fragments first seen on the board.
    bool launched=track[3]<=43 && track[6]<=14;
    if(track[2]>(launched?96:48) || track[7]>(launched?2850:1800)){track[2]=0;return 0;}
    int d=lateral*lateral;
    track[10]+=d;track[11]+=d*lateral;track[12]+=d*d;
    track[13]+=(by-34)*lateral;track[14]+=(by-34)*d;
    int elapsed=track[7],fall=by-track[3];
    // A short streak at the river can be a Fireball, a friendly Rocket
    // trail or an impact. Require a longer approach if launch was hidden.
    if(!launched && (track[2]<5 || elapsed<380 || track[3]>74 || track[6]>19)) return 0;
    if(track[2]<3 || (launched && elapsed<500) || fall<14 || track[3]>92 || by<58 || by>134 ||
       lateral<12 || lateral>39 || lateral-track[6]<(launched?3:2) ||
       fall*1000<elapsed*(launched?21:32)) return 0;
    // In 96 x 208 coordinates, horizontal progress is nearly linear;
    // vertical screen motion includes the projectile arc. Fit both observed
    // endpoints, allowing landings in front, beside or behind the tower.
    // In full-length recordings the slow launch has more curvature.
    // Preserve the short arc for fast throws and sparse observations.
    bool longArc=launched && elapsed>=600 && track[2]>=7 && (lateral-track[6])*1000<=elapsed*16;
    double bend=longArc?120.0:94.0;
    // When launch was obscured look for gold highlights or green
    // paint, wooden slats and a metal band on the moving object.
    if(!launched) {
        int gold=0,green=0,slats=0,band=0;
        for(int y=by-5;y<by+5;y++) for(int x=bx-5;x<bx+5;x++) {
            int rgb=state[y*W+x];
            int r=rgb>>16,g=(rgb>>8)&255,b=rgb&255;
            gold+=r>=248 && g>=150 && b<170;
            green+=g>r+12 && g>b+20 && g>76;
            slats+=r>90 && r<240 && r>g+20 && g>b+25;
            band+=r>80 && r<205 && abs(r-g)<22 && abs(g-b)<22;
        }
        // Bright streaks can look gold even without a metal band.
        if(band<6 || (gold<6 && !(green>=2 && slats>=30 && band>=10))) return 0;
    }
    // Partial arcs cannot constrain both landing coordinates as well.
    // Scale with the number of observations, just like the summed error.
    double priorX=!launched?0.16*track[2]:(track[2]<=3?0.30:0.025);
    double priorY=!launched?0.06*track[2]:(track[2]<=3?0.10:0.006);
    double error=1e12;
    int across=0,depth=0;
    for(int x=12;x<=45;x++) for(int y=100;y<=154;y++) {
        double t=(double)lateral/x;
        if(t>1.03) continue;
        double a=(y-34-bend)/x,b=bend/(x*x);
        double cost=a*a*track[10]+2*a*b*track[11]+b*b*track[12]
                    -2*(a*track[13]+b*track[14])+priorX*(x-28)*(x-28)+priorY*(y-130)*(y-130);
        if(cost<error){error=cost;across=x;depth=y;}
    }
    if(across<17 || across>40 || depth<114 || depth>146) return 0;
    // Off-center shots need launch evidence. Partial tracks toward
    // Collectors behind a Princess Tower also fit Fireball trajectories.
    if(!launched && abs(across-28)>4) return 0;
    int eta=(depth-by)*elapsed/fall;
    // The descending barrel accelerates toward its shadow.
    eta=eta*(by+track[3])/(depth+by);
    // Horizontal velocity is steadier when we saw the launch. The slow
    // start otherwise inflates the time remaining just before impact.
    if(longArc && lateral-track[6]>=12)
        eta=(across-lateral)*elapsed/(lateral-track[6]);
    track[5]=eta;
    track[8]=48+(bx<48?-across:across);
    track[9]=depth;
    return eta>=70 && eta<=800 ? (bx<48 ? 1 : 2) : 0;
}



// Look for purple support surrounded by distinct enemy badges on the
// inside edge of a princess tower. Never count the tower's level icon.
int royale_pack(const uint8_t *p,int w,int h,int s){
    if(!valid(p,w,h,s)) return 0;
    int d=(w+177)/355,mask=0;
    if(d<1)d=1;
    for(int lane=1;lane<=2;lane++){
        int bx[12],by[12],n=0,purple=0;
        for(int y=h*16/100;y<h*28/100;y++){
            for(int edge=w*27/100;edge<w*36/100;edge++){
                int x=lane==1?edge:w-edge;
                const uint8_t *q=p+y*s+4*x;
                if(q[0]>105 && q[0]>q[2]+32 && q[2]>q[1]+15 && y>h*19/100)purple++;
                if(!numeral(q) || !badge(q,s,d) || n==12)continue;
                int k=0;
                while(k<n && (abs(x-bx[k])>10*d || abs(y-by[k])>8*d))k++;
                if(k==n){bx[n]=x;by[n++]=y;}
            }
        }
        if(n>=2 && purple>w*w/950)mask|=lane;
    }
    return mask;
}

// Mean red-minus-blue envelope from four labeled Balloon frames, both lanes.
// Match a contrasting canopy, not the red deployment overlay.
int royale_balloon(const uint8_t *p,int w,int h,int s) {
    if(!valid(p,w,h,s) || w<480 || h<1000) return 0;
    static const unsigned char ref[81]={124,97,61,51,44,75,80,96,102,118,117,106,115,79,129,76,84,125,105,115,196,162,187,163,194,164,132,109,177,205,175,175,163,194,195,135,111,176,147,206,196,192,165,199,114,106,136,128,176,161,172,185,191,76,93,109,119,171,175,157,175,55,83,76,105,59,121,110,114,89,36,103,80,72,67,99,69,48,89,84,103};
    int best=99999, pos=0;
    for(int y=380;y<=554;y+=6) for(int x=68;x<=444;x+=6) {
        if(x>210 && x<302) continue;
        const uint8_t *q=p+(y*h/1108)*s+4*(x*w/512);
        if(q[2]<150 || q[2]-q[0]<85 || q[1]>112) continue;
        int sum=0,k=0,red=0;
        for(int j=-40;j<=40;j+=10) {
            const uint8_t *row=p+((y+j)*h/1108)*s;
            for(int i=-40;i<=40;i+=10) {
                const uint8_t *a=row+4*((x+i)*w/512);
                int v=a[2]-a[0];
                red+=v>108 && a[1]<105;
                sum+=abs((v<0?0:v)-ref[k++]);
            }
        }
        if(red>=14 && red<=45 && sum<best) {best=sum;pos=(x<<12)|y;}
    }
    return best<2600 ? pos : 0;
}
