; Assemble independently with nasm -f bin level1.asm -o LEVEL1.BIN
cpu 8086
org 0
%define LEVEL_FILE
%include "level_format.inc"

    db 'MFLV'
    dw LEVEL_VERSION
    dw tile_start, terrain_start, actors_start, level_events, file_end, mine
    LEVEL_COLORS CGA_BLUE, GREEN_RED_YELLOW

tile_start:
%include "images/terrain-lunar-tile1.asm"
terrain_start:
%include "images/terrain1.asm"
actors_start:
%include "runbook1.asm"
file_end:
