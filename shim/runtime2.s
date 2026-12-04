// More Swift runtime entry points newer than iOS 16 (Swift 6.x).
    .text
    .p2align 2

// UnownedJob.init(_: consuming Job) — single Builtin.Job pointer -> identity.
    .globl "_$sScJyScJs3JobVncfC"
"_$sScJyScJs3JobVncfC":
    ret

// swift_willThrowTypedImpl(error, errorType, errorConf): debugger hook only.
    .globl _swift_willThrowTypedImpl
_swift_willThrowTypedImpl:
    ret

// swift_getExtendedFunctionTypeMetadata(flags, diffKind, params, paramFlags, result, globalActor,
//                                       extFlags, thrownError)
// -> swift_getFunctionTypeMetadataGlobalActor(flags & ~HasExtendedFlags, diffKind, params, paramFlags,
//                                             result, globalActor)   (typed-throws / isolation info dropped)
    .globl _swift_getExtendedFunctionTypeMetadata
_swift_getExtendedFunctionTypeMetadata:
    and x0, x0, #0xffffffff7fffffff
    b _swift_getFunctionTypeMetadataGlobalActor


// dispatch thunk of AsyncIteratorProtocol.next(isolation:) — witness_method CC:
//   x0 indirect result, x1/x2 actor, x3 typed-error buffer, x4 Self, x5 wtable, x20 self, x22 ctx
// -> cc_next_isolation_impl (thin CC: x3 Self, x4 wtable, x5 error buffer).
    .text
    .p2align 2
    .globl "_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj"
"_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj":
    mov x9, x3
    mov x3, x4
    mov x4, x5
    mov x5, x9
    b _cc_next_isolation_impl

    .section __TEXT,__const
    .p2align 2
    .globl "_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTjTu"
"_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTjTu":
    .long "_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTj" - "_$sScI4next9isolation7ElementQzSgScA_pSgYi_tYa7FailureQzYKFTjTu"
    .long 0x200
