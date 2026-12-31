; The current level occupies the free space above the COM image. Its header
; becomes the runtime directory after its offsets are rebased in place.
level_filename db 'LEVEL'
level_file_digit db '1'
    db '.BIN',0
level_error db 'Cannot load LEVEL'
level_error_digit db '1'
    db '.BIN (missing, invalid or too large).',13,10,'$'

; DOS COM command tail: length at PSP:80h, characters at PSP:81h.
; Accept exactly one hex digit with optional spaces/tabs around it.
load_starting_level:
    mov word [level_number], 1
    mov byte [direct_start], 0
    xor cx, cx
    mov cl, [80h]
    mov bx, 81h
    mov dl, 0FFh
    jcxz .load
.scan:
    mov al, [bx]
    inc bx
    cmp al, ' '
    je .next
    cmp al, 9
    je .next
    cmp dl, 0FFh
    jne .load
    cmp al, '0'
    jb .load
    cmp al, '9'
    jbe .number
    or al, 20h
    cmp al, 'a'
    jb .load
    cmp al, 'f'
    ja .load
    sub al, 'a'-10
    jmp .save
.number:
    sub al, '0'
.save:
    mov dl, al
.next:
    loop .scan
    cmp dl, 0FFh
    je .load
    mov [level_number], dl
    mov byte [direct_start], 1
.load:
    call level_digit
    mov [level_file_digit], al
    mov dx, level_filename
    jmp load_level

; Return the filename digit for the logical level, including direct starts.
level_digit:
    mov ax, [level_number]
    dec ax
    cmp ax, 4
    jae .fallback
    add al, '1'
    ret
.fallback:
    ; Keep the original odd/even selection outside levels 1 through 4.
    mov al, '1'
    test byte [level_number], 1
    jnz .done
    inc al
.done:
    ret

; A failed read may have overwritten the buffer, so return to DOS on error.
select_level_file:
    call level_digit
    cmp al, [level_file_digit]
    je .ready
    mov [level_file_digit], al
    mov dx, level_filename
    call load_level
    jc .failed
.ready:
    ret
.failed:
    call restore_game_interrupts
    mov ax, 0003h
    int 10h
level_load_failed:
    mov al, [level_file_digit]
    mov [level_error_digit], al
    mov dx, level_error
    mov ah, 09h
    int 21h
    mov ax, 4C01h
    int 21h

terrain_tile_start equ level_buffer + level_header.tile
terrain_tile_end   equ level_buffer + level_header.terrain
terrain_start      equ level_buffer + level_header.terrain
terrain_data_end   equ level_buffer + level_header.actors
level_events       equ level_buffer + level_header.events
level_end          equ level_buffer + level_header.end
mine_actor         equ level_buffer + level_header.mine

; DS:DX = ASCIIZ path. Carry on error. Reserve 4 KiB below the current
; stack and read one extra byte to detect files that exceed the budget.
load_level:
    mov ax, 3D00h
    int 21h
    jc .fail
    mov bx, ax
    mov cx, sp
    sub cx, 4096
    jc .close_error
    mov dx, level_buffer
    sub cx, dx
    jbe .close_error
    inc cx
    push cx
    mov ah, 3Fh
    int 21h
    pop cx
    jc .close_error
    cmp ax, cx
    jae .close_error
    push ax
    mov ah, 3Eh
    int 21h
    pop ax
    jc .fail
    jmp bind_level
.close_error:
    mov ah, 3Eh
    int 21h
.fail:
    stc
    ret

; AX = byte count. Only resource IDs from the compiled tables can become
; code or bitmap pointers. This conversion runs once per load.
bind_level:
    push si
    push di
    mov si, level_buffer
    cmp ax, level_header_size
    jb .bad
    cmp word [si], 'MF'
    jne .bad
    cmp word [si+2], 'LV'
    jne .bad
    cmp word [si+level_header.version], LEVEL_VERSION
    jne .bad
    cmp word [si+level_header.tile], level_header_size
    jne .bad
    cmp [si+level_header.end], ax
    jne .bad
    cmp byte [si+level_header.background], 15
    ja .bad
    cmp byte [si+level_header.palette], 1
    ja .bad
    mov bx, level_header.tile
.rebase:
    cmp [si+bx], ax
    ja .bad
    add [si+bx], si
    jc .bad
    add bx, 2
    cmp bx, level_header.background   ; only the offset words are relocated
    jb .rebase

    mov ax, [terrain_start]
    sub ax, [terrain_tile_start]
    jbe .bad
    xor dx, dx
    mov cx, TERRAIN_ROW_BYTES
    div cx
    or dx, dx
    jnz .bad

    ; The renderer assumes every nonempty run fits its 308-pixel row.
    mov si, [terrain_start]
    mov di, [terrain_data_end]
    cmp si, di
    ja .bad
    xor dx, dx
.run:
    cmp si, di
    je .rows_done
    mov al, [si]
    inc si
    and ax, 7Fh
    jz .bad
    add dx, ax
    cmp dx, HSIZE-HUD_WIDTH
    jb .run
    ja .bad
    xor dx, dx
    jmp .run
.rows_done:
    or dx, dx
    jnz .bad
    mov di, [level_events]
    mov ax, di
    sub ax, si
    jbe .bad
    test ax, actor_size-1
    jnz .bad
    mov ax, [mine_actor]
    call check_actor
    jc .bad
.actor:
    mov bx, [si+actor.bitmap]
    or bx, bx
    jz .bad
    cmp bx, bitmap_ids_count
    ja .bad
    shl bx, 1
    mov ax, [bitmap_ids+bx]
    mov [si+actor.bitmap], ax
    mov bx, [si+actor.motion]
    or bx, bx
    jz .bad
    cmp bx, motion_ids_count
    ja .bad
    shl bx, 1
    mov ax, [motion_ids+bx]
    mov [si+actor.motion], ax
    mov bx, [si+actor.animation]
    cmp bx, animation_ids_count
    ja .bad
    shl bx, 1
    mov ax, [animation_ids+bx]
    mov [si+actor.animation], ax
    cmp byte [si+actor.phase], 40
    jae .bad
    cmp byte [si+actor.boss], 1
    ja .bad
    add si, actor_size
    cmp si, di
    jb .actor

    mov cx, [level_end]
    sub cx, si
    xor dx, dx
.event:
    jcxz .ok
    sub cx, event_size
    jc .bad
    cmp [si+event.y], dx
    jb .bad
    mov dx, [si+event.y]
    cmp dx, 0FFFFh
    je .bad
    mov ax, [si+event.actor]
    add ax, level_buffer
    jc .bad
    mov [si+event.actor], ax
    call check_actor
    jc .bad
    add si, event_size
    jmp .event
.ok:
    clc
    jmp .return
.bad:
    stc
.return:
    pop di
    pop si
    ret

; AX must point at the beginning of a template, not an arbitrary byte.
check_actor:
    cmp ax, [level_events]
    jae .bad
    sub ax, [terrain_data_end]
    jc .bad
    test ax, actor_size-1
    jnz .bad
    clc
    ret
.bad:
    stc
    ret
