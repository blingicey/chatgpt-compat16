// Assembly helpers of the safety net (see SafetyNet.m).
    .text
    .p2align 2

// IMP of every method of the sink object that stands in for an unimplemented selector.
// Integer / pointer results are 0 (x0, x1), floating point and vector results are 0 (v0-v3, which
// covers float, double and homogeneous aggregates such as CGPoint / CGSize / CGRect / UIEdgeInsets).
// x8 (address of the result buffer of a large struct return) is deliberately not used: for any other
// call it is a scratch register holding garbage, and the size of the buffer is unknown here.
    .globl _gptc_zero_imp
    .private_extern _gptc_zero_imp
_gptc_zero_imp:
    mov x0, #0
    mov x1, #0
    movi v0.16b, #0
    movi v1.16b, #0
    movi v2.16b, #0
    movi v3.16b, #0
    ret

// uintptr_t gptc_strip_pac(uintptr_t address)
// Removes a pointer-authentication signature from a return address read off the stack: frames of
// arm64e system code (A12 and later) sign their saved link register even inside an arm64 process.
// xpaclri lives in the hint space, so it is a no-op on CPUs without pointer authentication.
    .globl _gptc_strip_pac
    .private_extern _gptc_strip_pac
_gptc_strip_pac:
    mov x9, x30
    mov x30, x0
    hint #7                 // xpaclri
    mov x0, x30
    mov x30, x9
    ret
