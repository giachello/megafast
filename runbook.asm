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
    .animation resw 1
endstruc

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

; Scale absolute samples before differencing so each cycle closes exactly.
; The last sample repeats the first. Each width costs 40 bytes of steps.
%macro COSINE_STEPS 42
    %assign %%width %1
    %rotate 1
    %rep 40
        db ((%2 * %%width + 50) / 100) - ((%1 * %%width + 50) / 100)
        %rotate 1
    %endrep
%endmacro

%macro COSINE_WIDTH 1
    %if %1 < 1 || %1 > HSIZE
        %error Invalid cosine travel width
    %endif
cosine_%1:
    mov bx, .steps
    jmp apply_cosine_step
.steps:
    COSINE_STEPS %1, 100,99,98,95,90,85,79,73,65,58,50,42,35,27,21,15,10,5,2,1,0,1,2,5,10,15,21,27,35,42,50,58,65,73,79,85,90,95,98,99,100
    ACTOR invader_%1, alien_ship, 100, cosine_%1, 0, 1, 0, 2, 0, alien_bank
%endmacro

COSINE_WIDTH 60
COSINE_WIDTH 100
COSINE_WIDTH 120
COSINE_WIDTH 160

move_cosine equ cosine_100
invader equ invader_100

struc event
    .y     resw 1
    .x     resw 1
    .actor resw 1
endstruc

RANDOM_X equ -1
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
    INVADER_WAVE 390, 160, 100
    PLACE 502, 48, rocket_right
    PLACE 532, 20, rocket_right
    PLACE 554, 16, rocket_right

    INVADER_WAVE 900, 160, 60
    INVADER_WAVE 1480
    INVADER_WAVE 2080, 160, 100
    INVADER_WAVE 2600, 180, 100

    PLACE 2760, 144, boss
    ROCKS_UNTIL rock_end
    dw 0FFFFh

world_y     dw 0
next_event  dw level_events
boss_active db 0

BOSS_HITS equ 10
MINE_INTERVAL equ 24
boss_hp db 0
mine_timer db 0
mine_lane db 0
mine_offsets dw 24, 0, 52       ; center, port, starboard on a 64-pixel hull
boss_overlap db 0               ; renderer overlap is not a laser hit
