// Never : Encodable. The client imports WP only. Use the actual Swift
// Never descriptor (no second type). Encodable has one requirement.
// Never has no values. An empty switch in Swift would emit a trap here.
    .text
    .p2align 2
Lnever_encode:
    mov x21, #0
    ret
    .section __DATA,__const
    .p2align 3
Lencodable_proto:
    .quad "_$sSEMp"
Lnever_type:
    .quad "_$ss5NeverOMn"
Lnever_mc:
    .long Lencodable_proto - . + 1
    .long Lnever_type - .
    .long Lnever_wp - .
    .long 8
    .p2align 3
    .globl "_$ss5NeverOSEsWP"
"_$ss5NeverOSEsWP":
Lnever_wp:
    .quad Lnever_mc
    .quad Lnever_encode
