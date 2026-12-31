; Level-local actor templates followed by sorted placements.
; Name, bitmap, points, motion routine, vx, vy [, delay, phase, boss, movement animation]
; Velocities are signed pixels per frame relative to the terrain.
%macro ACTOR 6-10 0,0,0,0
    %if %8 < 0 || %8 >= 40
        %error Invalid initial phase
    %endif
%1:
    dw %2, %3, %4, %5, %6, %7
    db %8, %9
    dw %10
%endmacro

ACTOR rock,         asteroid,      10, move_linear,  0, 1, 0, 0, 0, asteroid_rotate
ACTOR rocket_right, missile_right,  0, move_linear,  2, 0, 90, 0, 0, missile_thrust
ACTOR rocket_left,  missile_left,   0, move_linear, -2, 0, 90, 0, 0, missile_thrust
ACTOR boss,         boss_ship,   1000, move_boss,    0, 0, 0, 0, 1
ACTOR mine,         mine_0,         0, move_linear,  0, 2, 0, 0, 0, mine_spin

%macro INVADER_TYPE 1
    ACTOR invader_%1, alien_ship, 100, cosine_%1, 0, 1, 0, 2, 0, alien_bank
%endmacro

INVADER_TYPE 60
INVADER_TYPE 100
INVADER_TYPE 120
INVADER_TYPE 160

move_cosine equ cosine_100
invader equ invader_100

; World Y is the scroll distance when the sprite's top reaches screen Y=0.
; X is the screen pixel coordinate including the HUD.
%assign last_y 0
%macro EMIT_EVENT 3
    %if %1 < last_y || %1 >= 65535
        %error Placements must be sorted by increasing world Y (0..65534)
    %endif
    %assign last_y %1
    dw %1, %2, %3
%endmacro

; Interleave the existing asteroid stream with individual placements.
; This expands at assembly time and costs no runtime scheduler state.
%assign next_rock 0
%macro ROCKS_UNTIL 1
    %rep (%1 - next_rock + 39) / 40
        EMIT_EVENT next_rock, RANDOM_X, rock
        %assign next_rock next_rock + 40
    %endrep
%endmacro

; Merge the asteroid stream before every authored placement, including waves.
%assign rock_end 2700
%macro PLACE 3
    %if (%1) < rock_end
        ROCKS_UNTIL (%1)+1
    %else
        ROCKS_UNTIL rock_end
    %endif
    EMIT_EVENT %1, %2, %3
%endmacro

; World Y, center X of the ship's left edge, full travel width.
%macro INVADER_WAVE 1-3 100,100
    %assign %%left (%2) - (%3)/2
    %if %%left < HUD_WIDTH || %%left + (%3) + 16 > HSIZE
        %error Invader path crosses the playfield boundary
    %endif
    ; Initial phase 2 is at 98 percent of the span.
    %assign %%start %%left + (98 * (%3) + 50) / 100
    %assign ship_y %1
    %rep 8
        PLACE ship_y, %%start, invader_%3
        %assign ship_y ship_y+10
    %endrep
%endmacro

; looking at the terrain bitmap:
; add 12 to the x. For sprites on the right side of terrain, subtract sprite size.
; ensure x coords are 4 pixel aligned.
; 

level_events:
    PLACE 54,36, rocket_right
    PLACE 70,286, rocket_left
    PLACE 108, 92, rocket_right
    PLACE 212, 288, rocket_left
    PLACE 304, 36, rocket_right
    PLACE 374, 292, rocket_left
    INVADER_WAVE 390, 160, 100
    PLACE 502, 48, rocket_right
    PLACE 532, 20, rocket_right
    PLACE 554, 16, rocket_right

    PLACE 734, 52, rocket_right
    INVADER_WAVE 900, 160, 60
    PLACE 1010, 284, rocket_left
    PLACE 1182, 140, rocket_left
    PLACE 1362, 48, rocket_right
    INVADER_WAVE 1480
    PLACE 1604, 148, rocket_left
    PLACE 1694, 48, rocket_right
    PLACE 1822, 292, rocket_left
    PLACE 2000, 68, rocket_right
    INVADER_WAVE 2080, 160, 100
    PLACE 2218, 268, rocket_left
    PLACE 2392, 84, rocket_right
    PLACE 2478, 296, rocket_left
    PLACE 2568, 76, rocket_right
    INVADER_WAVE 2600, 180, 100

    PLACE 2760, 144, boss
    ROCKS_UNTIL rock_end
