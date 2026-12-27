; AX is the number of pixels scrolled this frame, including zero.
; Update existing sprites before admitting new ones at their terrain positions.
runbook_reset:
    mov word [world_y], 0
    mov word [next_event], level_events
    mov byte [boss_active], 0
    ret

runbook_tick:
    add [world_y], ax
    call update_sprites
    push si
    push di
.next:
    mov bx, [next_event]
    mov ax, [world_y]
    sub ax, [bx+event.y]
    jb .done
    cmp word [bx+event.y], 0FFFFh
    je .done
    mov di, [bx+event.actor]
    cmp byte [di+actor.boss], 0
    jne .boss
    mov si, sprites_list
    mov cx, BOSS_SLOT_INDEX
.find:
    cmp byte [si+SPRITE_COLLIDE], 6
    jae .spawn
    add si, SPRITE_STRUCT_SIZE
    loop .find
    ; Skip a missed placement instead of blocking later events.
    jmp .advance
.boss:
    mov si, sprites_list + BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE
    mov byte [boss_active], 1
.spawn:
    mov [si+SPRITE_Y], ax       ; overshoot for odd rows or larger scroll steps
    mov ax, [bx+event.x]
    cmp ax, RANDOM_X
    jne .position
    call rand16
    mov bx, [di+actor.bitmap]
    mov cx, HSIZE-HUD_WIDTH-2*MOUNTAIN_MAX_HEIGHT+1
    sub cx, [bx]
    xor dx, dx
    div cx
    mov ax, HUD_WIDTH+MOUNTAIN_MAX_HEIGHT
    add ax, dx
.position:
    mov [si+SPRITE_X], ax
    mov ax, [di+actor.points]
    mov [si+SPRITE_POINTS], ax
    mov ax, [di+actor.motion]
    mov [si+SPRITE_MOTION], ax
    mov ax, [di+actor.vx]
    mov [si+SPRITE_VX], ax
    mov ax, [di+actor.vy]
    mov [si+SPRITE_VY], ax
    mov ax, [di+actor.delay]
    mov [si+SPRITE_WAIT], ax
    mov al, [di+actor.phase]
    mov [si+SPRITE_PHASE], al
    mov word [si+SPRITE_STATE], 0
    mov byte [si+SPRITE_COLLIDE], 0
    mov di, [di+actor.bitmap]
    call set_sprite_bitmap_and_cache
    call position_sprite
.advance:
    add word [next_event], event_size
    jmp .next
.done:
    pop di
    pop si
    ret

; SI = live sprite. Motion routines may modify AX/BX/CX/DX and the sprite.
; Scrolling has already been applied. SPRITE_STATE is private scratch space.
move_linear:
    mov ax, [si+SPRITE_VX]
    add [si+SPRITE_X], ax
    mov ax, [si+SPRITE_VY]
    add [si+SPRITE_Y], ax
    ret

; Apply the difference between samples so X starts at the authored position.
; VX and VY still provide linear drift.
move_cosine:
    xor bh, bh
    mov bl, [si+SPRITE_PHASE]
    shl bx, 1
    mov ax, [cosine_table_40+bx]
    add bx, 2
    cmp bx, 40*2
    jb .sample
    xor bx, bx
.sample:
    mov dx, [cosine_table_40+bx]
    sub dx, ax
    add [si+SPRITE_X], dx
    shr bx, 1
    mov [si+SPRITE_PHASE], bl
    jmp move_linear
