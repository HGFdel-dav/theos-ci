import Foundation

// Name-based fixture for alpha481's shifted panel fields. This does not load
// the author's binary and is not evidence of UIKit or RootHide behaviour.
private final class NewDock {
    let window = NSObject(), card = NSObject(), canvas = NSObject(), bridge = NSObject()
    var bundleID: String
    var side = 0, layoutOrder = 0
    var extraAfterFields = [Int](repeating: 0, count: 4)
    init(_ id: String) { bundleID = id }
}
private final class NewCoordinator { var dockedHosts: [NewDock] = []; var liftedDock: NewDock? }
private final class NewPanel: NSObject {
    var keyboard: NSObject?; let docks = NewCoordinator()
    var windowDefaults: NSObject?; var handleWindow: NSObject?; var keyboardWindow: NSObject?
    var panelWindow: NSObject?; var searchWindow: NSObject?; var searchPreviousKeyWindow: NSObject?
    var hostWindow: NSObject?; var hostCard: NSObject?; var hostCorners: NSObject?; var hostTopCorners: NSObject?
    var activeBridge: NSObject?; var hostMoveGrip: NSObject?; var hostTopGrip: NSObject?; var hostEdgeBackZone: NSObject?
    var slowDockLayout = false; var moveDragOrigin: (Double, Double)?
    var hostCanvas: NSObject?; var panel: NSObject?; var handle: NSObject?
    var draggingHandle = false; var handleIdleTask: NSObject?; var handleIdleGeneration: UInt = 0
    var hostedBundleID: String?
    var resizeLimits: (Double, Double, Double)?
    var handleFlickSpeed = 1000.0, handleFlickWindow = 0.3, handleDragStartTime = 0.0
    var brightnessStart: (Double, Double)?; var layoutScreenBounds = [0.0, 0.0, 1.0, 1.0]
    var layoutOrientation = 0; var applyingScreenGeometry = false; var shadowDefaultsMigrated = false
}
@main private enum RunNewInventory {
    static func main() {
        let p = NewPanel(), a = NewDock("a"), b = NewDock("b"), duplicate = NewDock("a")
        var checks = 0
        func check(_ expected: Bool, _ owner: AnyObject? = nil, _ window: AnyObject? = nil) {
            let actual = PXCloneQuitInventory.dockOwns(owner ?? p, bundle: "a" as NSString,
                window: window ?? a.window, card: a.card, canvas: a.canvas, bridge: a.bridge)
            precondition(actual == expected); checks += 1
        }
        check(false); p.docks.dockedHosts = [a,b]; check(true)
        p.searchPreviousKeyWindow = NSObject(); p.hostEdgeBackZone = NSObject()
        p.resizeLimits = (1,2,3); p.activeBridge = NSObject(); check(true)
        p.hostedBundleID = "a"; check(false); p.hostedBundleID = "b"; check(true)
        check(false,nil,NSObject()); p.docks.dockedHosts = [duplicate,a]; check(false)
        p.docks.dockedHosts = [a,duplicate]; check(false); p.docks.dockedHosts = [duplicate]; check(false)
        p.docks.dockedHosts = [b]; check(false); p.docks.dockedHosts = [a]; check(true)
        check(false,NSObject()); a.bundleID = "changed"; check(false); a.bundleID = "a"; check(true)
        p.docks.dockedHosts = Array(repeating:b,count:32)+[a]; check(false)
        p.docks.dockedHosts = [a]; p.hostedBundleID = nil; check(true)
        p.handleFlickSpeed = 0; p.handleFlickWindow = 0.8; p.handleDragStartTime = 400
        p.brightnessStart = (1,2); p.layoutScreenBounds = [1,2,3,4]; check(true)
        print("PASS alpha481_inventory \(checks)")
    }
}
