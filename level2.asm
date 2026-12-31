; Assemble independently with nasm -f bin level2.asm -o LEVEL2.BIN
cpu 8086
org 0
%define LEVEL_FILE
%include "level_format.inc"

    db 'MFLV'
    dw LEVEL_VERSION
    dw tile_start, terrain_start, actors_start, level_events, file_end, mine
    LEVEL_COLORS CGA_BLACK, CYAN_MAGENTA_WHITE

tile_start:
%include "images/terrain-lunar-tile2.asm"
terrain_start:
%include "images/terrain2.asm"
actors_start:
%include "runbook2.asm"
file_end:
