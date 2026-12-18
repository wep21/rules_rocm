// System V AMD64. Each slot is a struct binding from loader.c.
// Once resolved, the hot path is a single indirect tail jump.
.macro export_api name, fallback
    .pushsection .rodata
.Lname\@:
    .asciz "\name"
    .popsection
    .pushsection .data
    .balign 8
.Lslot\@:
    .quad .Lfirst\@, .Lname\@, \fallback
    .popsection

    .text
    .p2align 4
    .globl \name
    .type \name, @function
\name:
    jmp *.Lslot\@(%rip)
.Lfirst\@:
    lea .Lslot\@(%rip), %r11
    jmp .Lresolve
    .size \name, .-\name
.endm

// Preserve argument registers and %al across the call to the resolver.
// The seven pushes align the stack for the call. Stack arguments stay put.
.text
.Lresolve:
    push %rax
    push %rdi
    push %rsi
    push %rdx
    push %rcx
    push %r8
    push %r9
    sub $128, %rsp
.irp n,0,1,2,3,4,5,6,7
    movaps %xmm\n, 16*\n(%rsp)
.endr
    mov %r11, %rdi
    call resolve_api
    mov %rax, %r11
.irp n,0,1,2,3,4,5,6,7
    movaps 16*\n(%rsp), %xmm\n
.endr
    add $128, %rsp
    pop %r9
    pop %r8
    pop %rcx
    pop %rdx
    pop %rsi
    pop %rdi
    pop %rax
    jmp *%r11

.Lskip_registration:
    xor %eax, %eax
    ret

.section .note.GNU-stack,"",@progbits
