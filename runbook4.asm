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
%macro PLACE 3
    %if %1 < last_y || %1 >= 65535
        %error Placements must be sorted by increasing world Y (0..65534)
    %endif
    %assign last_y %1
    dw %1, %2, %3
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
    PLACE 18, 228, rocket_left
    PLACE 66, 72, rocket_right
    PLACE 120, 72, rocket_right
    PLACE 180, 228, rocket_left
    PLACE 240, 32, rocket_right
    PLACE 280, 32, rocket_right
    PLACE 308, 32, rocket_right
    PLACE 334, 288, rocket_left
    PLACE 374, 288, rocket_left
    INVADER_WAVE 390, 200, 30, 2
    INVADER_WAVE 410, 200, 30, 6
    PLACE 650, 44, rocket_right
    PLACE 704, 44, rocket_right
    PLACE 756, 44, rocket_right
    PLACE 810, 44, rocket_right
    PLACE 850, 44, rocket_right
    PLACE 930, 236, rocket_left
    PLACE 956, 236, rocket_left
    PLACE 990, 288, rocket_left
    INVADER_WAVE 1000, 86, 30
    PLACE 1100, 288, rocket_left
    PLACE 1176, 48, rocket_right
    PLACE 1240, 100, rocket_right
    PLACE 1458, 128, rocket_right
    PLACE 1480, 288, rocket_left
    PLACE 1492, 128, rocket_right
    INVADER_WAVE 1500, 200, 100
    PLACE 1580, 76, rocket_right
    PLACE 1608, 76, rocket_right
    PLACE 1636, 76, rocket_right
    PLACE 1692, 288, rocket_left
    PLACE 1750, 288, rocket_left
    PLACE 1808, 288, rocket_left
    PLACE 1866, 288, rocket_left
    INVADER_WAVE 1880, 160, 100
    PLACE 2010, 244, rocket_right
    PLACE 2030, 244, rocket_right
    PLACE 2050, 244, rocket_right
    PLACE 2236, 220, rocket_left
    PLACE 2270, 220, rocket_left
    PLACE 2304, 220, rocket_left
    INVADER_WAVE 2560, 180, 100
    PLACE 2830, 288, rocket_left
    PLACE 2850, 144, boss
