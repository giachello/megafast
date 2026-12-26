;
; Debug service routines
;
;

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
