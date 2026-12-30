// Local image analysis for the optional practice screen. BGRA input, top-left origin.
#pragma once
#include <stdint.h>
#include <stdbool.h>
#define ROYALE_FEATURE_COUNT 144
bool royale_sample(const uint8_t *pixels, int width, int height, int stride,
                   double cx, double cy, double span, uint8_t *result);
int royale_match(const uint8_t *sample, const uint8_t *bank, int count);
int royale_recognize(const uint8_t *pixels,int w,int h,int stride,double cx,double cy,
                     const uint8_t *center,const uint8_t *bank,int count);
// Bank contains five 144-byte dimmed portraits per card, padded with zeros.
int royale_dimmed(const uint8_t *p,int w,int h,int stride,double cx,double cy,
                  const uint8_t *bank,int count);
int royale_meter(const uint8_t *pixels, int width, int height, int stride,
                 double left, double right, double y);
int royale_choice(const int32_t *costs, const int32_t *roles,
                  int elixir, int reserve, int intent);
// Left/right pairs: 0-1 incoming, 10-11 approaching, 12-13 deep (also incoming),
// 14-15 far, 16-17 multiple nearby badges. Bits 2-9 and 22-29 are matching sample IDs (up to 16).
// Bits 18-19 mark a tower approach, 20-21 its outside path.
// Optional perLane receives two sample masks in the same bit positions.
int royale_watch(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane);
int royale_arena(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count);
// -1 unknown HUD, 0 clear, 1 deployment boundary visible.
int royale_surface(const uint8_t *p,int w,int h,int stride,const uint8_t *anchors,int bytes);
int royale_solo_hud(const uint8_t *p,int w,int h,int s,const uint8_t *anchors,int bytes);
// Returns a relative score or -1. kind: support, melee, ranged, stun, tank, pump.
// threat: unknown, air, heavy, swarm, single target.
int royale_priority(int cost,int role,int kind,int elixir,int reserve,int focus,int defending,int threat,int anticipated);
// 0...100 estimated remaining bar, -1 when the tower HUD is missing.
// Four or more distinct enemy level tags next to the King. 0 none, 1 left, 2 right.
int royale_king_swarm(const uint8_t *p,int w,int h,int s);
// Visible King bar percentage or -1 when hidden, inactive or ambiguous.
int royale_king(const uint8_t *p,int w,int h,int stride,int enemy);
int royale_health(const uint8_t *p,int w,int h,int s,int index,int duo);

// With details, perLane bits 10...15 count nearby badges in that lane.
// details: leading left/right badge height in thousandths, then left/right HP percent (-1 unknown).
int royale_track(const uint8_t *p,int w,int h,int s,const uint8_t *bank,int count,int32_t *perLane,int32_t *details);

bool royale_monk_ready(const uint8_t *p,int w,int h,int stride);
int royale_trim(const uint8_t *p,int w,int h,int s,int slot);

// 1 lobby, 2 Decks, 0 unknown.
int royale_menu(const uint8_t *p,int w,int h,int stride);
// Bank contains two 144-byte samples per card.
// Two rows of four known portraits. Returns zero unless every slot is unique.
int royale_deck(const uint8_t *p,int w,int h,int stride,const uint8_t *bank,int count,int32_t *slots);

// Previous downsampled RGB frame, followed by the last tracked position.
#define ROYALE_FLIGHT_WORDS 13839
int royale_flight(const uint8_t *p,int w,int h,int stride,int32_t *state,int ms);

// One byte per reference. Bits 0/1 are left/right. Bits 2/3 indicate a match
// near the corresponding friendly Princess Tower. Bits 4/5 mark the opponent tower area,
// bits 6/7 the friendly approach corridor. The compatibility
// mask still carries the first sixteen references for older readers.
#define ROYALE_MAX_RIVALS 256
int royale_scan(const uint8_t *p,int w,int h,int stride,const uint8_t *bank,int count,
                int32_t *perLane,int32_t *details,uint8_t *matches);
// bridge[count] binds each match to a placement. Bits 0/1 standard left/right,
// 2/3 outside left/right, 4 inside left. Reject ambiguous masks before aiming.
int royale_scan_bridge(const uint8_t *p,int w,int h,int stride,const uint8_t *bank,int count,
                int32_t *perLane,int32_t *details,uint8_t *matches,uint8_t *bridge);

// One family code per template. Zero keeps independent matching. Variants
// of a known mobile unit compete with other units, never with one another.
#define ROYALE_RIDER 1
#define ROYALE_ICE_GOLEM 2
#define ROYALE_MUSKETEER 3
#define ROYALE_WITCH 4
// rider[4] gives matched left/right y, then left/right x, in thousandths.
// A zero pair means no rider. A different badge cannot move this target.
int royale_scan_lanes(const uint8_t *p,int w,int h,int stride,const uint8_t *bank,int count,
                int32_t *perLane,int32_t *details,uint8_t *matches,uint8_t *bridge,
                const uint8_t *families,int32_t *rider);

uint8_t royale_unit_family(const char *lowercase_name);

int royale_balloon(const uint8_t *p,int w,int h,int s);
int royale_pack(const uint8_t *p,int w,int h,int s);
