#include <assert.h>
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
int main(){
 assert(check(NULL,0)==0);
 bar(140,780,44,7);assert(check(NULL,0)==1);
 bar(540,890,46,8);assert(check(NULL,0)==3);
 memset(img,0,sizeof img);
 bar(570,800,48,8);assert(check(NULL,0)==2);
 memset(img,0,sizeof img);
 bar(160,798,150,6);bar(500,810,48,40);assert(check(NULL,0)==0);
 memset(img,0,sizeof img);
 bar(180,600,44,7);
 for(int y=612;y<680;y++)for(int x=150;x<210;x++)
 for(int k=0;k<3;k++)img[y][x][k]=((x/9+y/10)%2)*180+40;
 uint8_t bank[288];
 assert(royale_sample(&img[0][0][0],W,H,W*4,.25,(600+.06*W)/H,.08,bank));
 assert(check(bank,1)==4);
 memcpy(bank+144,bank,144);assert(check(bank,2)==0);
 memset(bank,0,144);assert(check(bank,2)==8);
 assert(check(NULL,1)==0);
 int32_t costs[]={2,4,5,3},roles[]={3,1,2,1};
 assert(royale_choice(costs,roles,8,3,2)==2);
 assert(royale_choice(costs,roles,7,3,2)==-1);
 assert(royale_choice(costs,roles,3,0,1)==3);
 assert(royale_choice(costs,roles,2,0,1)==-1);
 puts("Lane masks, invalid inputs, sample matching, ambiguity, reserve and defense tests passed");
}
