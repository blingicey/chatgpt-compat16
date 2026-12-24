// Non-generic static Swift conformance. Indirect protocol reference (+1)
// and indirect type descriptor (TypeReferenceKind 1, shifted left 3).
// The app references Mc directly. Do not register a global retroactive
// conformance for other images.
    .section __DATA,__data
    .p2align 3
Lborder_proto:
    .quad "_$s7SwiftUI5ShapeMp"
Lborder_type:
    .quad "_$s7SwiftUI17ButtonBorderShapeVMn"
    .globl "_$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc"
"_$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc":
    .long Lborder_proto - . + 1
    .long Lborder_type - .
    .long Lborder_wp - .
    .long 8
    .globl _g16_border_wp
_g16_border_wp:
Lborder_wp:
    .quad "_$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc"
    .space 504
