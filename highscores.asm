; MEGAFAST.HI contains ten records: three ASCII initials and a little-endian
; unsigned word. Records are kept in descending score order.
HI_COUNT equ 10
HI_SIZE equ 5
HI_BYTES equ HI_COUNT*HI_SIZE
HI_LAST equ hi_table+HI_BYTES-HI_SIZE

; Called before installing the game interrupt handlers. Only DOS error 2
; (file not found) warrants creating a file. Never replace an invalid table.
load_high_scores:
    mov dx, hi_filename
    mov ax, 3D00h
    int 21h
    jnc .read
    cmp ax, 2
    jne .error
    xor cx, cx
    mov dx, hi_filename
    mov ah, 3Ch
    int 21h
    jc .error
    jmp write_high_scores
.read:
    mov bx, ax
    mov dx, hi_buffer
    mov cx, HI_BYTES+1
    mov ah, 3Fh
    int 21h
    jc .close_error
    cmp ax, HI_BYTES
    jne .close_error
    mov ah, 3Eh
    int 21h
    jc .error
    mov bx, hi_buffer
    mov dx, 0FFFFh
    mov cx, HI_COUNT
.validate:
    cmp dx, [bx+3]
    jb .error
    mov dx, [bx+3]
    push cx
    mov cx, 3
.letter:
    mov al, [bx]
    inc bx
    cmp al, '_'
    je .valid
    sub al, 'A'
    cmp al, 25
    ja .bad_name
.valid:
    loop .letter
    pop cx
    add bx, 2
    loop .validate
    push si
    push di
    push es
    push ds
    pop es
    cld
    mov si, hi_buffer
    mov di, hi_table
    mov cx, HI_BYTES/2
    rep movsw
    pop es
    pop di
    pop si
    ret
.bad_name:
    pop cx
    jmp .error
.close_error:
    mov ah, 3Eh
    int 21h
.error:
    mov byte [hi_error], 1
    ret

save_high_scores:
    cmp byte [hi_error], 0
    jne .done
    mov dx, hi_filename
    mov ax, 3D01h              ; overwrite exactly 50 bytes without truncating
    int 21h
    jc load_high_scores.error
    jmp write_high_scores
.done:
    ret

; AX = open DOS handle. Check both short writes and close errors.
write_high_scores:
    mov bx, ax
    mov dx, hi_table
    mov cx, HI_BYTES
    mov ah, 40h
    int 21h
    jc load_high_scores.close_error
    cmp ax, HI_BYTES
    jne load_high_scores.close_error
    mov ah, 3Eh
    int 21h
    jc load_high_scores.error
    ret

; Move lower scores down one position. Existing ties retain precedence.
insert_high_score:
    mov ax, [score]
    cmp ax, [HI_LAST+3]
    jbe .done
    mov bx, HI_LAST
.shift:
    cmp bx, hi_table
    je .place
    cmp ax, [bx-HI_SIZE+3]
    jbe .place
    mov dx, [bx-HI_SIZE]
    mov [bx], dx
    mov dl, [bx-HI_SIZE+2]
    mov [bx+2], dl
    mov dx, [bx-HI_SIZE+3]
    mov [bx+3], dx
    sub bx, HI_SIZE
    jmp .shift
.place:
    mov [bx+3], ax
    mov ax, [hi_name]
    mov [bx], ax
    mov al, [hi_name+2]
    mov [bx+2], al
    mov [hi_new_entry], bx
.done:
    ret

; Right-align unsigned AX in the five characters ending at DI.
hi_decimal:
    mov bx, 10
    mov cx, 5
.digit:
    xor dx, dx
    div bx
    add dl, '0'
    mov [di], dl
    dec di
    dec cx
    or ax, ax
    jnz .digit
    jcxz .done
.pad:
    mov byte [di], ' '
    dec di
    loop .pad
.done:
    ret

; Draw an ASCIIZ label using the game's scrolling CGA font renderer.
%macro HI_TEXT 4
    push si
    push di
    mov ax, %4
    push ax
    mov ax, %3
    push ax
    mov ax, %2
    push ax
    mov ax, %1
    push ax
    call write_string
    add sp, 8
    pop di
    pop si
%endmacro

hi_clear:
    xor bx, bx
    mov [start_addr], bx
    call set_start_addr
    cld
    xor ax, ax
    xor di, di
    mov cx, 8192
    rep stosw
    set_cga_palette 0,1,0
    ret

; BIOS keyboard handling has been restored before accepting initials.
enter_high_score:
    call hi_clear
    HI_TEXT hi_prompt, 104, 48, 0FFh
    HI_TEXT hi_result, 88, 72, 0AAh
    HI_TEXT hi_help, 40, 144, 055h
    xor si, si
.redraw:
    HI_TEXT hi_name, 148, 104, 0FFh
.key:
    xor ah, ah
    int 16h
    cmp al, 13
    je .confirm
    cmp al, 8
    je .backspace
    cmp si, 3
    jae .key
    and al, 0DFh
    cmp al, 'A'
    jb .key
    cmp al, 'Z'
    ja .key
    push ax
    HI_TEXT hi_name, 148, 104, 0
    pop ax
    mov [hi_name+si], al
    inc si
    jmp .redraw
.backspace:
    or si, si
    jz .key
    HI_TEXT hi_name, 148, 104, 0
    dec si
    mov byte [hi_name+si], '_'
    jmp .redraw
.confirm:
    cmp si, 3
    jne .key
    ret

high_score_screen:
    mov ax, [score]
    mov di, hi_result_end-1
    call hi_decimal
    mov ax, [score]
    cmp ax, [HI_LAST+3]
    jbe .show
    call enter_high_score
    call insert_high_score
    call save_high_scores
.show:
    call hi_clear
    HI_TEXT hi_title, 116, 8, 0FFh
    HI_TEXT hi_result, 88, 24, 0AAh
    mov si, hi_table
    mov word [hi_y], 44
    mov byte [hi_row+1], '1'
.row:
    mov ax, [si]
    mov [hi_row+5], ax
    mov al, [si+2]
    mov [hi_row+7], al
    mov ax, [si+3]
    mov di, hi_row_end-1
    call hi_decimal
    mov dx, 0FFh
    cmp si, [hi_new_entry]
    jne .print
    mov dx, 0AAh
.print:
    HI_TEXT hi_row, 96, [hi_y], dx
    add si, HI_SIZE
    add word [hi_y], 12
    inc byte [hi_row+1]
    cmp byte [hi_row+1], ':'
    jne .next
    mov word [hi_row], '10'
.next:
    cmp si, hi_table+HI_BYTES
    jb .row
    cmp byte [hi_error], 0
    je .wait
    HI_TEXT hi_warning, 48, 168, 0AAh
.wait:
    HI_TEXT hi_exit, 76, 184, 055h
    xor ah, ah
    int 16h
    ret

hi_filename db 'MEGAFAST.HI',0
hi_table:
%rep HI_COUNT
    db '___'
    dw 0
%endrep
hi_buffer times HI_BYTES+1 db 0
hi_error db 0
hi_new_entry dw 0
hi_y dw 0
hi_title db 'HIGH SCORES',0
hi_prompt db 'NEW HIGH SCORE',0
hi_name db '___',0
hi_help db 'TYPE 3 LETTERS   ENTER TO SAVE',0
hi_exit db 'PRESS ANY KEY TO EXIT',0
hi_warning db 'SCORE FILE ERROR - NOT SAVED',0
hi_result db 'YOUR SCORE   00000'
hi_result_end db 0
hi_row db ' 1   ___   00000'
hi_row_end db 0
