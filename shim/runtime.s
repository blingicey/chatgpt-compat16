// Swift runtime entry points added in iOS 17 (Swift 5.9). On arm64 (non-e) the "2" variants
// take exactly the same arguments as the iOS 16 originals for non-pack generics, so tail-branch.
    .text
    .p2align 2

    .globl _swift_getTypeByMangledNameInContext2
_swift_getTypeByMangledNameInContext2:
    b _swift_getTypeByMangledNameInContext

    .globl _swift_getTypeByMangledNameInContextInMetadataState2
_swift_getTypeByMangledNameInContextInMetadataState2:
    b _swift_getTypeByMangledNameInContextInMetadataState

    .globl _swift_getOpaqueTypeMetadata2
_swift_getOpaqueTypeMetadata2:
    b _swift_getOpaqueTypeMetadata

    .globl _swift_getOpaqueTypeConformance2
_swift_getOpaqueTypeConformance2:
    b _swift_getOpaqueTypeConformance

    .globl _swift_conformsToProtocol2
_swift_conformsToProtocol2:
    b _swift_conformsToProtocol

// UnownedJob.init(_: consuming ExecutorJob): both are a single Builtin.Job pointer -> identity.
    .globl "_$sScJyScJs11ExecutorJobVncfC"
"_$sScJyScJs11ExecutorJobVncfC":
    ret
