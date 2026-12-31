; Shared timeline. Header = frame stride, end action. Each record is
; duration followed by one, two or eight bitmap words. Zero ends it.
%define SINGLE 1
%define LEFT_RIGHT 2
%define EIGHT_WAY 8
%define ANIM_LOOP 0
%define ANIM_ONCE 1
%define ANIM_HOLD 2

%macro ANIMATION 3
    %assign anim_columns %3
    %assign anim_count 0
    %if anim_columns != 1 && anim_columns != 2 && anim_columns != 8
        %error Expected SINGLE, LEFT_RIGHT or EIGHT_WAY
    %endif
%1:
    db 1+2*anim_columns, ANIM_%2
%endmacro

%macro FRAME 2-9
    %if %0 != 1+anim_columns || %1 < 1 || %1 > 255
        %error Invalid frame duration or bitmap count
    %endif
    db %1
    %rep anim_columns
        %rotate 1
        dw %1
    %endrep
    %assign anim_count anim_count+1
%endmacro

%macro END_ANIMATION 0
    %if anim_count = 0
        %error Empty animation
    %endif
    db 0
    %undef anim_columns
    %undef anim_count
%endmacro

; SI = sprite. AX = requested sequence. Motion routines can request a new
; sequence without restarting the current one. Consumed after motion.
request_animation:
    cmp ax, [si+SPRITE_ANIM]
    je .done
    mov [si+SPRITE_PENDING], ax
.done:
    ret

; AX = nonzero sequence. Display its first frame for the full duration.
start_animation:
    mov [si+SPRITE_ANIM], ax
    mov word [si+SPRITE_PENDING], 0
    mov bx, ax
    lea di, [bx+2]
    jmp load_animation_frame

; Carry signals ONCE completion exactly once. HOLD keeps the last frame
; addressable so a banking sprite can still change direction.
tick_animation:
    mov bx, [si+SPRITE_ANIM]
    or bx, bx
    jz .done
    cmp byte [si+SPRITE_TIMER], 0
    je .done
    dec byte [si+SPRITE_TIMER]
    jnz .done
    mov di, [si+SPRITE_FRAME]
    xor ah, ah
    mov al, [bx]
    add di, ax
    cmp byte [di], 0
    jne load_animation_frame
    cmp byte [bx+1], ANIM_LOOP
    je .loop
    cmp byte [bx+1], ANIM_ONCE
    jne .done
    mov word [si+SPRITE_ANIM], 0
    stc
    ret
.loop:
    lea di, [bx+2]
    jmp load_animation_frame
.done:
    clc
    ret

load_animation_frame:
    mov [si+SPRITE_FRAME], di
    mov al, [di]
    mov [si+SPRITE_TIMER], al
select_variant:
    cmp byte [bx], 3
    je .first
    xor ah, ah
    mov al, [si+SPRITE_FACING]
    and al, 7
    cmp byte [bx], 5
    jne .index
    and al, 1
.index:
    shl ax, 1
    add di, ax
.first:
    mov di, [di+1]
    cmp di, [si+SPRITE_PTR]
    je .done
    call set_sprite_bitmap_and_cache
.done:
    clc
    ret

; AL = direction, optionally ORed with FACE_FIXED. Preserve DI so custom
; motion routines can call this directly, even while a frame is held.
set_facing:
    cmp al, [si+SPRITE_FACING]
    je .done
    mov [si+SPRITE_FACING], al
    mov bx, [si+SPRITE_ANIM]
    or bx, bx
    jz .done
    push di
    mov di, [si+SPRITE_FRAME]
    call select_variant
    pop di
.done:
    ret

; AX, DX = previous coordinates after scrolling. Select by actual motion,
; including cosine steps. Zero movement preserves the previous direction.
update_animation:
    mov bx, [si+SPRITE_PENDING]
    or bx, bx
    jnz .sequence
    mov bx, [si+SPRITE_ANIM]
    or bx, bx
    jz .done
.sequence:
    cmp byte [bx], 3
    je .advance
    test byte [si+SPRITE_FACING], FACE_FIXED
    jnz .advance
    cmp byte [bx], 5
    je .horizontal
    cmp [si+SPRITE_Y], dx
    je .horizontal
    mov cl, FACE_UP
    jl .vertical
    mov cl, FACE_DOWN
.vertical:
    cmp [si+SPRITE_X], ax
    je .straight
    mov al, FACE_UP_LEFT
    jl .diagonal
    inc al
.diagonal:
    cmp cl, FACE_DOWN
    jne .select
    add al, 2
    jmp .select
.straight:
    mov al, cl
    jmp .select
.horizontal:
    cmp [si+SPRITE_X], ax
    je .advance
    mov al, FACE_LEFT
    jl .select
    inc al
.select:
    call set_facing
.advance:
    mov ax, [si+SPRITE_PENDING]
    or ax, ax
    jnz start_animation
    jmp tick_animation
.done:
    ret
