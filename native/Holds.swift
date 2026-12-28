// The page of shim/T_HoldTap16.swift with the system's own bridge on iOS 18.
import SwiftUI
import UIKit
import MachO

@_silgen_name("dyld_get_program_sdk_version") private func programSDK() -> UInt32

@main struct HoldApp: App {
    var body: some Scene {
        WindowGroup {
            CCHoldPage().onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                    fputs("[GPTCompat16][hold] sdk \(String(programSDK(), radix: 16)) \(UIDevice.current.systemVersion)\n", stderr)
                    if let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first }).first { ccHoldWatch(window) }
                }
            }
        }
    }
}
