;
; Debug service routines
;
;

; BIOS page zero ignores the scrolling CRTC offset. Save its seven cells,
; render "SS TTTT", then move the pixels to the visible top row.
debug_print_stats:
    push si
    push di
    push word [ticks_elapsed]
    call .swap_cells
    xor bh, bh
    mov dx, 0002h               ; row 1, column 3 (zero-based BIOS coordinates)
    call set_cursor_pos_bios
    xor ax, ax
    xor cx, cx
    mov cl, [sprites_count]
    mov si, sprites_list
    jcxz .print
.count:
    cmp byte [si+SPRITE_COLLIDE], 6
    adc al, 0                   ; same active test as draw_sprites
    add si, SPRITE_STRUCT_SIZE
    loop .count
.print:
    call print_hex8_bios
    mov ax, 0E20h
    mov bx, 0003h
    int 10h
    pop ax
    call print_hex16_bios
    call .swap_cells            ; restore page zero, capture BIOS output

    cld
    mov si, scratch_string
    xor bx, bx
.row:
    mov di, [start_addr]
    shl di, 1
    add di, [y_base+bx]
    add di, 4                   ; two character cells
    and di, 1FFFh
    test bl, 2
    jz .even
    or di, 2000h
.even:
    mov cx, 7
.word:
    movsw
    test di, 1FFFh
    jnz .next
    sub di, 2000h
.next:
    loop .word
    add bx, 2
    cmp bx, 16
    jb .row
    pop di
    pop si
    ret

.swap_cells:
    xor bx, bx
    mov si, scratch_string
.save_row:
    mov di, [y_base+bx]
    add di, 4
    mov cx, 7
.cell:
    mov ax, [si]
    xchg ax, [es:di]
    mov [si], ax
    add si, 2
    add di, 2
    loop .cell
    add bx, 2
    cmp bx, 16
    jb .save_row
    ret

%ifdef DEBUG_TICKS

; records the tickes elapsed in an array for profiling reasons
;
;
record_ticks:
    mov bx, [ticks_index]
    shl bx, 1
    mov ax, [ticks_elapsed]
    mov [ticks_array+bx], ax
    inc word [ticks_index]
    cmp word [ticks_index], TICKS_ARRAY_SIZE
    jb .skip_reset
    mov word [ticks_index], 0
.skip_reset:
    ret

; Print all tick samples in array order as four hexadecimal digits each.
print_ticks_array:
    push si
    cld
    mov si, ticks_array
    mov cx, [ticks_index]
    jcxz .done
.next_tick:
    lodsw
    push cx
    call print_hex16_dos
    mov dl, ' '
    mov ah, 02h
    int 21h
    pop cx
    loop .next_tick

.done:
    mov dl, 0Dh
    mov ah, 02h
    int 21h
    mov dl, 0Ah
    mov ah, 02h
    int 21h
    pop si
    ret
%endif

%ifdef DEBUG_START_ADDR
; Print the start address of the CGA buffer in the top left corner in graphics mode
;
;
debug_print_start_addr:
    mov ax, [start_addr]
    call hex16_to_string
    mov [scratch_string], ax
    mov [scratch_string+2], dx
    mov [scratch_string+4], 0
; clear space
    mov ax, HUD_WIDTH
    push ax            ; x1=HUD_WIDTH
    xor ax, ax
    push ax            ; y1=0
    mov ax, HUD_WIDTH+31
    push ax            ; x2=HUD_WIDTH+31
    mov ax, 7
    push ax            ; y2=1
    xor ax, ax
    push ax            ; pattern=0 (black)
    call fill_rect
    add sp, 10
; print string
    mov ax, 0ffh
    push ax                        ; color mask
    mov ax, 0
    push ax                        ; y (row 12 * 8)
    mov ax, HUD_WIDTH
    push ax                        ; x
    mov ax,scratch_string                        ; ASCIIZ pointer
    push ax
    call write_string
    add sp, 8

    call write_string
    ret
%endif
