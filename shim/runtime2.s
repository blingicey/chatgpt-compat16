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

