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
    let log = CCRoundLog("claudepreview", afterHost: true)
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
    defer { observation.invalidate(); view.removeFromSuperview() }
    let document = svg ? "<svg width='80' height='60'><rect width='60' height='40' fill='blue'/></svg>" :
                         "<html><body><div style='height:48px;background:blue'></div></body></html>"
    let started = view.loadHTMLString(document, baseURL:nil) != nil
    let name = (svg ? "svg" : "html") + ".\(phase)"
    let valid = view.superview === host && callbacks > 0 && scroll === view.scrollView
    if phase != 0 {
        let blocked = !started && view.url == nil && !view.isLoading && !view.isUserInteractionEnabled
        log.check(valid && blocked,name,"inert placeholder, mounted and observed","blocked=\(blocked) observed=\(valid)")
    } else {
        for _ in 0..<80 {
            if !view.isLoading && view.estimatedProgress == 1 { break }
            try? await Task.sleep(nanoseconds:80_000_000)
        }
        let rendered = !view.isLoading && view.estimatedProgress == 1 && scroll.contentSize.height > 0
        log.check(valid && started && rendered,name,"local document loaded","loaded=\(rendered) observed=\(valid)")
    }
}
#endif
