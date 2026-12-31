ANIMATION missile_thrust, LOOP, LEFT_RIGHT
    FRAME 2, thrust_left_1, thrust_right_1
    FRAME 2, thrust_left_2, thrust_right_2
    FRAME 1, thrust_left_3, thrust_right_3
    FRAME 2, thrust_left_2, thrust_right_2
END_ANIMATION

ANIMATION asteroid_rotate, LOOP, SINGLE
    FRAME 3, asteroid
    FRAME 3, asteroid_90
    FRAME 3, asteroid_180
    FRAME 3, asteroid_270
END_ANIMATION

ANIMATION alien_bank, HOLD, LEFT_RIGHT
    FRAME 1, alien_left, alien_right
END_ANIMATION

ANIMATION explosion, ONCE, SINGLE
    FRAME 1, explode_1
    FRAME 1, explode_2
    FRAME 1, explode_3
    FRAME 1, explode_4
END_ANIMATION

ANIMATION mine_spin, LOOP, SINGLE
    FRAME 2, mine_0
    FRAME 2, mine_1
    FRAME 2, mine_2
    FRAME 2, mine_3
END_ANIMATION
