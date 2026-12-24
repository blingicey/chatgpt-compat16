// Make Swift autolink PencilKit for the iOS 16 .pen tag in G_Pencil.c.
import PencilKit

// Keep an actual use of the type in the Swift object under WMO.
public func g16MonolineFallback() -> PKInkingTool.InkType { .pen }
