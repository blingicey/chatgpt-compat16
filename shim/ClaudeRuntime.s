    .text
    .p2align 2

// swift_job_run(job, genericExecutor) on the calling thread. iOS 16
// has no separate task-executor preference to propagate.
    .globl _swift_job_run_on_task_executor
_swift_job_run_on_task_executor:
    mov x1, #0
    mov x2, #0
    b _swift_job_run

// AtomicLazyReference is a single pointer under a static exclusive
// access. Its Swift self is an address in x20; replace the unused type
// metadata argument with that address. Returned values are +1.
    .globl "_$s15Synchronization19AtomicLazyReferenceV4loadxSgyF"
"_$s15Synchronization19AtomicLazyReferenceV4loadxSgyF":
    mov x0, x20
    b _cc_atomic_ref_load
    .globl "_$s15Synchronization19AtomicLazyReferenceV10storeIfNilyxxnF"
"_$s15Synchronization19AtomicLazyReferenceV10storeIfNilyxxnF":
    mov x1, x20
    b _cc_atomic_ref_store

// Never : Decodable. This is a standalone static witness table as in
// G_Never.s. Do not register another retroactive conformance globally.
    .section __DATA,__const
    .p2align 3
Ldecodable_proto:
    .quad "_$sSeMp"
Lnever_decodable_type:
    .quad "_$ss5NeverOMn"
Lnever_decodable_mc:
    .long Ldecodable_proto - . + 1
    .long Lnever_decodable_type - .
    .long Lnever_decodable_wp - .
    .long 8
    .p2align 3
    .globl "_$ss5NeverOSesWP"
"_$ss5NeverOSesWP":
Lnever_decodable_wp:
    .quad Lnever_decodable_mc
    .quad _cc_never_decode
