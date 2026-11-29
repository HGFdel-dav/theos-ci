import Foundation

// Read the engine's actual Swift collection through typed reflection. Do not
// reinterpret a Swift Array/String as an ObjC ivar or inspect its storage layout.
// True only if the engine's ONLY bundle-matching dock is our tuple.
@objc(PXCloneQuitInventory) final class PXCloneQuitInventory: NSObject {
    @objc(dockOwns:bundle:window:card:canvas:bridge:)
    static func dockOwns(_ panel: AnyObject, bundle: NSString, window: AnyObject,
                         card: AnyObject, canvas: AnyObject, bridge: AnyObject) -> Bool {
        guard Thread.isMainThread, bundle.length > 0 else { return false }
        func field(_ o: AnyObject, _ key: String) -> Any? {
            Mirror(reflecting: o).children.first { $0.label == key }.map { $0.value }
        }
        func unbox(_ v: Any) -> Any? {
            let m = Mirror(reflecting: v)
            return m.displayStyle == .optional ? m.children.first.map { $0.value } : v
        }
        func same(_ dock: AnyObject, _ key: String, _ object: AnyObject) -> Bool {
            guard let f = field(dock, key), let v = unbox(f), Mirror(reflecting: v).displayStyle == .class else { return false }
            return (v as AnyObject) === object
        }
        guard let h = field(panel,"hostedBundleID"), let controller = field(panel,"docks"),
              let d = unbox(controller), Mirror(reflecting: d).displayStyle == .class,
              let list = field(d as AnyObject,"dockedHosts") else { return false }
        if let id = unbox(h) {
            guard let other = id as? String, other != bundle as String else { return false }
        }
        let inventory = Mirror(reflecting: list)
        guard inventory.displayStyle == .collection, inventory.children.count <= 32 else { return false }
        var matched = false
        for entry in inventory.children {
            guard Mirror(reflecting: entry.value).displayStyle == .class else { return false }
            let dock = entry.value as AnyObject
            guard let raw = field(dock,"bundleID"), let s = unbox(raw) as? String else { return false }
            if s != bundle as String { continue }
            guard !matched, same(dock,"window",window), same(dock,"card",card),
                  same(dock,"canvas",canvas), same(dock,"bridge",bridge) else { return false }
            matched = true
        }
        return matched
    }
}
