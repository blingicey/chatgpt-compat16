// arm64. The caller supplies its object in xN. Retain returns it in x0.
// Preserve other argument/result registers on older runtimes. x16 and x17
// are the two linker scratch registers. Do not use the platform's x18.
    .text
    .p2align 2
    .irp n,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,19,20,21,22,23,24,25,26,27,28
    .globl _swift_retain_x\n
_swift_retain_x\n:
    adrp x16, _cc_arc16_retain@PAGE
    add x16, x16, _cc_arc16_retain@PAGEOFF
    ldr x16, [x16, #(8 * \n)]
    cbnz x16, Lnative
    mov x16, x\n
    b Lretain

    .globl _swift_release_x\n
_swift_release_x\n:
    adrp x16, _cc_arc16_release@PAGE
    add x16, x16, _cc_arc16_release@PAGEOFF
    ldr x16, [x16, #(8 * \n)]
    cbnz x16, Lnative
    mov x16, x\n
    b Lrelease
    .endr

// Tail forwarding leaves the Darwin arm64 variadic arguments on the
// caller's stack. On old libc++ the contract is still noreturn.
    .globl __ZNSt3__122__libcpp_verbose_abortEPKcz
__ZNSt3__122__libcpp_verbose_abortEPKcz:
    adrp x16, _cc_arc16_abort@PAGE
    ldr x16, [x16, _cc_arc16_abort@PAGEOFF]
    cbnz x16, Lnative
    b _cc16_libcpp_abort

Lnative:
    br x16
Lretain:
    mov x0, x16
    adrp x17, _swift_retain@GOTPAGE
    ldr x17, [x17, _swift_retain@GOTPAGEOFF]
    b _cc_arc16_saved_call
Lrelease:
    adrp x17, _swift_release@GOTPAGE
    ldr x17, [x17, _swift_release@GOTPAGEOFF]
// x19-x28 are callee-saved in both calls. Save x0-x15, every SIMD
// register (including the high halves of v8-v15), NZCV and fp/lr.
    .private_extern _cc_arc16_saved_call
_cc_arc16_saved_call:
    .cfi_startproc
    stp x29, x30, [sp, #-16]!
    mov x29, sp
    .cfi_def_cfa w29, 16
    .cfi_offset w29, -16
    .cfi_offset w30, -8
    sub sp, sp, #656
    stp x0, x1, [sp, #0]
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    stp x6, x7, [sp, #48]
    stp x8, x9, [sp, #64]
    stp x10, x11, [sp, #80]
    stp x12, x13, [sp, #96]
    stp x14, x15, [sp, #112]
    mrs x9, nzcv
    str x9, [sp, #128]
    stp q0, q1, [sp, #144]
    stp q2, q3, [sp, #176]
    stp q4, q5, [sp, #208]
    stp q6, q7, [sp, #240]
    stp q8, q9, [sp, #272]
    stp q10, q11, [sp, #304]
    stp q12, q13, [sp, #336]
    stp q14, q15, [sp, #368]
    stp q16, q17, [sp, #400]
    stp q18, q19, [sp, #432]
    stp q20, q21, [sp, #464]
    stp q22, q23, [sp, #496]
    stp q24, q25, [sp, #528]
    stp q26, q27, [sp, #560]
    stp q28, q29, [sp, #592]
    stp q30, q31, [sp, #624]
    mov x0, x16
    blr x17
    ldp q0, q1, [sp, #144]
    ldp q2, q3, [sp, #176]
    ldp q4, q5, [sp, #208]
    ldp q6, q7, [sp, #240]
    ldp q8, q9, [sp, #272]
    ldp q10, q11, [sp, #304]
    ldp q12, q13, [sp, #336]
    ldp q14, q15, [sp, #368]
    ldp q16, q17, [sp, #400]
    ldp q18, q19, [sp, #432]
    ldp q20, q21, [sp, #464]
    ldp q22, q23, [sp, #496]
    ldp q24, q25, [sp, #528]
    ldp q26, q27, [sp, #560]
    ldp q28, q29, [sp, #592]
    ldp q30, q31, [sp, #624]
    ldr x9, [sp, #128]
    msr nzcv, x9
    ldp x0, x1, [sp, #0]
    ldp x2, x3, [sp, #16]
    ldp x4, x5, [sp, #32]
    ldp x6, x7, [sp, #48]
    ldp x8, x9, [sp, #64]
    ldp x10, x11, [sp, #80]
    ldp x12, x13, [sp, #96]
    ldp x14, x15, [sp, #112]
    add sp, sp, #656
    ldp x29, x30, [sp], #16
    ret
    .cfi_endproc

// Critical: dyld writes the absolute symbol value directly into the
// second word of each static Swift array header. Never use &constant.
    .globl __swiftImmortalRefCount
    .set __swiftImmortalRefCount, 0x80000004ffffffff
