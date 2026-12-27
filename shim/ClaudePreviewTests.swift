#if targetEnvironment(simulator)
import Foundation
import UIKit
import WebKit
import Network
import Charts
import SwiftUI

@_silgen_name("cc_preview_force")
private func forcePreview(_ store: WKWebsiteDataStore, _ when: Int32)

@MainActor @_cdecl("cc_selftest_claudepreview")
public func ccPreviewHost() {
    guard getenv("CC_TEST_HOST") != nil else { return }
    let log = CCRoundLog("claudepreview", afterHost: true, timeout: 30)
    log.onDone = { ccModalHostDone() }
    Task { @MainActor in
        for svg in [true,false] {
            for phase: Int32 in [1,2,0] {
                await ccPreviewCase(log,svg,phase)
            }
        }
        ccPlotTest(log) // Finishes after the chart window has rendered.
    }
}

@MainActor private func ccPreviewCase(_ log: CCRoundLog, _ svg: Bool, _ phase: Int32) async {
    let startedAt = DispatchTime.now()
    func elapsed() -> UInt64 { (DispatchTime.now().uptimeNanoseconds - startedAt.uptimeNanoseconds) / 1_000_000 }
    let store = WKWebsiteDataStore.nonPersistent()
    store.g16_proxyConfigurations = [CCProxyConfiguration(socksv5Proxy: .hostPort(host:"localhost",port:1))]
    let config = WKWebViewConfiguration()
    config.websiteDataStore = store
    forcePreview(store,phase)
    let frame = CGRect(x:0,y:0,width:180,height:110)
    let host = UIView(frame: frame)
    let view = WKWebView(frame:frame,configuration:config)
    host.addSubview(view)
    let scroll = view.scrollView
    var callbacks = 0
    let observation = scroll.observe(\.contentSize,options:[.initial,.new]) { _,_ in callbacks += 1 }
    defer { observation.invalidate(); view.stopLoading(); view.removeFromSuperview() }
    let document = svg ? "<svg width='80' height='60'><rect width='60' height='40' fill='blue'/></svg>" :
                         "<html><body><div style='height:48px;background:blue'></div></body></html>"
    let started = view.loadHTMLString(document, baseURL:nil) != nil
    let loadMS = elapsed()
    let name = (svg ? "svg" : "html") + ".\(phase)"
    var polls = 0
    if phase == 0 && started {
        // WebKit can reach 100% before the first non-empty layout.
        // Allow 30 s of polling plus cold simulator scheduling gaps, bounded in wall time.
        let deadline = DispatchTime.now() + 120
        while polls < 375 && DispatchTime.now() < deadline {
            if !view.isLoading && view.estimatedProgress == 1 && scroll.contentSize.height > 0 { break }
            polls += 1
            try? await Task.sleep(nanoseconds: 80_000_000)
        }
    }
    let mounted = view.superview === host && scroll === view.scrollView
    let idle = !view.isLoading, complete = view.estimatedProgress == 1, height = scroll.contentSize.height > 0
    let valid = mounted && callbacks > 0
    let details = "started=\(started) mounted=\(mounted) observed=\(callbacks > 0) idle=\(idle) progress=\(complete) height=\(height) polls=\(polls) load_ms=\(loadMS) total_ms=\(elapsed())"
    if phase != 0 {
        let blocked = !started && view.url == nil && idle && !view.isUserInteractionEnabled
        log.check(valid && blocked,name,"inert placeholder, mounted and observed","blocked=\(blocked) \(details)")
    } else {
        log.check(valid && started && idle && complete && height,name,"local document loaded",details)
    }
}
#endif
