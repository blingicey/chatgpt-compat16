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

// Our stand-ins for the iOS 18 AsyncSequence/AsyncIteratorProtocol `Failure` descriptors (identity only:
// swift_getAssociated*Witness in mangled.c recognise them and answer `any Error` / Error self-conformance).
    .section __TEXT,__const
    .p2align 3
    .globl "_$s7FailureScITl"
"_$s7FailureScITl": .quad 0
    .globl "_$s7FailureSciTl"
"_$s7FailureSciTl": .quad 0
    .globl "_$sScI7FailureScI_s5ErrorTn"
"_$sScI7FailureScI_s5ErrorTn": .quad 0
    .globl "_$sSci7FailureSci_s5ErrorTn"
"_$sSci7FailureSci_s5ErrorTn": .quad 0
