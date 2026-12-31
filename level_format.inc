; Shared by the COM loader and the standalone ORG 0 level assembler.
; All offsets are unsigned byte offsets from the start of the file.
LEVEL_VERSION equ 2
CGA_BLACK equ 0
CGA_BLUE equ 1
GREEN_RED_YELLOW equ 0
CYAN_MAGENTA_WHITE equ 1

%macro LEVEL_COLORS 2
    %if (%1) < 0 || (%1) > 15
        %error CGA background must be in the range 0..15
    %endif
    %if (%2) != GREEN_RED_YELLOW && (%2) != CYAN_MAGENTA_WHITE
        %error Unknown CGA palette
    %endif
    db %1, %2
%endmacro

HSIZE equ 320
HUD_WIDTH equ 12
TERRAIN_ROW_BYTES equ (HSIZE-HUD_WIDTH)/4
RANDOM_X equ -1
RANDOM_VX equ -32768            ; choose -1 or +1 at spawn

struc level_header
    .magic   resb 4
    .version resw 1
    .tile    resw 1
    .terrain resw 1
    .actors  resw 1
    .events  resw 1
    .end     resw 1
    .mine    resw 1
    .background resb 1
    .palette    resb 1
endstruc

struc actor
    .bitmap    resw 1
    .points    resw 1
    .motion    resw 1
    .vx        resw 1
    .vy        resw 1
    .delay     resw 1
    .phase     resb 1
    .boss      resb 1
    .animation resw 1
endstruc

struc event
    .y     resw 1
    .x     resw 1
    .actor resw 1
endstruc

; Resource IDs start at 1. Append only within a format version. The level
; assembler sees numeric IDs, the game gets matching near-pointer tables.
%macro RESOURCES 2-*
    %ifndef LEVEL_FILE
%1:
        dw 0
    %endif
    %assign %%id 1
    %rep %0-1
        %rotate 1
        %ifdef LEVEL_FILE
            %1 equ %%id
        %else
            dw %1
        %endif
        %assign %%id %%id+1
    %endrep
    %rotate 1
    %1_count equ %%id-1
%endmacro

RESOURCES bitmap_ids, asteroid, missile_right, missile_left, boss_ship, mine_0, alien_ship
RESOURCES motion_ids, move_linear, move_boss, cosine_60, cosine_100, cosine_120, cosine_160, cosine_30
RESOURCES animation_ids, asteroid_rotate, missile_thrust, mine_spin, alien_bank
