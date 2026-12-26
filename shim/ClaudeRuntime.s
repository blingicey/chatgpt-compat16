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

    .text
    .p2align 2
// The GRDB executor's replacement enqueue witness still calls this weak
// conversion on 16. Job and ExecutorJob both hold exactly one Builtin.Job.
    .globl "_$ss3JobVyABs08ExecutorA0VncfC"
"_$ss3JobVyABs08ExecutorA0VncfC":
    ret

// Newer SDK clients store a priority-escalation closure separately from
// the OS check. There is no per-task escalation on 16. Both methods have
// borrowed inputs and a Void result; preserve the original priority.
    .globl "_$sScT16escalatePriority2toyScP_tF"
"_$sScT16escalatePriority2toyScP_tF":
    ret
    .globl "_$sSct16escalatePriority2toyScP_tF"
"_$sSct16escalatePriority2toyScP_tF":
    ret
