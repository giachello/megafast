; MEGAFAST.ASM
; NASM .COM program
; Conventions: routines dont' save AX,BX,CX,DX, but do save SI,DI,BP,ES if used. Stack params are WORDs unless noted otherwise. Screen buffer is accessed via ES.
%ifndef MEGAFAST_VERSION
    %define MEGAFAST_VERSION 0
%endif
; DEBUG OPTIONS

; %define DEBUG_PALETTE 1
%define DEBUG_STEP 1
; %define DEBUG_START_ADDR 1
; %define DEBUG_TICKS 1

; CONSTANTS

; Keyboard scan codes (set 1)
SC_ESC         EQU 01h
SC_SPACE       EQU 39h
SC_P           EQU 19h
SC_S           EQU 1Fh
SC_UP          EQU 48h
SC_DOWN        EQU 50h
SC_LEFT        EQU 4Bh
SC_RIGHT       EQU 4Dh
SC_M24_UP      EQU 5Bh
SC_M24_DOWN    EQU 59h
SC_M24_LEFT    EQU 58h
SC_M24_RIGHT   EQU 5Ah
SC_PREFIX_E0   EQU 0E0h
SC_PREFIX_E1   EQU 0E1h
SC_RELEASE_BIT EQU 80h
SC_CODE_MASK   EQU 7Fh

;CLOCK_TICKS EQU 19912 ; number of PIT ticks for ~1/59.94 Hz delay (for smooth scrolling)
CLOCK_TICKS EQU 39824 ; number of PIT ticks for ~1/30s delay (for smooth scrolling)
; CLOCK_TICKS EQU 0 ; standard 18.2 Hz rate
; The PIT interprets a zero divisor as 65536.
PIT_DIVISOR EQU ((CLOCK_TICKS-1) & 0FFFFh)+1
LEVEL_TICKS EQU (1193182 + PIT_DIVISOR/2) / PIT_DIVISOR
SCROLL_INTERVAL EQU 2 ; frames per two-scanline scroll step
CGA_BASE EQU 0B800h
CGA_START_ADDR EQU 0 ; start address
CGA_WRAP_SIZE EQU 4096 ; wraparound WORDS (8192 bytes)
PLAYER_SPRITE_INDEX EQU 31
BOSS_SLOT_INDEX EQU 23
VSIZE EQU 200
BOSS_HEIGHT EQU 32
MOUNTAIN_MAX_HEIGHT EQU 30
TICKS_ARRAY_SIZE EQU 1000
 
LASER_Y_OFFSET EQU 12 ; where the laser fires relative to the top of the ship sprite
LASER_Y_SPEED EQU 12
LASER_Y_SIZE EQU 8
; =====================================================================
; MACROS
;
;

%macro set_cga_palette 3
    mov al, ((%1 << 5) + (%2 << 4) + (%3 & 15))
    mov dx, 03D9h
    out dx, al
%endmacro

%macro play_sound 1
    mov word [sound_ptr], %1
    in al, 61h
    or al, 03h
    out 61h, al
%endmacro

%macro stop_sound 0
    mov word [sound_ptr], 0
    in al, 61h
    and al, 0FCh
    out 61h, al
%endmacro

; =====================================================================
; CODE AREA
;
;

[map all scroll.map]
CPU 8086
section .text align=16
org 100h

start:
    ; Set DS = CS
    push cs
    pop ds
    call load_starting_level
    jc level_load_failed
    call load_high_scores
    ; Set ES = CGA base for direct screen access
    mov ax, CGA_BASE
    mov es, ax

    ; Switch to CGA 320x200 4-color mode (mode 4)
    mov ax, 0004h
    int 10h
    set_cga_palette 0,1,0 ; black background

    call install_int9 ; keyboard interrupt handler for non-blocking input
    call install_int1c ; timer tick handler for smooth scrolling (optional, can also just poll BIOS tick flag without chaining handler)
    call sync_vertical_retrace
    mov ax, CLOCK_TICKS ; set clock to 59.94hz
    call set_pit_rate
    mov word [start_addr], CGA_START_ADDR   ; start address in WORDS (8192 words = BC00 mirror = display byte 0)
    mov bx, [start_addr]
    call set_start_addr

    ; Seed RNG from BIOS timer tick
    mov ah, 00h
    int 1Ah            ; CX:DX = ticks since midnight
    mov [seed], dx
    cmp byte [direct_start], 0
    jne .play
    call show_title_screen
.play:
    call seed_sprites_list_defaults
    call start_selected_game


; ------------------------------------------------- MAIN LOOP
; Scroll via CGA CRTC start address (infinite)
scroll_loop:

; Wait for BIOS tick (INT 1Ch) to sync scrolling
.wait_tick:
    cmp byte [tick_flag], 0
    jne .got_tick
    jmp .wait_tick
.got_tick:
    mov byte [tick_flag], 0
    cmp byte [level_card_active], 0
    je .playing
    call read_key_event
    cmp al, SC_ESC
    je exit_to_dos
    call tick_level_card
    jmp scroll_loop
.playing:

%ifdef DEBUG_TICKS
    call record_ticks
%endif

;    call sync_vertical_retrace     ; wait for vertical retrace
%ifdef DEBUG_PALETTE
    set_cga_palette 1,1,0 ; black background
%endif

    ; Erase sprites at old positions
    call erase_sprites
    ; Erase laser at old position
    call erase_laser

    ; Freeze terrain and gameplay until all four bursts have been drawn.
    cmp byte [boss_active], 0
    je .read_input
    cmp byte [boss_hp], 0
    jne .read_input
    call tick_boss_bursts
    jc .next_level
    call draw_sprites
    jmp scroll_loop
.next_level:
    call advance_level
    jmp scroll_loop


; Handle keyboard input (before scroll so VBUF_ADDR recompute sees latest X/Y)

.read_input:
    call read_key_event
    test al, al
    jz .move_vertical
    cmp al, SC_S
    jne .check_fire
    mov byte [stats_pending], 1
    jmp .read_input
.check_fire:
    cmp al, SC_SPACE
    je .fire
    cmp al, SC_ESC
    je exit_to_dos
    jmp .read_input

.fire:
    cmp byte [player_respawn_delay], 0
    jne .move_vertical
    cmp byte [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 6
    je .move_vertical
    call fire_laser
    play_sound sound_laser

.move_vertical:
    mov al, [key_down+SC_UP]
    or al, [key_down+SC_M24_UP]
    mov ah, [key_down+SC_DOWN]
    or ah, [key_down+SC_M24_DOWN]
    cmp al, ah
    je .move_horizontal    ; neither or both held
    jb .down
.up:
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y]
    cmp ax, 4
    jb .up_clamp_top
    sub ax, 4
    jmp .up_store
.up_clamp_top:
    xor ax, ax
.up_store:
    mov [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y], ax
    jmp .move_horizontal
.down:
    mov bx, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_PTR]
    mov dx, 199
    sub dx, [bx+2]      ; max y = 199 - sprite height
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y]
    cmp ax, dx
    jae .down_store
    add ax, 4
    cmp ax, dx
    jbe .down_store
    mov ax, dx
.down_store:
    mov [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y], ax

.move_horizontal:
    mov al, [key_down+SC_LEFT]
    or al, [key_down+SC_M24_LEFT]
    mov ah, [key_down+SC_RIGHT]
    or ah, [key_down+SC_M24_RIGHT]
    cmp al, ah
    je .continue
    jb .right
.left:
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X]
    cmp ax, HUD_WIDTH
    jbe .continue
    sub ax, 4
    cmp ax, HUD_WIDTH
    jae .left_store
    mov ax, HUD_WIDTH
.left_store:
    mov [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X], ax
    jmp .continue
.right:
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X]
    cmp ax, HSIZE-16
    jae .continue
    add ax, 4
    cmp ax, HSIZE-16
    jbe .right_store
    mov ax, HSIZE-16
.right_store:
    mov [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X], ax

.continue:
    xor ax, ax                  ; no terrain displacement unless the CRTC advances
    inc byte [scroll_counter]
    cmp byte [scroll_counter], SCROLL_INTERVAL
    jb .skip_scroll
    mov byte [scroll_counter], 0

    ; Both CGA banks share the same CRTC word offset.
    mov bx, [start_addr]
    sub bx, HSIZE/8             ; 40 words per scanline pair
    and bx, CGA_WRAP_SIZE-1
    mov [start_addr], bx
    call set_start_addr
    call next_terrain_row
    mov ax, 2                   ; one CGA scanline pair moved down
.skip_scroll:
    call runbook_tick
    call tick_player_respawn

    ; Advance laser for this cycle
    call advance_laser

    ; Draw laser before sprites so sprite redraw can collide with it.
    call draw_laser

%ifdef DEBUG_PALETTE
    set_cga_palette 0,1,1 ; blue background
%endif

;    call sync_vertical_retrace
%ifdef DEBUG_TICKS
    call record_ticks
%endif

    ; Draw sprites at their new positions.
;    call sync_vertical_retrace     ; wait for vertical retrace
    call draw_sprites

%ifdef DEBUG_START_ADDR
    call debug_print_start_addr
%endif

    cmp byte [stats_pending], 0
    je .stats_done
    mov byte [stats_pending], 0
    call debug_print_stats
.stats_done:

%ifdef DEBUG_STEP
    ; Keep the rendered frame visible until P is released.
.pause_check:
    cmp byte [key_down+SC_P], 0
    je .pause_done
    call read_key_event
    cmp al, SC_ESC
    je exit_to_dos
    cmp al, SC_S
    jne .pause_check
    call debug_print_stats
    jmp .pause_check
.pause_done:
%endif

    ; A surviving boss reaching the bottom restarts the game.
.boss_status_check:
    cmp byte [boss_active], 0
    je .check_game_over
    mov al, [sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE]
    cmp al, 7
    je .boss_failed
    cmp al, 0
    jne .check_game_over
    cmp word [sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y], VSIZE-BOSS_HEIGHT
    jl .check_game_over
.boss_failed:
    call start_new_game
    jmp scroll_loop
.check_game_over:
    cmp byte [lives], 0
    je exit_to_dos

%ifdef DEBUG_PALETTE
    call apply_level_colors
%endif

    jmp scroll_loop

    ; Keep the game timer running for the two-second GAME OVER message.
exit_to_dos:
    stop_sound
    mov bx, game_over_text
    mov ax, 0bbh
    push ax                        ; color mask
    mov ax, 96
    push ax                        ; y (row 12 * 8)
    mov ax, 128
    push ax                        ; x (col 16 * 8)
    push bx                        ; ASCIIZ pointer
    call write_string
    add sp, 8

    mov bx, [ticks_elapsed]
.wait_game_over:
    mov ax, [ticks_elapsed]
    sub ax, bx
    cmp ax, 2*LEVEL_TICKS
    jb .wait_game_over
    call restore_game_interrupts
    call high_score_screen

    mov ax, 0003h ; restore text mode
    int 10h

%ifdef DEBUG_TICKS
    call print_ticks_array
%endif
    ret

restore_game_interrupts:
    call restore_int1c
    call restore_int9
    xor ax, ax
    jmp set_pit_rate

; -----------------------------
; Draw two successive terrain rows at the same offset in separate CGA banks.
next_terrain_row:
    push bp
    push si
    push di
    cld
    mov di, [start_addr]
    shl di, 1
    add di, CGA_WRAP_SIZE*2
    push di
    call .scanline              ; even scanline
    pop di
    sub di, CGA_WRAP_SIZE*2
    call .scanline              ; odd scanline
    pop di
    pop si
    pop bp
    ret

.scanline:
    push di
    push es
    push ds
    pop es
    mov di, terrain_line
    xor ax, ax
    mov cx, HSIZE/8
    rep stosw
    pop es

    mov si, [terrain_ptr]
    cmp si, [terrain_data_end]
    jae .copy
    mov bp, HUD_WIDTH
.run:
    mov ax, bp                  ; first pixel of this run
    xor ch, ch
    mov cl, [si]
    inc si
    mov bl, cl
    and cl, 7Fh
    add bp, cx                  ; exclusive end
    test bl, 80h
    jz .advance

    ; A 127-pixel RLE split is not a ridge.
.extend:
    cmp bp, HSIZE
    jae .solid
    test byte [si], 80h
    jz .solid
    mov cl, [si]
    inc si
    and cl, 7Fh
    add bp, cx
    jmp .extend
.solid:
    mov dx, bp
    dec dx
    push ax
    xor bl, bl                  ; texture
    call draw_terrain_span
    pop ax

    ; Keep both highlights inside the solid run. No edge at the screen border.
    cmp ax, HUD_WIDTH
    je .exit_edge
    push ax
    mov dx, ax
    inc dx
    cmp dx, bp
    jb .yellow
    dec dx
.yellow:
    mov bl, 0FFh                ; yellow (11)
    call draw_terrain_span
    pop ax
    inc ax                      ; reserve at least one yellow pixel
.exit_edge:
    cmp bp, HSIZE
    jae .advance
    mov dx, bp
    dec dx
    cmp ax, dx
    ja .advance
    je .red
    mov ax, dx
    dec ax
.red:
    mov bl, 0AAh                ; red (10)
    call draw_terrain_span
.advance:
    cmp bp, HSIZE
    jb .run
    mov [terrain_ptr], si
    add word [terrain_tile_ptr], TERRAIN_ROW_BYTES
    mov ax, [terrain_tile_end]
    cmp [terrain_tile_ptr], ax
    jb .copy
    mov ax, [terrain_tile_start]
    mov [terrain_tile_ptr], ax

.copy:
    mov si, terrain_line
    pop di
    mov cx, HSIZE/8
    ; Split a wrapping scanline without changing the bank bit.
    mov ax, [start_addr]
    add ax, HSIZE/8
    sub ax, CGA_WRAP_SIZE
    jbe .tail
    sub cx, ax
    rep movsw
    sub di, CGA_WRAP_SIZE*2
    mov cx, ax
.tail:
    rep movsw
    ret

; AX..DX inclusive screen pixels. BL = packed ridge color or zero for tile.
draw_terrain_span:
    push si
    mov si, ax
    shr ax, 1
    shr ax, 1
    mov di, ax
    mov cx, dx
    shr cx, 1
    shr cx, 1
    sub cx, ax
    inc cx
    mov al, bl
    mov bx, dx
    and bx, 3
    mov dh, [terrain_right_masks+bx]
    mov bx, si
    and bx, 3
    mov dl, [terrain_left_masks+bx]
    mov si, [terrain_tile_ptr]
    sub si, HUD_WIDTH/4
    add si, di
.byte:
    mov ah, dl
    cmp cx, 1
    jne .source
    and ah, dh
.source:
    mov bl, al
    test al, al
    jnz .merge
    mov bl, [si]
.merge:
    and bl, ah
    not ah
    and ah, [terrain_line+di]
    or ah, bl
    mov [terrain_line+di], ah
    inc di
    inc si
    mov dl, 0FFh
    loop .byte
    pop si
    ret

; -----------------------------
; Laser: up to 4 independent beams, each 1 pixel wide and 4 pixels tall.
erase_laser:
    push bp
    push si
    push di
    mov cx, 4
    xor si, si
.loop:
    cmp byte [laser_active_arr+si], 0
    je .next
    mov di, si
    shl di, 1
    mov dx, [laser_y_arr+di]
    mov ax, [laser_x_arr+di]
    shr ax, 1
    shr ax, 1                    ; x / 4
    mov bp, ax
    push cx
    mov cx, LASER_Y_SIZE
.clear_rows:
    mov bx, dx
    shl bx, 1
    mov bx, [y_base+bx]
    mov ax, [start_addr]
    shl ax, 1
    add bx, ax
    add bx, bp
    and byte [es:bx], 03Fh       ; clear left-most pixel in the byte
    inc dx
    loop .clear_rows
    pop cx
.next:
    inc si
    loop .loop
    pop di
    pop si
    pop bp
.done:
    ret

advance_laser:
    push si
    push di
    mov cx, 4
    xor si, si
.loop:
    cmp byte [laser_active_arr+si], 0
    je .next
    mov di, si
    shl di, 1
    mov ax, [laser_y_arr+di]
    sub ax, LASER_Y_SPEED             ; laser moves upward (negative Y direction)
    mov [laser_y_arr+di], ax
    ; Deactivate when laser exits top of screen (y goes negative)
    test ax, 8000h
    js .consume
    ; Test the entire beam against the boss before drawing it. A hit
    ; consumes the beam so it cannot do damage again on subsequent frames.
    cmp byte [boss_active], 0
    je .next
    mov bx, sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE
    cmp byte [bx+SPRITE_COLLIDE], 0
    jne .next
    sub ax, [bx+SPRITE_Y]
    add ax, LASER_Y_SIZE-1
    cmp ax, BOSS_HEIGHT+LASER_Y_SIZE-1
    jae .next
    mov ax, [laser_x_arr+di]
    sub ax, [bx+SPRITE_X]
    cmp ax, 64
    jae .next
    dec byte [boss_hp]
    jnz .consume
    mov byte [bx+SPRITE_COLLIDE], 1
.consume:
    mov byte [laser_active_arr+si], 0
.next:
    inc si
    loop .loop
    pop di
    pop si
.done:
    ret

draw_laser:
    push bp
    push si
    push di
    mov cx, 4
    xor si, si
.loop:
    cmp byte [laser_active_arr+si], 0
    je .next
    mov di, si
    shl di, 1
    mov dx, [laser_y_arr+di]
    mov ax, [laser_x_arr+di]
    shr ax, 1
    shr ax, 1                    ; x / 4
    mov bp, ax
    push cx
    mov cx, LASER_Y_SIZE
.draw_rows:
    mov bx, dx
    shl bx, 1
    mov bx, [y_base+bx]
    mov ax, [start_addr]
    shl ax, 1
    add bx, ax
    add bx, bp
    or byte [es:bx], 0C0h        ; draw left-most pixel in the byte as white
    inc dx
    loop .draw_rows
    pop cx
.next:
    inc si
    loop .loop
    pop di
    pop si
    pop bp
.done:
    ret

fire_laser:
    ; Launch from center-top of the player sprite, traveling upward.
    ; Uses round-robin slot replacement across 4 independent beams.
    mov bx, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_PTR]
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X]
    mov dx, [bx]       ; sprite_width
    shr dx, 1
    add ax, dx         ; ax = x + sprite_width/2 (horizontal center)
    and ax, 0FFFCh     ; align to 4-pixel boundary
    mov cx, ax

    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y]
    sub ax, LASER_Y_OFFSET   ; just above the sprite top
    test ax, 8000h     ; if y went negative, skip firing
    jnz .done
    mov dx, ax

    xor bx, bx
    mov bl, [laser_next_slot]
    mov al, bl
    inc byte [laser_next_slot]
    and byte [laser_next_slot], 3

    shl bx, 1
    mov [laser_x_arr+bx], cx
    mov [laser_y_arr+bx], dx

    xor bx, bx
    mov bl, al
    mov byte [laser_active_arr+bx], 1
.done:
    ret

; -----------------------------
; Capture immutable startup sprite list into a working seed buffer.
seed_sprites_list_defaults:
    push si
    push di
    push cx
    cld
    mov si, sprites_list
    mov di, sprites_list_seed
    mov cx, (32*SPRITE_STRUCT_SIZE)/2
    push es
    push ds
    pop es
    rep movsw
    pop es
    pop cx
    pop di
    pop si
    ret

; Reset all gameplay state and restart a fresh run.
start_new_game:
    mov word [level_number], 1
start_selected_game:
    mov word [score], 0
    mov byte [lives], 3
    jmp start_level
advance_level:
    inc word [level_number]
start_level:
    push ax
    push bx
    push cx
    push si
    push di

    stop_sound
    call clear_screen

    call select_level_file

    ; Restore sprite list defaults.
    cld
    mov si, sprites_list_seed
    mov di, sprites_list
    mov cx, (32*SPRITE_STRUCT_SIZE)/2
    push es
    push ds
    pop es
    rep movsw
    pop es

    mov word [start_addr], CGA_START_ADDR
    mov byte [scroll_counter], 0
    mov ax, [terrain_start]
    mov [terrain_ptr], ax
    mov ax, [terrain_tile_start]
    mov [terrain_tile_ptr], ax
    mov bx, [start_addr]
    call set_start_addr

    mov word [laser_active_arr], 0
    mov word [laser_active_arr+2], 0
    mov byte [player_respawn_delay], 0
    call runbook_reset
    ; The seed has three life icons. Hide those lost in previous levels.
    cmp byte [lives], 3
    jae .card
    mov byte [sprites_list+30*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 7
    cmp byte [lives], 2
    jae .card
    mov byte [sprites_list+29*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 7
.card:
    xor al, al                  ; black backdrop for the level label
    call apply_level_palette
    call show_level_card
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; CGA color select: background in bits 0..3, bright foreground in bit 4,
; palette selection in bit 5. The level card supplies its own background.
apply_level_colors:
    mov al, [level_buffer+level_header.background]
apply_level_palette:
    or al, 10h
    cmp byte [level_buffer+level_header.palette], 0
    je .write
    or al, 20h
.write:
    mov dx, 03D9h
    out dx, al
    ret

; Build a centered decimal label, including multi-digit level numbers.
show_level_card:
    mov ax, [level_number]
    mov bx, 10
    xor cx, cx
.digit:
    xor dx, dx
    div bx
    add dl, '0'
    push dx
    inc cx
    or ax, ax
    jnz .digit
    mov di, level_text+6
    mov bx, (HSIZE-6*8)/2
.store:
    pop ax
    mov [di], al
    inc di
    sub bx, 4
    loop .store
    mov byte [di], 0
    mov ax, 0FFh
    push ax
    mov ax, (VSIZE-8)/2
    push ax
    push bx
    mov ax, level_text
    push ax
    call write_string
    add sp, 8
    mov ax, [ticks_elapsed]
    mov [level_card_start], ax
    mov byte [level_card_active], 1
    ret

tick_level_card:
    mov ax, [ticks_elapsed]
    sub ax, [level_card_start]
    cmp ax, LEVEL_TICKS
    jb .waiting
    mov byte [level_card_active], 0
    call clear_screen
    call update_score_display
    call init_sprites
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X]
    mov [player_spawn_x], ax
    mov ax, [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y]
    mov [player_spawn_y], ax
    call apply_level_colors
.waiting:
    ret

; Reuse the first eight enemy slots after erasing the final gameplay frame.
; Each group starts together, so the first slot signals completion for all.
tick_boss_bursts:
    push si
    push di
    mov si, sprites_list
    cmp byte [burst_round], 0
    jne .animate
    mov ax, [sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE+SPRITE_POINTS]
    add [score], ax
    call update_score_display
    mov word [laser_active_arr], 0
    mov word [laser_active_arr+2], 0
    mov di, sprites_list + 8*SPRITE_STRUCT_SIZE
    mov cx, BOSS_SLOT_INDEX+1-8
.hide:
    mov byte [di+SPRITE_COLLIDE], 6
    add di, SPRITE_STRUCT_SIZE
    loop .hide
    jmp .begin
.animate:
    mov cx, 8
.next_frame:
    call tick_animation
    jc .finished_round
    add si, SPRITE_STRUCT_SIZE
    loop .next_frame
    jmp .draw
.finished_round:
    cmp byte [burst_round], 4
    je .done
.begin:
    play_sound sound_explosion
    xor bx, bx
    mov bl, [burst_round]
    mov cl, 4
    shl bx, cl
    add bx, burst_offsets
    inc byte [burst_round]
    mov cx, 8
.spawn:
    xor ax, ax
    mov al, [bx]
    add ax, [sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE+SPRITE_X]
    mov [si+SPRITE_X], ax
    xor ax, ax
    mov al, [bx+1]
    add ax, [sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE+SPRITE_Y]
    mov [si+SPRITE_Y], ax
    mov byte [si+SPRITE_COLLIDE], 2
    push bx
    mov ax, explosion
    call start_animation
    call position_sprite
    pop bx
    add bx, 2
    add si, SPRITE_STRUCT_SIZE
    loop .spawn
.draw:
    clc
    jmp .return
.done:
    stc
.return:
    pop di
    pop si
    ret

; -----------------------------
; Title screen: draw title sprite, play melody, print captions, wait for key.
show_title_screen:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    ; Clear screen
    call clear_screen

    ; Draw title_screen sprite at x=80, y=50.
    mov byte [title_dummy_collide], 0
    mov bx, title_dummy_collide
    mov si, title_screen+6
    mov di, 2020                 ; y_base[50] + (80/4) = 2000 + 20
    mov cx, 100
    mov dx, 40
    mov ax, 0
    call draw_sprite

    play_sound melody

    ; Print "(C) THX 2026" at text cursor-equivalent position: col 13,row 20 => x=104,y=160.
    mov ax, MEGAFAST_VERSION
    call hex16_to_string
    mov word [title_line_1], 'v.'
    mov [title_line_1+2], dx
    mov byte [title_line_1+4], 0
    mov di, title_line_1
    mov si, copyright_text
    call strcat

    mov ax, 077h
    push ax
    mov ax, 160
    push ax
    mov ax, 104
    push ax
    mov ax, title_line_1
    push ax
    call write_string
    add sp, 8

    ; Print "PRESS SPACE TO PLAY" at col 10,row 22 => x=80,y=176.
    mov ax, 077h
    push ax
    mov ax, 176
    push ax
    mov ax, 80
    push ax
    mov ax, title_line_2
    push ax
    call write_string
    add sp, 8

.wait_key:
    call get_scancode
    cmp al, SC_SPACE
    jne .wait_key

    stop_sound
    mov byte [sc_head], 0
    mov byte [sc_tail], 0
    call clear_screen

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; -----------------------------
; Draw sprite at (x,y)
; Register ABI:
;   BX = collide_flag_ptr
;   SI = pic_ptr
;   DI = start_addr_bytes
;   CX = height_pixels
;   DX = draw_bytes
;   AL = y parity (y & 1)
; Uses cached sprite metadata from sprite list entries.
; Return AX=0.
draw_sprite:
    push bp
    push si
    push di

    cmp byte [bx], 7
    je .done
    or dx, dx
    jz .done

    and di, 1FFFh
    test al, 1
    jz .first_bank_ready
    or di, 2000h
.first_bank_ready:
    push di                    ; base start address for row 0
    push cx                    ; original height

    ; Pass 1: rows 0,2,4,... (already contiguous in interlaced sprite data).
    mov bp, cx
    inc bp
    shr bp, 1
    call .draw_rows

    ; Restore base/height, then Pass 2: rows 1,3,5,...
    pop cx
    pop di
    shr cx, 1
    mov bp, cx
    jz .done
    test al, 1
    jnz .second_pass_starts_even
    or di, 2000h
    jmp .second_pass_ready
.second_pass_starts_even:
    and di, 1FFFh
    add di, 80
    and di, 1FFFh
.second_pass_ready:
    call .draw_rows
    jmp .done

.draw_rows:
    ; Odd byte counts and bank crossings both require byte copies.
    push di
    push ax
    mov ax, di
    and ax, 1FFFh
    add ax, dx
    cmp ax, 2000h
    pop ax
    ja .byte_row
    test dl, 1
    jnz .byte_row
    push di
    mov cx, dx
    shr cx, 1
.collision_scan_loop:
    cmp word [es:di], 0
    je .next_collision_word
    or byte [bx], 1
    jmp .collision_scan_done
.next_collision_word:
    add di, 2
    loop .collision_scan_loop
.collision_scan_done:
    pop di

    mov cx, dx
    shr cx, 1
    rep movsw
    jmp .row_done
.byte_row:
    push ax
    mov cx, dx
.wrapped_byte:
    cmp byte [es:di], 0
    je .wrapped_no_collision
    or byte [bx], 1
.wrapped_no_collision:
    mov al, [si]
    mov [es:di], al
    inc si
    inc di
    test di, 1FFFh
    jnz .wrapped_next
    sub di, 2000h
.wrapped_next:
    loop .wrapped_byte
    pop ax
.row_done:
    pop di
    push ax
    mov ax, di
    and ax, 2000h
    add di, 80
    and di, 1FFFh
    or di, ax
    pop ax
    dec bp
    jnz .draw_rows
    ret

.done:
    xor ax, ax
    pop di
    pop si
    pop bp
    ret

; Sprite list helpers
; Sprite layout is defined in sprites.asm.
init_sprites:
    push si
    push di
    mov cl, [sprites_count]
    xor ch, ch
    mov si, sprites_list

.loop:
    push cx

    mov di, [si+SPRITE_PTR]
    call set_sprite_bitmap_and_cache
    call position_sprite

    ; Draw only active sprites at init time.
    cmp byte [si+SPRITE_COLLIDE], 6
    jae .skip_init_draw

    ; Now draw the sprite (register ABI).
    push si
    lea bx, [si+SPRITE_COLLIDE]
    mov cx, [si+SPRITE_HEIGHT]
    mov dx, [si+SPRITE_DRAW_BYTES]
    mov di, [si+SPRITE_VBUF_ADDR]
    mov ax, [si+SPRITE_Y]
    and al, 1
    mov si, [si+SPRITE_PIC_PTR]
    call draw_sprite
    pop si
.skip_init_draw:

    pop cx
    add si, SPRITE_STRUCT_SIZE
    loop .loop
    pop di
    pop si
    ret

erase_sprites:
    push si
    push di
    mov cl, [sprites_count]
    xor ch, ch
    mov si, sprites_list
.loop:
    push cx
    cmp byte [si+SPRITE_COLLIDE], 6
    jae .skip_erase
    mov cx, [si+SPRITE_HEIGHT]
    mov dx, [si+SPRITE_DRAW_BYTES]
    mov di, [si+SPRITE_VBUF_ADDR]
    mov ax, [si+SPRITE_Y]
    and al, 1
    call clear_sprite
.skip_erase:
    pop cx
    add si, SPRITE_STRUCT_SIZE
    loop .loop
    pop di
    pop si
    ret

; ------------------------------
; Update sprite positions based on velocity, check for collisions, and recompute
; each sprite's VBUF_ADDR from scratch using the current start_addr.
; AX = actual terrain displacement in pixels this frame.
update_sprites:
    push bp
    mov bp, ax
    push di
    push si

    mov cl, [sprites_count]
    xor ch, ch
    mov si, sprites_list
.loop:
    push cx
    mov al, [si+SPRITE_COLLIDE]
    cmp al, 0
    je .state_done
    cmp al, 6
    jae .addr_done
    cmp al, 1
    je .to_explode_1
    ; Collision scans may set bit zero again during an explosion.
    call tick_animation
    jc .explosion_done
    jmp .exploding

.to_explode_1:
    cmp si, sprites_list + PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE
    je .player_hit
    mov ax, [si+SPRITE_POINTS]
    or ax, ax
    jz .no_score_add
    add [score], ax
    call update_score_display
.no_score_add:
    play_sound sound_explosion
    mov byte [si+SPRITE_COLLIDE], 2
    mov ax, explosion
    call start_animation
.exploding:
    cmp si, sprites_list + (BOSS_SLOT_INDEX+1)*SPRITE_STRUCT_SIZE
    jae .position
    add [si+SPRITE_Y], bp
    jmp .position

.player_hit:
    cmp byte [lives], 0
    je .player_no_lives

    dec byte [lives]
    mov al, [lives]
    cmp al, 2
    je .hide_life_30
    cmp al, 1
    je .hide_life_29
    mov byte [sprites_list+28*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 7
    jmp .no_score_add
.hide_life_30:
    mov byte [sprites_list+30*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 7
    jmp .no_score_add
.hide_life_29:
    mov byte [sprites_list+29*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 7
    jmp .no_score_add

.player_no_lives:
    mov byte [si+SPRITE_COLLIDE], 6
    jmp .addr_done

.explosion_done:
    cmp si, sprites_list + PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE
    jne .set_explode_done
    mov byte [player_respawn_delay], 40
    mov byte [spawn_clear_ticks], 0
.set_explode_done:
    mov byte [si+SPRITE_COLLIDE], 6
    jmp .addr_done

.state_done:
    cmp si, sprites_list + (BOSS_SLOT_INDEX+1)*SPRITE_STRUCT_SIZE
    jae .position               ; HUD and player are screen-relative
    add [si+SPRITE_Y], bp
    cmp word [si+SPRITE_WAIT], 0
    je .move
    dec word [si+SPRITE_WAIT]   ; spawn frame counts toward the delay
    jnz .position
.move:
    push word [si+SPRITE_X]
    push word [si+SPRITE_Y]
    call word [si+SPRITE_MOTION]
    pop dx
    pop ax
    call update_animation
.position:
    call position_sprite
.addr_done:
    pop cx
    add si, SPRITE_STRUCT_SIZE
    dec cx
    jnz .loop
    pop si
    pop di
    pop bp
    ret

; Shared by new placements and active sprites. SI points to the slot.
; Checks out of bounds for the sprite, updates its memory position and updates its collision status if necessary.
position_sprite:
    mov ax, [si+SPRITE_X]
    cmp ax, HSIZE
    jae .outside
    cmp ax, HUD_WIDTH
    jae .check_size
    cmp si, sprites_list + (BOSS_SLOT_INDEX+1)*SPRITE_STRUCT_SIZE
    jb .outside
    cmp si, sprites_list + PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE
    je .outside
.check_size:
    mov bx, [si+SPRITE_PTR]
    mov dx, [bx]
    add dx, ax
    cmp dx, HSIZE
    ja .outside
    mov bx, [si+SPRITE_Y]
    cmp bx, VSIZE 
    jae .outside
    mov dx, [si+SPRITE_HEIGHT]
    add dx, bx
    cmp dx, VSIZE
    ja .outside

    shr ax, 1
    shr ax, 1
    shl bx, 1
    add ax, [y_base+bx]
    mov dx, [start_addr]
    shl dx, 1
    add ax, dx
    mov [si+SPRITE_VBUF_ADDR], ax
    ret
.outside:
    mov byte [si+SPRITE_COLLIDE], 7
    ret

; -----------------------------
; Update score digits shown by sprites 24..27.
; sprite 24 = thousands, 25 = hundreds, 26 = tens, 27 = ones
update_score_display:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov ax, [score]
    mov bx, 10

    ; ones -> sprite 27
    xor dx, dx
    div bx
    mov cx, ax
    mov si, sprites_list + 27*SPRITE_STRUCT_SIZE
    mov ax, dx
    shl ax, 1
    xchg ax, bx
    mov di, [numeral_ptrs+bx]
    xchg ax, bx
    call set_sprite_bitmap_and_cache
    mov ax, cx

    ; tens -> sprite 26
    xor dx, dx
    div bx
    mov cx, ax
    mov si, sprites_list + 26*SPRITE_STRUCT_SIZE
    mov ax, dx
    shl ax, 1
    xchg ax, bx
    mov di, [numeral_ptrs+bx]
    xchg ax, bx
    call set_sprite_bitmap_and_cache
    mov ax, cx

    ; hundreds -> sprite 25
    xor dx, dx
    div bx
    mov cx, ax
    mov si, sprites_list + 25*SPRITE_STRUCT_SIZE
    mov ax, dx
    shl ax, 1
    xchg ax, bx
    mov di, [numeral_ptrs+bx]
    xchg ax, bx
    call set_sprite_bitmap_and_cache
    mov ax, cx

    ; thousands -> sprite 24
    xor dx, dx
    div bx
    mov si, sprites_list + 24*SPRITE_STRUCT_SIZE
    mov ax, dx
    shl ax, 1
    xchg ax, bx
    mov di, [numeral_ptrs+bx]
    xchg ax, bx
    call set_sprite_bitmap_and_cache

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; SI = sprite entry, DI = new sprite bitmap pointer
set_sprite_bitmap_and_cache:
    mov [si+SPRITE_PTR], di
    mov ax, [di+4]
    mov [si+SPRITE_DRAW_BYTES], ax
    mov ax, [di+2]
    mov [si+SPRITE_HEIGHT], ax
    lea ax, [di+6]
    mov [si+SPRITE_PIC_PTR], ax
    ret


; After scrolling, only terrain is visible. The fixed spawn Y is even.
; Check both scanlines across the 16-pixel nose before drawing any sprites.
tick_player_respawn:
    cmp byte [sprites_list+PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE+SPRITE_COLLIDE], 6
    jne .done
    cmp byte [lives], 0
    je .done
    cmp byte [player_respawn_delay], 0
    je .check
    dec byte [player_respawn_delay]
    ret
.check:
    mov bx, [player_spawn_y]
    shl bx, 1
    mov ax, [start_addr]
    shl ax, 1
    add ax, [y_base+bx]
    mov bx, [player_spawn_x]
    shr bx, 1
    shr bx, 1
    add bx, ax
    mov cx, 4
.column:
    and bx, CGA_WRAP_SIZE*2-1
    mov al, [es:bx]
    or al, [es:bx+CGA_WRAP_SIZE*2]
    jnz .blocked
    inc bx
    loop .column
    ; Let 20 more game ticks pass after the first clear sample.
    cmp byte [spawn_clear_ticks], 20
    jae respawn_player
    inc byte [spawn_clear_ticks]
.done:
    ret
.blocked:
    mov byte [spawn_clear_ticks], 0
    ret

; Respawn sprite 31 at saved spawn position and reactivate it.
respawn_player:
    push ax
    push bx
    push si
    push di

    mov si, sprites_list + PLAYER_SPRITE_INDEX*SPRITE_STRUCT_SIZE
    mov di, vert_space_ship
    call set_sprite_bitmap_and_cache

    mov ax, [player_spawn_x]
    mov [si+SPRITE_X], ax
    mov ax, [player_spawn_y]
    mov [si+SPRITE_Y], ax

    mov word [si+SPRITE_VX], 0
    mov word [si+SPRITE_VY], 0
    mov word [si+SPRITE_POINTS], 0

    mov byte [si+SPRITE_COLLIDE], 0
    call position_sprite
    play_sound melody

    pop di
    pop si
    pop bx
    pop ax
    ret

draw_sprites:
    push si
    push di
    mov cl, [sprites_count]
    xor ch, ch
    mov si, sprites_list
.loop:
    push cx
    cmp byte [si+SPRITE_COLLIDE], 6
    jae .skip_draw
    push si
    ; Only advance_laser may trigger the boss's death sequence.
    mov bx, boss_overlap
    cmp si, sprites_list+BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE
    je .draw
    lea bx, [si+SPRITE_COLLIDE]
.draw:
    mov cx, [si+SPRITE_HEIGHT]
    mov dx, [si+SPRITE_DRAW_BYTES]
    mov di, [si+SPRITE_VBUF_ADDR]
    mov ax, [si+SPRITE_Y]
    and al, 1
    mov si, [si+SPRITE_PIC_PTR]
    call draw_sprite
    pop si
.skip_draw:
    pop cx

    add si, SPRITE_STRUCT_SIZE
    loop .loop
    pop di
    pop si
    ret

; -----------------------------
; Clear sprite area with color 0 at cached start position.
; Register ABI:
;   DI = start_addr_bytes
;   CX = height_pixels
;   DX = draw_bytes
;   AL = y parity (y & 1)
; Assumes clipping/out-of-bounds already handled in update_sprites.
clear_sprite:
    push bp
    push di

    and di, 1FFFh
    test al, 1
    jz .first_bank_ready
    or di, 2000h
.first_bank_ready:
    push di                    ; base start address for row 0
    push cx                    ; original height
    push ax                    ; preserve y parity while AX is used as clear color
    xor ax, ax

    ; Pass 1: rows 0,2,4,...
    mov bp, cx
    inc bp
    shr bp, 1
    call .clear_rows

    ; Pass 2: rows 1,3,5,...
    pop ax
    pop cx
    pop di
    shr cx, 1
    mov bp, cx
    jz .done
    test al, 1
    jnz .second_pass_starts_even
    or di, 2000h
    jmp .second_pass_ready
.second_pass_starts_even:
    and di, 1FFFh
    add di, 80
    and di, 1FFFh
.second_pass_ready:
    call .clear_rows
    jmp .done

.clear_rows:
    push di
    mov ax, di
    and ax, 1FFFh
    add ax, dx
    cmp ax, 2000h
    ja .byte_row
    test dl, 1
    jnz .byte_row
    xor ax, ax
    mov cx, dx
    shr cx, 1
    rep stosw
    jmp .row_done
.byte_row:
    xor ax, ax
    mov cx, dx
.wrapped_byte:
    mov [es:di], al
    inc di
    test di, 1FFFh
    jnz .wrapped_next
    sub di, 2000h
.wrapped_next:
    loop .wrapped_byte
.row_done:
    pop di
    mov ax, di
    and ax, 2000h
    add di, 80
    and di, 1FFFh
    or di, ax
    xor ax, ax
    dec bp
    jnz .clear_rows
    ret

.done:
    xor ax, ax
    pop di
    pop bp
    ret

; -----------------------------
; Set CGA CRTC start address
; BX = start address in words
set_start_addr:
    mov dx, 3D4h
    mov al, 0Ch
    out dx, al
    inc dx
    mov al, bh
    out dx, al

    dec dx
    mov al, 0Dh
    out dx, al
    inc dx
    mov al, bl
    out dx, al
    ret

; -----------------------------
; Sync for the next vertical retrace start
sync_vertical_retrace:
    mov dx, 03DAh
;.wait_no_retrace:
;    in al, dx
;    test al, 08h
;    jnz .wait_no_retrace
.wait_retrace:
    in al, dx
    test al, 08h
    jz .wait_retrace
    ret

; -----------------------------
; Install INT 9h handler (keyboard IRQ)
install_int9:
    push es
    cli
    mov ah, 35h
    mov al, 09h
    int 21h
    mov [old9_off], bx
    mov [old9_seg], es
    mov dx, int9_handler
    mov ax, 2509h
    int 21h
    sti
    pop es
    ret

; -----------------------------
; Restore original INT 9h handler
restore_int9:
    push ds
    cli
    mov dx, [old9_off]
    mov ds, [old9_seg]
    mov ax, 2509h
    int 21h
    sti
    pop ds
    ret

; -----------------------------
; Update held keys during gameplay and pause. AL = raw event or zero.
read_key_event:
    call get_scancode
    test al, al
    jz .done
    cmp al, SC_PREFIX_E0
    je read_key_event
    cmp al, SC_PREFIX_E1
    je read_key_event

    ; Set 1 uses bit 7 for releases. Keep AL intact for Space and Esc.
    mov bl, al
    and bx, SC_CODE_MASK
    mov ah, 1
    test al, SC_RELEASE_BIT
    jz .store_key
    dec ah
.store_key:
    mov [key_down+bx], ah
.done:
    ret

; get next scancode from buffer, or 0 if empty. Return in AL.
get_scancode:
    cli
    xor bh, bh
    mov bl, [sc_tail]

    cmp byte bl, [sc_head]
    je .empty
    mov al, [sc_buf+bx]
    inc bl
    and bl, 0Fh
    mov [sc_tail], bl
    jmp .got_scancode
.empty:
    mov al, 0
.got_scancode:
    sti
    ret
; -----------------------------
; INT 9h handler: read scancode, set flag, store in our buffer
int9_handler:
    push ax
    push bx
    push ds

    push cs ; set DS = CS for accessing our data
    pop ds

    in al, 60h ; get scancode from keyboard controller
    push ax
    in  al, 61h ; Ack the interrupt by toggling bit 7 of port 61h
    mov ah, al
    or  al, 80h
    out 61h, al
    mov al, ah
    out 61h, al
    pop ax
    ; Push scan code into ring buffer (overwrite oldest on full)
    xor bh, bh
    mov bl, [sc_head]

    mov [sc_buf+bx], al
    inc bl
    and bl, 0Fh
    cmp bl, [sc_tail]
    jne .store_head
    ; buffer full: advance tail
    mov bh, [sc_tail]
    inc bh
    and bh, 0Fh
    mov [sc_tail], bh
.store_head:
    mov [sc_head], bl
    cmp al, SC_ESC
    jne .done
    mov byte [esc_flag], 1

.done:
    mov al, 20h
    out 20h, al

    pop ds
    pop bx
    pop ax
    iret


; -----------------------------
; Set PIT channel 0 rate (divisor in AX, 0 means 65536)
set_pit_rate:
    push ax
    mov al, 36h
    out 43h, al
    pop ax
    out 40h, al
    mov al, ah
    out 40h, al
    ret

; -----------------------------
; Install INT 1Ch handler (BIOS timer tick)
install_int1c:
    push es
    cli
    mov ah, 35h
    mov al, 1Ch
    int 21h
    mov [old1c_off], bx
    mov [old1c_seg], es
    mov dx, int1c_handler
    mov ax, 251Ch
    int 21h
    sti
    pop es
    ret

; -----------------------------
; Restore original INT 1Ch handler
restore_int1c:
    push ds
    cli
    mov dx, [old1c_off]
    mov ds, [old1c_seg]
    mov ax, 251Ch
    int 21h
    sti
    pop ds
    ret

; -----------------------------
; INT 1Ch handler: set tick flag, chain old handler at ~18.2 Hz
; This routine also plays sound effects.
int1c_handler:
    push si

    mov byte [cs:tick_flag], 1
    inc word [cs:ticks_elapsed]

    mov si, [cs:sound_ptr]
    or si, si
    jz .check_tick_overflow

    push ax
    push bx

    mov bx, [cs:si]
    or bx, bx
    jz .stop_sound

    mov al, 0B6h
    out 43h, al
    mov al, bl
    out 42h, al
    mov al, bh
    out 42h, al

    add si, 2
    mov [cs:sound_ptr], si
    mov bx, [cs:si]
    or bx, bx
    jnz .after_sound

.stop_sound:
    mov word [cs:sound_ptr], 0
    in al, 61h
    and al, 0FCh
    out 61h, al

.after_sound:
    pop bx
    pop ax 

.check_tick_overflow:
    pop si
    add [cs:tick_acc], word CLOCK_TICKS
    jno .no_overflow
    jmp far [cs:old1c_off]
.no_overflow:
    iret

%include "utility.asm"
%include "graphics.asm"
%include "highscores.asm"
%include "animation.asm"
%include "level_format.inc"
%include "level_loader.asm"
%include "rungine.asm"
%include "debug.asm"

; =====================================================================
; DATA SECTION
;
;


section .data align=16

; -----------------------------
seed  dw 0
scroll_counter db 0
terrain_ptr dw 0
terrain_tile_ptr dw 0
terrain_line times HSIZE/4 db 0
terrain_left_masks db 0FFh, 03Fh, 00Fh, 003h
terrain_right_masks db 0C0h, 0F0h, 0FCh, 0FFh
x1    dw 0
y1    dw 0
x2    dw 0
y2    dw 0
w     dw 0
h     dw 0
color db 0
title_dummy_collide db 0
title_line_1 times 40 db 0
copyright_text db " (C) THX 2026",0
title_line_2 db "PRESS SPACE TO PLAY",0
game_over_text db "GAME OVER",0
level_text db "LEVEL ", 0,0,0,0,0,0
level_number dw 1
direct_start db 0
level_card_active db 0
level_card_start dw 0
burst_round db 0
; Four groups of eight (X,Y) offsets across the 64x32 hull.
burst_offsets:
    db 20,8, 28,4, 36,8, 12,12, 44,12, 20,16, 28,20, 36,16
    db  8,4, 24,0, 40,4, 52,8,  4,16, 16,20, 32,24, 48,20
    db  0,8, 12,0, 28,8, 44,0, 56,12,  8,24, 24,20, 44,24
    db  0,0, 16,8, 32,0, 56,4,  0,24, 16,20, 36,24, 56,24
scratch_string times 256 db 0
stats_pending db 0

; ----------------------------- Keyboard buffer (ring of 16 bytes)
sc_head        db 0
sc_tail        db 0
sc_buf         times 16 db 0
key_down       times 128 db 0
esc_flag      db 0

old9_off dw 0
old9_seg dw 0

; ------------------------------ Timer handler

ticks_elapsed dw 0
tick_flag db 0
old1c_off dw 0
old1c_seg dw 0
tick_acc dw 0
score dw 0
lives db 3
player_respawn_delay db 0
spawn_clear_ticks db 0
bios_charset_ptr dw 0FA6Eh,0f000h      ; CGA font data 
player_spawn_x dw 64
player_spawn_y dw 64
numeral_ptrs dw numeral_0, numeral_1, numeral_2, numeral_3, numeral_4, numeral_5, numeral_6, numeral_7, numeral_8, numeral_9

; ------------------------------ Laser state (4 independent beams)
laser_x_arr dw 0, 0, 0, 0
laser_y_arr dw 0, 0, 0, 0
laser_active_arr db 0, 0, 0, 0
laser_next_slot db 0

; ------------------------------ Precomputed Y offsets for CGA mode 4 row addressing math
y_base:
%assign __y 0
%rep VSIZE
%if (__y & 1)
    dw 8192 + ((__y-1)/2)*80
%else
    dw (__y/2)*80
%endif
%assign __y __y + 1
%endrep

%include "sprites.asm"
%include "sounds.asm"
%include "sequences.asm"

sprites_list_seed times (32*SPRITE_STRUCT_SIZE) db 0

%ifdef DEBUG_TICKS
ticks_array times TICKS_ARRAY_SIZE dw 0
ticks_index dw 0
%endif

; The DOS loader leaves the rest of the COM segment available for level data.
; Keep this in BSS so the executable contains no zero-filled level buffer.
section .bss
level_buffer resb 1
section .data
