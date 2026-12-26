
; -----------------------------
; Loop 2000 times, roughly 7ms on a 4.77 MHz 8086 CPU
short_delay:
    mov cx, 2000
.delay:
    loop .delay
    ret

; Append DS:SI to DS:DI. The destination must have space for both strings.
; Returns the destination in DI; clobbers CL.
strcat:
    push di
.find_end:
    cmp byte [di], 0
    je .copy
    inc di
    jmp .find_end
.copy:
    mov cl, [si]
    mov [di], cl
    inc si
    inc di
    or cl, cl
    jnz .copy
    pop di
    ret

; Convert AX to four uppercase hexadecimal ASCII digits, most significant first.
; Returns the four ASCII digits in AX:DX.
hex16_to_string:
    push bx
    push cx
    mov bx, ax
    mov cl, 4
    mov al, bh
    shr al, cl
    call .hex_digit
    mov dl, al
    mov al, bh
    and al, 0Fh
    call .hex_digit
    mov dh, al
    mov al, bl
    shr al, cl
    call .hex_digit
    mov ch, al
    mov al, bl
    and al, 0Fh
    call .hex_digit
    mov ah, dh
    mov dh, al
    mov al, dl
    mov dl, ch
    pop cx
    pop bx
    ret

.hex_digit:
    add al, '0'
    cmp al, '9'
    jbe .done
    add al, 7
.done:
    ret

; -----------------------------
; Print AX as four hex digits
print_hex16_bios:
    push ax
    mov al, ah
    call print_hex8_bios
    pop ax
    call print_hex8_bios
    ret

; -----------------------------
; Print AL as two hex digits
print_hex8_bios:
    push ax
    mov cl, 4
    shr al, cl
    call print_hex_nibble_bios
    pop ax
    and al, 0Fh
    call print_hex_nibble_bios
    ret

print_hex_nibble_bios:
    push bx
    and al, 0Fh
    add al, '0'
    cmp al, '9'
    jbe .out
    add al, 7       ; skip to 'A' for hex digits A-F
.out:
    mov ah, 0Eh     ; print character in AL
    mov bh, 0       ; page number for text mode
    mov bl, 7       ; color
    int 10h
    pop bx
    ret

; Print AX as four hex digits through DOS standard output.
print_hex16_dos:
    push ax
    mov al, ah
    call print_hex8_dos
    pop ax
    call print_hex8_dos
    ret

; Print AL as two hex digits through DOS standard output.
print_hex8_dos:
    push ax
    mov cl, 4
    shr al, cl
    call print_hex_nibble_dos
    pop ax
    and al, 0Fh
    call print_hex_nibble_dos
    ret

print_hex_nibble_dos:
    push dx
    and al, 0Fh
    add al, '0'
    cmp al, '9'
    jbe .out
    add al, 7
.out:
    mov dl, al
    mov ah, 02h
    int 21h
    pop dx
    ret

; -----------------------------
; Set cursor position (text mode)
; DH = row, DL = column, BH = page
set_cursor_pos_bios:
    mov ah, 02h
    int 10h
    ret

; -----------------------------



; -----------------------------
; 16-bit LCG random
; seed = seed*25173 + 13849
rand16:
    mov ax, [seed]
    mov bx, 25173
    mul bx             ; DX:AX = AX * 25173
    add ax, 13849
    mov [seed], ax
    ret
