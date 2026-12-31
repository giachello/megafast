; Assemble independently with nasm -f bin level4.asm -o LEVEL4.BIN
cpu 8086
org 0
%define LEVEL_FILE
%include "level_format.inc"

    db 'MFLV'
    dw LEVEL_VERSION
    dw tile_start, terrain_start, actors_start, level_events, file_end, mine
    LEVEL_COLORS CGA_BLACK, CYAN_MAGENTA_WHITE

tile_start:
%include "images/terrain-lunar-tile4.asm"
terrain_start:
%include "images/terrain4.asm"
actors_start:
%include "runbook4.asm"
file_end:
