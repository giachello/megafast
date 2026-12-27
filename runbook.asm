WAVE_KIND_ASTEROID         EQU 0
WAVE_KIND_ALIEN            EQU 1
WAVE_KIND_BOSS             EQU 2
WAVE_KIND_MISSILE          EQU 3
WAVE_KIND_STOP             EQU 4

MOVE_LINEAR                EQU 0
MOVE_COSINE                EQU 1
MOVE_DELAYED               EQU 2
MISSILE_WAIT_FRAMES        EQU 90

WAVE_FOREVER               EQU 255
WAVE_DISABLE_ID            EQU 255

WAVE_DEF_KIND              EQU 0
WAVE_DEF_START             EQU 1
WAVE_DEF_PERIOD            EQU 3
WAVE_DEF_REPEATS           EQU 5
WAVE_DEF_SPAWNS            EQU 6
WAVE_DEF_GAP               EQU 7
WAVE_DEF_EXCLUSIVE         EQU 8
WAVE_DEF_ACTION            EQU 9
WAVE_DEF_ON_COMPLETE_WAVE  EQU 10
WAVE_DEF_ON_COMPLETE_DELAY EQU 11
WAVE_DEF_SIZE              EQU 13

WAVE_RT_ENABLED            EQU 0
WAVE_RT_REPEATS_LEFT       EQU 1
WAVE_RT_PENDING            EQU 2
WAVE_RT_GAP                EQU 3
WAVE_RT_NEXT_START         EQU 4
WAVE_RT_ARMED              EQU 6
WAVE_RT_DELAY_TARGET       EQU 7
WAVE_RT_DELAY_REMAIN       EQU 8
WAVE_RT_SIZE               EQU 10

RUNBOOK_WAVE_COUNT         EQU 7

SPAWN_SLOT_POOLED          EQU 0
SPAWN_SLOT_FIXED           EQU 1

SPAWN_PROFILE_SPRITE_PTR   EQU 0
SPAWN_PROFILE_SLOT_MODE    EQU 2
SPAWN_PROFILE_SLOT_INDEX   EQU 3
SPAWN_PROFILE_X_BASE       EQU 4
SPAWN_PROFILE_X_RANGE      EQU 6
SPAWN_PROFILE_Y_BASE       EQU 8
SPAWN_PROFILE_Y_RANGE      EQU 10
SPAWN_PROFILE_VX           EQU 12
SPAWN_PROFILE_VY           EQU 14
SPAWN_PROFILE_POINTS       EQU 16
SPAWN_PROFILE_MOVE_MODE    EQU 18
SPAWN_PROFILE_SIZE         EQU 19

; kind, start, period, repeats, spawns, gap, exclusive,
; action, on_complete_wave, on_complete_delay
runbook_defs:
    db WAVE_KIND_ASTEROID       ; kind
    dw 0                        ; start clock
    dw 40                       ; period
    db WAVE_FOREVER             ; repeats
    db 1                        ; only one asteroid per wave
    db 0                        ; no gap
    db 0                        ; not exclusive
    db 0                        ; action
    db WAVE_DISABLE_ID          ; on_complete_wave
    dw 0                        ; on_complete_delay

    db WAVE_KIND_ALIEN
    dw 640                      ; start clock
    dw 640                      ; period
    db 4                        ; repeat 4 times
    db 8                        ; spawn 8 aliens per wave  
    db 10                       ; gap between spawns
    db 0                        ; not exclusive
    db 0                        ; action
    db WAVE_DISABLE_ID          ; no chained wave
    dw 0

    db WAVE_KIND_STOP
    dw 2700                     ; just before boss start
    dw 0
    db 1
    db 1
    db 0
    db 1                        ; run as exclusive action
    db 0
    db WAVE_DISABLE_ID
    dw 0

    db WAVE_KIND_BOSS
    dw 2760
    dw 0
    db 1
    db 1
    db 0
    db 1
    db 0
    db WAVE_DISABLE_ID
    dw 0

    db WAVE_KIND_MISSILE
    dw 502, 0                   ; start, period
    db 1, 1, 0, 0, 0            ; one spawn, no gap, nonexclusive
    db WAVE_DISABLE_ID
    dw 0

    db WAVE_KIND_MISSILE
    dw 532, 0                   ; start, period
    db 1, 1, 0, 0, 0            ; one spawn, no gap, nonexclusive
    db WAVE_DISABLE_ID
    dw 0

    db WAVE_KIND_MISSILE
    dw 554, 0                   ; start, period
    db 1, 1, 0, 0, 0            ; one spawn, no gap, nonexclusive
    db WAVE_DISABLE_ID
    dw 0

; ------------------------------ Spawn profile per kind:
; Linear velocities are signed pixels per frame relative to the terrain.
; x/y are fixed when range=0, otherwise base + random(0..range).
spawn_profiles:
    ; asteroid
    dw asteroid                         ; sprite pointer
    db SPAWN_SLOT_POOLED                ; slot mode (pooled or fixed)
    db 0                                ; slot index (unused for pooled)
    dw HUD_WIDTH+MOUNTAIN_MAX_HEIGHT      ; x base (past the HUD)
    dw HSIZE-HUD_WIDTH-MOUNTAIN_MAX_HEIGHT*2                ; x range (spread across width)
    dw 0                                ; y base (top of screen)
    dw 0                                ; y range
    dw 0                                ; vx
    dw 1                                ; vy (falls faster than terrain)
    dw 10                               ; points
    db MOVE_LINEAR                      ; move mode

    ; alien
    dw alien_ship
    db SPAWN_SLOT_POOLED
    db 0
    dw HUD_WIDTH+MOUNTAIN_MAX_HEIGHT      ; x base (cosine table sets X)
    dw HSIZE-HUD_WIDTH-MOUNTAIN_MAX_HEIGHT*2               ; x range (initial X randomized; cosine overrides each frame)
    dw 0                                ; y base (top of screen)
    dw 0                                ; y range
    dw 0                                ; vx
    dw 2                                ; vy (cosine phase index start)
    dw 100
    db MOVE_COSINE                      ; move mode (cosine X oscillation + constant downward Y)

    ; boss
    dw boss_ship
    db SPAWN_SLOT_FIXED
    db BOSS_SLOT_INDEX
    dw 144                              ; x base (center: 320/2 - 32)
    dw 0
    dw 0                                ; y base (top of screen)
    dw 0
    dw 0                                ; vx
    dw 0                                ; vy (rides the terrain)
    dw 1000
    db MOVE_LINEAR

    ; right-facing missile
    dw missile_right
    db SPAWN_SLOT_POOLED, 0
    dw 48, 0                           ; fixed X
    dw 0, 0                             ; fixed Y
    dw 2, 0                             ; vx, vy
    dw 0                                ; points
    db MOVE_DELAYED

; ------------------------------ Runbook runtime
runbook_clock        dw 0
runbook_exclusive_owner db WAVE_DISABLE_ID
runbook_rt           times RUNBOOK_WAVE_COUNT*WAVE_RT_SIZE db 0
boss_active          db 0
