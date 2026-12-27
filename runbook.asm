; Actors share immutable defaults. Each placement gets its own movement state.
struc actor
    .bitmap resw 1
    .points resw 1
    .motion resw 1
    .vx     resw 1
    .vy     resw 1
    .delay  resw 1
    .phase  resb 1
    .boss   resb 1
endstruc

; Name, bitmap, points, motion routine, vx, vy [, delay, phase, boss]
; Velocities are signed pixels per frame relative to the terrain.
%macro ACTOR 6-9 0,0,0
    %if %8 < 0 || %8 >= 40
        %error Invalid initial phase
    %endif
%1:
    dw %2, %3, %4, %5, %6, %7
    db %8, %9
%endmacro

ACTOR rock,         asteroid,      10, move_linear,  0, 1
ACTOR invader,      alien_ship,   100, move_cosine,  0, 1, 0, 2
ACTOR rocket_right, missile_right,  0, move_linear,  2, 0, 90
ACTOR rocket_left,  missile_left,   0, move_linear, -2, 0, 90
ACTOR boss,         boss_ship,   1000, move_linear,  0, 0, 0, 0, 1

struc event
    .y     resw 1
    .x     resw 1
    .actor resw 1
endstruc

RANDOM_X equ -1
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

; Interleave the existing asteroid stream with individual placements.
; This expands at assembly time and costs no runtime scheduler state.
%assign next_rock 0
%macro ROCKS_UNTIL 1
    %rep (%1 - next_rock + 39) / 40
        PLACE next_rock, RANDOM_X, rock
        %assign next_rock next_rock + 40
    %endrep
%endmacro

level_events:
    ROCKS_UNTIL 502
    PLACE 502, 48, rocket_right
    ROCKS_UNTIL 532
    PLACE 532, 48, rocket_right
    PLACE 554, 48, rocket_right

    %assign group_y 640
    %rep 4
        %assign ship_y group_y
        %rep 8
            ROCKS_UNTIL ship_y+1
            PLACE ship_y, 148, invader
            %assign ship_y ship_y+10
        %endrep
        %assign group_y group_y+640
    %endrep

    ROCKS_UNTIL 2700
    PLACE 2760, 144, boss
    dw 0FFFFh

world_y     dw 0
next_event  dw level_events
boss_active db 0
