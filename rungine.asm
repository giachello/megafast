; AX is the number of pixels scrolled this frame, including zero.
; Update existing sprites before admitting new ones at their terrain positions.
runbook_reset:
    mov word [world_y], 0
    mov ax, [level_events]
    mov [next_event], ax
    mov byte [boss_active], 0
    mov byte [burst_round], 0
    ret

runbook_tick:
    add [world_y], ax
    call update_sprites
    push si
    push di
.next:
    mov bx, [next_event]
    cmp bx, [level_end]
    jae .done
    mov ax, [world_y]
    sub ax, [bx+event.y]
    jb .done
    mov di, [bx+event.actor]
    cmp byte [di+actor.boss], 0
    jne .boss
    call find_enemy_slot
    jnc .spawn
    ; Skip a missed placement instead of blocking later events.
    jmp .advance
.boss:
    mov si, sprites_list + BOSS_SLOT_INDEX*SPRITE_STRUCT_SIZE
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

    ; Sample the first four pixels before activating a random placement.
    ; Wrap within the 8 KiB bank, then restore the scanline parity bit.
    mov bx, [si+SPRITE_Y]
    cmp bx, VSIZE
    jae .advance
    shl bx, 1
    mov bx, [y_base+bx]
    mov cx, ax
    shr cx, 1
    shr cx, 1
    add bx, cx
    mov dx, [start_addr]
    shl dx, 1
    add bx, dx
    and bx, 1FFFh
    test byte [si+SPRITE_Y], 1
    jz .check_byte
    or bx, 2000h
.check_byte:
    cmp byte [es:bx], 0
    jne .advance
.position:
    cmp byte [di+actor.boss], 0
    je .init
    mov byte [boss_active], 1
    mov byte [boss_hp], BOSS_HITS
    mov byte [mine_timer], MINE_INTERVAL
    mov byte [mine_lane], 0
.init:
    call init_actor
.advance:
    add word [next_event], event_size
    jmp .next
.done:
    pop di
    pop si
    ret

; Return a free pooled slot in SI, or carry set if full. Clobbers CX.
find_enemy_slot:
    mov si, sprites_list
    mov cx, BOSS_SLOT_INDEX
.find:
    cmp byte [si+SPRITE_COLLIDE], 6
    jae .found
    add si, SPRITE_STRUCT_SIZE
    loop .find
    stc
    ret
.found:
    clc
    ret

; SI = slot, DI = actor, AX = X, SPRITE_Y already set by caller.
init_actor:
    mov [si+SPRITE_X], ax
    mov ax, [di+actor.points]
    mov [si+SPRITE_POINTS], ax
    mov ax, [di+actor.motion]
    mov [si+SPRITE_MOTION], ax
    mov ax, [di+actor.vx]
    cmp ax, RANDOM_VX
    jne .vx_ready
    call rand16
    test ax, 8000h
    mov ax, 1
    jz .vx_ready
    neg ax
.vx_ready:
    mov [si+SPRITE_VX], ax
    mov ax, [di+actor.vy]
    mov [si+SPRITE_VY], ax
    mov ax, [di+actor.delay]
    mov [si+SPRITE_WAIT], ax
    mov al, [di+actor.phase]
    mov [si+SPRITE_PHASE], al
    mov word [si+SPRITE_STATE], 0
    mov byte [si+SPRITE_COLLIDE], 0
    mov word [si+SPRITE_ANIM], 0
    mov byte [si+SPRITE_FACING], FACE_LEFT
    cmp word [si+SPRITE_VX], 0
    jle .facing_ready
    mov byte [si+SPRITE_FACING], FACE_RIGHT
.facing_ready:
    mov ax, [di+actor.animation]
    mov [si+SPRITE_PENDING], ax
    or ax, ax
    jz .static
    cmp word [si+SPRITE_WAIT], 0
    jne .static
    ; Seed facing from velocity before the first actual motion step.
    mov ax, [si+SPRITE_X]
    sub ax, [si+SPRITE_VX]
    mov dx, [si+SPRITE_Y]
    sub dx, [si+SPRITE_VY]
    call update_animation
    jmp .positioned
.static:
    mov di, [di+actor.bitmap]
    call set_sprite_bitmap_and_cache
.positioned:
    call position_sprite
    ret

; Enter to Y=64, retreat to Y=24, then approach one pixel every three ticks.
; BP is the terrain delta already applied by update_sprites.
move_boss:
    sub [si+SPRITE_Y], bp
    inc word [si+SPRITE_STATE]
    cmp word [si+SPRITE_STATE], 64
    jbe .descend
    cmp word [si+SPRITE_STATE], 104
    jbe .retreat
    cmp word [si+SPRITE_STATE], 107
    jb .fire
    mov word [si+SPRITE_STATE], 104
.descend:
    inc word [si+SPRITE_Y]
    jmp .fire
.retreat:
    dec word [si+SPRITE_Y]
.fire:
    dec byte [mine_timer]
    jnz .done
    mov byte [mine_timer], MINE_INTERVAL
    mov dx, [si+SPRITE_Y]
    add dx, BOSS_HEIGHT
    cmp dx, VSIZE-12
    ja .done
    xor bx, bx
    mov bl, [mine_lane]
    mov ax, [si+SPRITE_X]
    add ax, [mine_offsets+bx]
    push si
    call find_enemy_slot
    jc .full
    add bl, 2
    cmp bl, 6
    jb .store
    xor bl, bl
.store:
    mov [mine_lane], bl
    mov [si+SPRITE_Y], dx
    push di
    mov di, [mine_actor]
    call init_actor
    pop di
.full:
    pop si
.done:
    ret

; SI = live sprite. Motion routines may modify AX/BX/CX/DX and the sprite.
; Scrolling has already been applied. SPRITE_STATE is private scratch space.
move_linear:
    mov ax, [si+SPRITE_VX]
    add [si+SPRITE_X], ax
    mov ax, [si+SPRITE_VY]
    add [si+SPRITE_Y], ax
    ret

; BX points to 40 signed, pre-scaled X steps. VX/VY add linear drift.
apply_cosine_step:
    mov al, [si+SPRITE_PHASE]
    xlat
    cbw
    add [si+SPRITE_X], ax
    inc byte [si+SPRITE_PHASE]
    cmp byte [si+SPRITE_PHASE], 40
    jb move_linear
    mov byte [si+SPRITE_PHASE], 0
    jmp move_linear

; Scale absolute samples before differencing so each cycle closes exactly.
; The last sample repeats the first. Each width costs 40 bytes of steps.
%macro COSINE_STEPS 42
    %assign %%width %1
    %rotate 1
    %rep 40
        db ((%2 * %%width + 50) / 100) - ((%1 * %%width + 50) / 100)
        %rotate 1
    %endrep
%endmacro

%macro COSINE_WIDTH 1
    %if %1 < 1 || %1 > HSIZE
        %error Invalid cosine travel width
    %endif
cosine_%1:
    mov bx, .steps
    jmp apply_cosine_step
.steps:
    COSINE_STEPS %1, 100,99,98,95,90,85,79,73,65,58,50,42,35,27,21,15,10,5,2,1,0,1,2,5,10,15,21,27,35,42,50,58,65,73,79,85,90,95,98,99,100
%endmacro

COSINE_WIDTH 30
COSINE_WIDTH 60
COSINE_WIDTH 100
COSINE_WIDTH 120
COSINE_WIDTH 160

world_y     dw 0
next_event  dw 0
boss_active db 0

BOSS_HITS equ 10
MINE_INTERVAL equ 24
boss_hp db 0
mine_timer db 0
mine_lane db 0
mine_offsets dw 24, 0, 52       ; center, port, starboard on a 64-pixel hull
boss_overlap db 0               ; renderer overlap is not a laser hit
