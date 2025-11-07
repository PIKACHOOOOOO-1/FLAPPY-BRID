org 100h

; ======================================================
; FLAPPY BIRD (TEXT MODE, 16-BIT DOS .COM)
; Works in DOSBox 0.74-3 + NASM 2.15+
; ======================================================

; ----------------------------
; CONSTANTS
; ----------------------------
SCREEN_W      equ 80
SCREEN_H      equ 25
GROUND_H      equ 2
SKY_H         equ (SCREEN_H - GROUND_H)
BIRD_X        equ 10
BIRD_Y0       equ 800        ; 8.00 rows (×100)

; --- physics (×100 scaling) ---
GRAVITY_FP      equ 10        ; +0.32 rows/frame²
FLAP_IMPULSE_FP equ -80       ; -1.75 rows/frame
MAX_FALL_FP     equ 30        ; limit fall speed (~1.8 rows/frame)

PIPE_GAP        equ 8         ; pipe vertical gap size
PIPE_SPEED      equ 1         ; columns/frame

FRAME_DELAY     equ 10

; ----------------------------
; DATA
; ----------------------------
section .data

bird_y_fp    dw BIRD_Y0
bird_vel_fp  dw 0
game_state   db 0
score        db 0

title_msg     db 'FLAPPY BIRD TEXT MODE',0
start_msg     db 'PRESS SPACE TO START',0
gameover_msg  db 'GAME OVER! PRESS SPACE',0
score_label   db 'SCORE:',0

pipe_x       dw 80           ; single pipe X position
pipe_y       db 8            ; pipe gap top Y
pipe_active  db 1            ; is pipe currently active

rand_seed    dw 12345        ; simple random seed

; ----------------------------
; CODE
; ----------------------------
section .text

start:
    call init_video
    call clear_screen
    mov byte [game_state],0
    jmp main_loop

init_video:
    mov ax,0003h
    int 10h
    ret

; ----------------------------
; SIMPLE RANDOM NUMBER GENERATOR
; Returns random number 0-7 in AL
; ----------------------------
get_random:
    push dx
    mov ax,[rand_seed]
    mov dx,8405h
    mul dx
    inc ax
    mov [rand_seed],ax
    and ax,7
    pop dx
    ret

; ----------------------------
; MAIN LOOP
; ----------------------------
main_loop:
    cmp byte [game_state],0
    je title_screen
    cmp byte [game_state],1
    je game_play
    cmp byte [game_state],2
    je game_over
    jmp main_loop

; ----------------------------
; TITLE SCREEN
; ----------------------------
title_screen:
    call clear_screen
    mov si,title_msg
    mov bx,28
    mov dx,8
    call draw_text
    mov si,start_msg
    mov bx,26
    mov dx,12
    call draw_text
.waitkey:
    call read_key
    cmp al,' '
    jne .waitkey
    mov byte [game_state],1
    mov word [bird_y_fp],BIRD_Y0
    mov word [bird_vel_fp],0
    mov byte [score],0
    mov word [pipe_x],80
    mov byte [pipe_y],8
    mov byte [pipe_active],1
    jmp main_loop

; ----------------------------
; GAME LOOP
; ----------------------------
game_play:
.loop:
    call read_key
    cmp al,' '
    jne .no_flap
    mov ax,FLAP_IMPULSE_FP
    mov [bird_vel_fp],ax
.no_flap:

    call update_bird
    call update_pipe
    call check_collision
    call render_frame
    call delay_frame

    cmp byte [game_state],2
    je main_loop
    jmp .loop

; ----------------------------
; GAME OVER SCREEN
; ----------------------------
game_over:
    call render_frame
    mov si,gameover_msg
    mov bx,18
    mov dx,12
    call draw_text
.wait_restart:
    call read_key
    cmp al,' '
    jne .wait_restart
    mov byte [game_state],1
    mov word [bird_y_fp],BIRD_Y0
    mov word [bird_vel_fp],0
    mov byte [score],0
    mov word [pipe_x],80
    mov byte [pipe_y],8
    mov byte [pipe_active],1
    jmp main_loop

; ----------------------------
; INPUT
; ----------------------------
read_key:
    mov ah,1
    int 16h
    jz .no
    mov ah,0
    int 16h
    ret
.no:
    xor al,al
    ret

; ----------------------------
; PHYSICS UPDATE (fixed-point)
; ----------------------------
update_bird:
    push ax
    push bx
    push dx

    mov ax,[bird_vel_fp]
    add ax,GRAVITY_FP
    cmp ax,MAX_FALL_FP
    jle .ok
    mov ax,MAX_FALL_FP
.ok:
    mov [bird_vel_fp],ax

    mov bx,[bird_y_fp]
    add bx,ax

    cmp bx,SKY_H*100
    jle .chk_top
    mov bx,SKY_H*100
    mov byte [game_state],2
.chk_top:
    cmp bx,0
    jge .store
    xor bx,bx
.store:
    mov [bird_y_fp],bx

    pop dx
    pop bx
    pop ax
    ret

; ----------------------------
; PIPE UPDATE - NEW LOGIC
; ----------------------------
update_pipe:
    push ax
    push bx
    
    ; Check if pipe is active
    cmp byte [pipe_active],0
    je .spawn_new
    
    ; Move pipe left
    mov ax,[pipe_x]
    sub ax,PIPE_SPEED
    
    ; Check if pipe went off screen (left edge)
    cmp ax,-2
    jl .pipe_scored
    
    ; Store new position
    mov [pipe_x],ax
    jmp .done
    
.pipe_scored:
    ; Pipe successfully passed, increase score
    inc byte [score]
    mov byte [pipe_active],0
    jmp .done
    
.spawn_new:
    ; Spawn new pipe from right side
    mov word [pipe_x],SCREEN_W
    
    ; Random gap position
    call get_random
    add al,5          ; random 5-12
    mov [pipe_y],al
    
    mov byte [pipe_active],1
    
.done:
    pop bx
    pop ax
    ret

; ----------------------------
; COLLISION DETECTION
; ----------------------------
check_collision:
    push ax
    push bx
    push cx
    push dx
    
    ; Only check if pipe is active
    cmp byte [pipe_active],0
    je .done
    
    ; Get bird Y position (integer)
    mov ax,[bird_y_fp]
    mov bx,100
    cwd
    idiv bx
    mov dx,ax         ; DX = bird Y
    
    ; Check ground collision
    cmp dx,SKY_H
    jge .hit
    
    ; Check pipe collision
    mov bx,[pipe_x]   ; BX = pipe X
    
    ; Is bird at pipe X position? (check if within pipe width)
    cmp bx,BIRD_X+2
    jg .done
    cmp bx,BIRD_X-2
    jl .done
    
    ; Bird is at pipe X, check Y collision
    xor ax,ax
    mov al,[pipe_y]   ; AX = gap top
    cmp dx,ax
    jl .hit           ; Bird above gap
    
    add ax,PIPE_GAP
    cmp dx,ax
    jge .hit          ; Bird below gap
    
    jmp .done
    
.hit:
    mov byte [game_state],2
    
.done:
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ----------------------------
; RENDER
; ----------------------------
render_frame:
    call clear_screen
    call draw_ground
    call draw_bird
    call draw_pipe
    call draw_score
    ret

clear_screen:
    mov ax,0B800h
    mov es,ax
    xor di,di
    mov ah,1Fh
    mov al,' '
    mov cx,SCREEN_W*SCREEN_H
.rep:
    stosw
    loop .rep
    ret

draw_ground:
    mov ax,0B800h
    mov es,ax
    mov ax,SCREEN_H
    sub ax,GROUND_H
    mov bx,SCREEN_W
    mul bx
    shl ax,1
    mov di,ax
    mov ah,6Eh
    mov al,'_'
    mov cx,SCREEN_W*GROUND_H
    rep stosw
    ret

draw_bird:
    mov ax,0B800h
    mov es,ax
    mov ax,[bird_y_fp]
    mov bx,100
    cwd
    idiv bx
    mov bx,SCREEN_W
    mul bx
    add ax,BIRD_X
    shl ax,1
    mov di,ax
    mov ah,0Eh
    mov al,'O'
    mov [es:di],ax
    ret

draw_score:
    mov si,score_label
    mov bx,2
    mov dx,0
    call draw_text
    
    mov al,[score]
    xor ah,ah
    mov bl,10
    div bl
    
    ; Draw tens digit
    mov bh,ah
    add al,'0'
    mov ah,0Fh
    mov cx,0B800h
    mov es,cx
    mov di,(0*SCREEN_W+9)*2
    mov [es:di],ax
    
    ; Draw ones digit
    mov al,bh
    add al,'0'
    mov ah,0Fh
    add di,2
    mov [es:di],ax
    ret

draw_pipe:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push bp
    
    ; Only draw if pipe is active
    cmp byte [pipe_active],0
    je .done
    
    mov ax,0B800h
    mov es,ax
    
    mov bx,[pipe_x]   ; pipe X position
    xor dx,dx
    mov dl,[pipe_y]   ; pipe gap top
    mov bp,0
    
.row_loop:
    cmp bp,SKY_H
    jge .done
    cmp bp,dx
    jl .draw_it       ; above gap (draw top)
    mov ax,dx
    add ax,PIPE_GAP
    cmp bp,ax
    jl .skip          ; inside gap (skip drawing)
    
.draw_it:
    push dx
    mov ax,bp
    mov dx,SCREEN_W
    mul dx
    add ax,bx
    shl ax,1
    mov di,ax
    mov ah,0Ah
    mov al,'|'
    mov [es:di],ax
    pop dx
    
.skip:
    inc bp
    jmp .row_loop
    
.done:
    pop bp
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

draw_text:
    mov ax,0B800h
    mov es,ax
    mov ax,dx
    mov cx,SCREEN_W
    mul cx
    add ax,bx
    shl ax,1
    mov di,ax
.next:
    lodsb
    or al,al
    jz .done
    mov ah,0Fh
    mov [es:di],ax
    add di,2
    jmp .next
.done:
    ret

delay_frame:
    mov cx,0FFFFh
.d1: loop .d1
    ret