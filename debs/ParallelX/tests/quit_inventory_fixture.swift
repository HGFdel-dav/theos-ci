import Foundation

// Exercise the production reflection, not an imitation of the predicate. With
// the ObjC exposure intact this fixture also checks the exact exported selector.
private final class Dock { var bundleID: String; let window, card, canvas, bridge: NSObject
    init(_ name: String) { bundleID=name; window=NSObject(); card=NSObject(); canvas=NSObject(); bridge=NSObject() }
}
private final class Coordinator { var dockedHosts: [Dock] = [] }
private final class Panel: NSObject { var hostedBundleID: String?; let docks = Coordinator() }
private final class Malformed: NSObject { let hostedBundleID = 7; let docks = Coordinator() }
@main private enum RunQuitInventory {
    static func main() {
        let p=Panel(), a=Dock("a"), b=Dock("b"), extra=Dock("a"), renamed=NSObject()
        func check(_ owner: AnyObject? = nil, _ w: AnyObject? = nil, _ c: AnyObject? = nil,
                   _ v: AnyObject? = nil, _ br: AnyObject? = nil) -> Bool {
            PXCloneQuitInventory.dockOwns(owner ?? p,bundle:"a" as NSString,window:w ?? a.window,card:c ?? a.card,canvas:v ?? a.canvas,bridge:br ?? a.bridge)
        }
        precondition(class_getClassMethod(PXCloneQuitInventory.self,NSSelectorFromString("dockOwns:bundle:window:card:canvas:bridge:")) != nil)
        precondition(!check()); p.docks.dockedHosts=[b,a]; precondition(check());
        precondition(!check(p,renamed)); precondition(!check(p,a.window,renamed));
        precondition(!check(p,a.window,a.card,renamed)); precondition(!check(p,a.window,a.card,a.canvas,renamed));
        p.hostedBundleID="a"; precondition(!check()); p.hostedBundleID="b"; precondition(check());
        p.docks.dockedHosts.append(extra); precondition(!check()); p.docks.dockedHosts=[extra,a]; precondition(!check());
        p.docks.dockedHosts=[b]; precondition(!check()); precondition(!check(Malformed())); precondition(!check(renamed));
        p.docks.dockedHosts=Array(repeating:b,count:32)+[a]; precondition(!check());
        print("PASS quit_inventory_fixture")
    }
}
