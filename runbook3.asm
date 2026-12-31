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

ACTOR rock,         asteroid,      10, move_linear, RANDOM_VX, 1, 0, 0, 0, asteroid_rotate
ACTOR rocket_right, missile_right,  0, move_linear,  2, 0, 90, 0, 0, missile_thrust
ACTOR rocket_left,  missile_left,   0, move_linear, -2, 0, 90, 0, 0, missile_thrust
ACTOR boss,         boss_ship,   1000, move_boss,    0, 0, 0, 0, 1
ACTOR mine,         mine_0,         0, move_linear,  0, 2, 0, 0, 0, mine_spin

%macro INVADER_TYPE 1
    ACTOR invader_%1, alien_ship, 100, cosine_%1, 0, 1, 0, 2, 0, alien_bank
%endmacro

INVADER_TYPE 30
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

; Spread three times the original asteroid count evenly over the same distance.
%assign rock_end 2700
%assign rock_count 3 * ((rock_end + 39) / 40)
%assign rock_index 0
%macro ROCKS_UNTIL 1
    ; Number of placements strictly before the requested world Y.
    %assign %%limit ((%1) * rock_count + rock_end - 1) / rock_end
    %rep %%limit - rock_index
        EMIT_EVENT (rock_index * rock_end / rock_count), RANDOM_X, rock
        %assign rock_index rock_index + 1
    %endrep
%endmacro

%macro PLACE 3
    %if (%1) < rock_end
        ROCKS_UNTIL (%1)+1
    %else
        ROCKS_UNTIL rock_end
    %endif
    EMIT_EVENT %1, %2, %3
%endmacro

; World Y, center X of the ship's left edge, full travel width, optional ship count.
%macro INVADER_WAVE 1-4 100,100,8
    %assign %%left (%2) - (%3)/2
    %if %%left < HUD_WIDTH || %%left + (%3) + 16 > HSIZE
        %error Invader path crosses the playfield boundary
    %endif
    ; Initial phase 2 is at 98 percent of the span.
    %assign %%start %%left + (98 * (%3) + 50) / 100
    %assign ship_y %1
    %rep %4
        PLACE ship_y, %%start, invader_%3
        %assign ship_y ship_y+10
    %endrep
%endmacro

; At even world Y, an 8-pixel rocket covers terrain rows Y-8 through Y-1.
; X includes the HUD. Align the tail with the edge of the open run.
level_events:
    INVADER_WAVE 390, 200, 30, 2
    INVADER_WAVE 410, 200, 30, 6
    INVADER_WAVE 1000, 86, 30
    INVADER_WAVE 1500, 200, 100
    INVADER_WAVE 1880, 160, 100
    INVADER_WAVE 2560, 180, 100
    PLACE 2850, 144, boss
    ROCKS_UNTIL rock_end
