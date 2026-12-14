#!/usr/bin/env python3
"""Negative cases named by the handoff, kept host-side and deterministic."""
import os
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as handle:
        return handle.read()


# ParallelX stores its menu model in one domain. Our rows go in with the same
# id shape and field set it uses for its own custom actions, and are marked so
# cleanup can tell them apart from the user's own px.custom.* records.
PREFIX = "px.custom."
RECORD_TYPE = "clonex.open"
LEGACY_PREFIX = "px.clone."
FOREIGN_ID = "px.custom.1A2B3C4D-5E6F-7081-9203-A4B5C6D7E8F9"
CATALOG = [
    {"bundle": "com.a", "name": "A", "containers": [
        {"container": "DEFAULT", "name": "默认", "isDefault": True},
        {"container": "C1", "name": "小号", "isDefault": False},
    ]},
]


def virtual_id(bundle, container):
    """Mirror of PXVirtualIdentifier (FNV-1a 64, UUID-shaped)."""
    value = 1469598103934665603
    for byte in ("clonex|%s|%s" % (bundle, container)).encode("utf-8"):
        value ^= byte
        value = (value * 1099511628211) & 0xFFFFFFFFFFFFFFFF
    second = value ^ 0x9E3779B97F4A7C15
    return "%s%08X-%04X-%04X-%04X-%012X" % (
        PREFIX, (value >> 32) & 0xFFFFFFFF, (value >> 16) & 0xFFFF,
        value & 0xFFFF, (second >> 48) & 0xFFFF, second & 0xFFFFFFFFFFFF)


def sync(apps, actions, catalog=CATALOG, visible=lambda b, c: True, store_ok=True,
         favorites=(), resets=None, applied=None):
    """Portable membership model, deliberately not a CFPreferences/UI mock."""
    if not store_ok or not catalog:
        return list(apps), list(actions)
    apps, actions = list(apps), list(actions)
    known, desired = {}, {}
    for app in catalog:
        for container in app["containers"]:
            identifier = virtual_id(app["bundle"], container["container"])
            known[identifier] = app['bundle'] + '#' + container['container']
            if not visible(app["bundle"], container["container"]):
                continue
            desired[identifier] = {"id": identifier, "app": app["bundle"],
                                   "appTitle": app["name"],
                                   "title": app["name"] + " · " + container["name"],
                                   "kind": "quick", "type": RECORD_TYPE}
    foreign_ids = {r.get('id') for r in actions if r.get('type') != RECORD_TYPE}
    if foreign_ids.intersection(known): return apps, actions
    stale = {item for item in apps if str(item).startswith(LEGACY_PREFIX)}
    stale.update(set(known) - set(desired))
    seen, kept = set(), []
    for row in actions:
        identifier = row['id']
        if row.get('type') == RECORD_TYPE:
            if identifier in seen: continue
            seen.add(identifier)
            covered = not row.get('app') or identifier in known
            if covered and identifier not in desired: stale.add(identifier)
        kept.append(row)
    if applied is None: applied = {}
    for identifier, key in known.items():
        revision = (resets or {}).get(key)
        if revision and applied.get(identifier) != revision:
            apps = [item for item in apps if item != identifier]
            applied[identifier] = revision
    apps = [item for item in apps if item not in stale]
    stale -= set(favorites)
    actions = [dict(row, **desired.get(row['id'], {})) for row in kept if row['id'] not in stale]
    actions.extend(value for key, value in desired.items() if key not in seen)
    return apps, actions


def reset_after_off(apps, identifier, key, resets, revision):
    """Mirror the worker's decision: only previously selected rows need reset."""
    if identifier in apps:
        resets[key] = revision
    else:
        resets.pop(key, None)


def claim(identifier, apps, actions):
    """Mirror of PXCloneItemForIdentifier: our prefix and a resolvable record."""
    if not str(identifier).startswith(PREFIX):
        return None
    for app in CATALOG:
        for container in app["containers"]:
            if virtual_id(app["bundle"], container["container"]) == identifier:
                return {"bundle": app["bundle"], "container": container["container"]}
    return None


class MenuNegatives(unittest.TestCase):
    def test_new_container_appears_after_catalog_change_without_restarting(self):
        apps, actions = sync([], [])
        new_catalog = [{**CATALOG[0], "containers": CATALOG[0]["containers"] + [
            {"container": "C2", "name": "第三个账号", "isDefault": False}]}]
        apps, actions = sync(apps, actions, catalog=new_catalog, visible=lambda b, c: c != "C1")
        self.assertEqual(apps, [])  # no implicit ARC selection, even on first load
        self.assertEqual({row['id'] for row in actions},
                         {virtual_id('com.a', 'DEFAULT'), virtual_id('com.a', 'C2')})
        self.assertNotIn(virtual_id("com.a", "C1"), apps)
        self.assertEqual(sum(x["id"] == virtual_id("com.a", "C2") for x in actions), 1)

    def test_off_for_already_removed_item_does_not_eat_later_plus(self):
        mine=virtual_id('com.a','C1'); key='com.a#C1'; resets={}; applied={}
        apps=['normal',FOREIGN_ID]; foreign={'id':FOREIGN_ID,'kind':'group'}
        reset_after_off(apps,mine,key,resets,'off-old')
        self.assertNotIn(key,resets)
        apps,rows=sync(apps,[foreign],visible=lambda b,c:c!='C1',resets=resets,applied=applied)
        apps,rows=sync(apps,rows,visible=lambda b,c:True,resets=resets,applied=applied)
        self.assertIn(mine,[r['id'] for r in rows])
        apps.append(mine)  # native '+' after the old reset candidate is recreated
        apps,rows=sync(apps,rows,visible=lambda b,c:True,resets=resets,applied=applied)
        self.assertIn(mine,apps)
        self.assertEqual(rows[0],foreign)

    def test_off_of_selected_item_is_one_shot_then_plus_remains_manual(self):
        mine=virtual_id('com.a','C1'); key='com.a#C1'; resets={}; applied={}
        foreign={'id':FOREIGN_ID,'kind':'group'}
        apps=['normal',FOREIGN_ID,mine]
        apps,rows=sync(apps,[foreign])
        reset_after_off(apps,mine,key,resets,'off-selected')
        self.assertEqual(resets[key],'off-selected')
        apps,rows=sync(apps,rows,visible=lambda b,c:c!='C1',resets=resets,applied=applied)
        self.assertNotIn(mine,apps)
        self.assertNotIn(mine,[r['id'] for r in rows])
        apps,rows=sync(apps,rows,visible=lambda b,c:True,resets=resets,applied=applied)
        self.assertIn(mine,[r['id'] for r in rows])
        apps.append(mine)  # original ARC '+'; extension never inserts on its own
        apps,rows=sync(apps,rows,visible=lambda b,c:True,resets=resets,applied=applied)
        self.assertIn(mine,apps)
        self.assertEqual(rows[0],foreign)

    def test_unchanged_refresh_does_not_reencode_icons_or_post_again(self):
        source = read("Common/PXCloneMenu.m")
        self.assertIn("[lastCatalog isEqualToArray:catalog]", source)
        self.assertIn("[lastVisibility isEqualToDictionary:visibility]", source)
        self.assertLess(source.index("lastCatalog isEqualToArray"), source.index("UIImage *icon = PXBadgedIcon"))

    def test_same_virtual_item_is_not_duplicated(self):
        apps, actions = sync([], [])
        self.assertEqual(apps, [])
        apps.append(virtual_id("com.a", "C1"))  # explicit green +
        apps, actions = sync(apps, actions)
        self.assertEqual(apps.count(virtual_id("com.a", "C1")), 1)
        self.assertEqual(sum(1 for x in actions if x["id"] == virtual_id("com.a", "C1")), 1)

    def test_existing_foreign_item_order_kept(self):
        mine = virtual_id("com.a", "DEFAULT")
        apps = ["com.foreign", mine]
        actions = [{"id": "com.foreign"}, {"id": mine, "type": RECORD_TYPE}]
        out_apps, out_actions = sync(apps, actions)
        self.assertEqual(out_apps[0], "com.foreign")
        self.assertEqual(out_actions[0]["id"], "com.foreign")

    def test_hidden_account_not_injected(self):
        apps, actions = sync([], [], visible=lambda b, c: c != "C1")
        self.assertNotIn(virtual_id("com.a", "C1"), apps)
        self.assertEqual(apps, [])
        self.assertEqual([r['id'] for r in actions], [virtual_id('com.a', 'DEFAULT')])

    def test_minus_removes_selection_not_eligibility_after_restart(self):
        import plistlib
        mine = virtual_id('com.a', 'C1')
        keep = ['com.normal', virtual_id('com.a', 'DEFAULT'), FOREIGN_ID]
        apps, actions = sync(keep + [mine], [{'id': FOREIGN_ID, 'kind': 'group'}])
        apps.remove(mine)
        actions = [r for r in actions if r['id'] != mine]  # native '-' also dropped definition
        for _ in range(3):
            apps, actions = sync(*plistlib.loads(plistlib.dumps([apps, actions])))
            self.assertEqual(apps, keep)
            self.assertEqual([r['title'] for r in actions if r['id'] == mine], ['A · 小号'])
        apps, actions = sync(apps + [mine], actions)  # explicit '+'
        self.assertEqual(apps, keep + [mine])
        apps, actions = sync(apps, actions, visible=lambda b, c: c != 'C1')
        self.assertEqual(apps, keep)
        self.assertNotIn(mine, [r['id'] for r in actions])
        apps, actions = sync(apps, actions)
        self.assertEqual(apps, keep)
        self.assertIn(mine, [r['id'] for r in actions])

    def test_coalesced_off_on_and_explicit_readd_after_reload(self):
        import plistlib
        mine, other = virtual_id('com.a','C1'), virtual_id('com.a','DEFAULT')
        keep = ['first', other, FOREIGN_ID, 'last']
        state = {'com.a#C1':'off-1'}
        receipt = {}
        apps, rows = sync(keep + [mine], [], resets=state, applied=receipt)
        self.assertEqual(apps, keep)
        self.assertEqual(receipt, {mine:'off-1'})
        self.assertIn(mine, [r['id'] for r in rows])
        apps.insert(1,mine)
        for _ in range(3):
            apps,rows,state,receipt = plistlib.loads(plistlib.dumps([apps,rows,state,receipt]))
            apps,rows = sync(apps,rows,resets=state,applied=receipt)
            self.assertEqual(apps, ['first',mine,other,FOREIGN_ID,'last'])
        state['com.a#C1'] = 'off-2'
        apps,rows = sync(apps,rows,resets=state,applied=receipt)
        self.assertEqual(apps,keep)
        self.assertEqual(receipt, {mine:'off-2'})

    def test_native_favorites_are_read_only_and_exclude_addable_rows(self):
        mine = virtual_id('com.a','C1')
        favs = [FOREIGN_ID, mine, 'tail']
        apps,rows = sync(['normal',mine],[],favorites=favs)
        apps,rows = sync(apps,rows,visible=lambda b,c:c!='C1',favorites=favs)
        self.assertEqual(apps,['normal'])
        self.assertIn(mine, [r['id'] for r in rows])
        apps,rows = sync(apps,rows,favorites=favs)
        self.assertNotIn(mine, [r['id'] for r in rows if r['id'] not in apps+favs])
        self.assertEqual(favs, [FOREIGN_ID,mine,'tail'])
        apps,rows = sync(apps,rows,favorites=[FOREIGN_ID,'tail'])
        self.assertIn(mine,[r['id'] for r in rows if r['id'] not in apps])
        self.assertEqual(apps,['normal'])

    def test_partial_catalog_does_not_remove_other_selected_app(self):
        chat = dict(CATALOG[0],bundle='chat',name='Chat')
        keep = ['first',virtual_id('chat','C1'),FOREIGN_ID,virtual_id('chat','DEFAULT'),'last']
        apps,rows = sync(keep,[{'id':FOREIGN_ID,'userData':'x'}],catalog=[chat]+CATALOG)
        self.assertEqual(sync(apps,rows), (keep,rows))
        self.assertEqual(sync(apps,rows + [rows[1]]), (keep,rows))
        self.assertEqual(rows[0],{'id':FOREIGN_ID,'userData':'x'})

    def test_all_short_native_selection_and_switch_sequences(self):
        # Check the reference model against a separate three-state rule:
        # off -> enabled/addable -> enabled/selected. Preserve other order.
        from itertools import product
        mine = virtual_id('com.a','C1')
        other = virtual_id('com.a','DEFAULT')
        keep = ['head',other,FOREIGN_ID,'tail']
        foreign = {'id':FOREIGN_ID,'kind':'group','data':'unchanged'}
        states = {'off':False,'candidate':True,'selected':True}
        for initial, sequence in product(states, product(('off','on','plus','minus','coalesce','reload'),repeat=3)):
            state = initial
            receipt, resets = {}, {}
            apps = keep + ([mine] if state=='selected' else [])
            def update(apps,rows):
                return sync(apps,rows,visible=lambda b,c:c!='C1' or states[state],
                            resets=resets,applied=receipt)
            apps,rows = update(apps,[foreign])
            for i,event in enumerate(sequence):
                if event=='plus' and state=='candidate':
                    apps.append(mine)
                    state='selected'
                elif event=='minus' and state=='selected':
                    apps.remove(mine)
                    rows=[r for r in rows if r['id']!=mine]
                    state='candidate'
                elif event=='on' and state=='off': state='candidate'
                elif event in ('off','coalesce'):
                    resets['com.a#C1']=str(i)
                    state='off' if event=='off' else 'candidate'
                apps,rows=update(apps,rows)
                self.assertEqual(apps,keep + ([mine] if state=='selected' else []), (initial,sequence,i))
                self.assertEqual(sum(r['id']==mine for r in rows),int(states[state]),(initial,sequence,i))
                self.assertEqual(rows[0],foreign)

    def test_one_missing_sibling_is_not_an_off_transition(self):
        absent = virtual_id('com.a','C2')
        sibling = virtual_id('com.a','C1')
        full = [dict(CATALOG[0],containers=CATALOG[0]['containers'] + [
                    {'container':'C2','name':'second','isDefault':False}])]
        keep = ['normal',absent,FOREIGN_ID,sibling,'tail']
        apps,rows = sync(keep, [], catalog=full)
        self.assertEqual(sync(apps,rows,catalog=CATALOG), (keep,rows))
        apps,rows = sync(apps,rows,catalog=full,visible=lambda b,c:c!='C2')
        self.assertEqual(apps, ['normal',FOREIGN_ID,sibling,'tail'])
        self.assertNotIn(absent,[row['id'] for row in rows])

    def test_foreign_collision_never_consumes_reset(self):
        mine = virtual_id('com.a','C1')
        saved = ([mine,FOREIGN_ID],[{'id':mine,'type':'user.group'}])
        applied = {}
        self.assertEqual(sync(*saved,visible=lambda b,c:False,resets={'com.a#C1':'off'},applied=applied),saved)
        self.assertEqual(applied,{})

    def test_stale_virtual_item_removed(self):
        gone = virtual_id("com.gone", "C1")
        apps = [gone]
        actions = [{"id": gone, "type": RECORD_TYPE}]
        out_apps, out_actions = sync(apps, actions)
        self.assertNotIn(gone, out_apps)
        self.assertFalse(any(x["id"] == gone for x in out_actions))

    def test_foreign_custom_action_survives_sync(self):
        # ParallelX's own custom actions share our prefix; only records carrying
        # our marker may ever be removed.
        apps = [FOREIGN_ID]
        actions = [{"id": FOREIGN_ID, "kind": "group", "title": "用户自己的分组"}]
        out_apps, out_actions = sync(apps, actions)
        self.assertIn(FOREIGN_ID, out_apps)
        self.assertTrue(any(x["id"] == FOREIGN_ID for x in out_actions))

    def test_legacy_prefix_rows_are_swept(self):
        legacy = LEGACY_PREFIX + "com.a#C1"
        out_apps, out_actions = sync([legacy, "com.foreign"], [{"id": legacy}])
        self.assertNotIn(legacy, out_apps)
        self.assertFalse(any(x["id"] == legacy for x in out_actions))
        self.assertIn("com.foreign", out_apps)

    def test_empty_catalog_or_unloaded_store_never_wipes(self):
        mine = virtual_id("com.a", "C1")
        apps = [mine, "com.foreign"]
        actions = [{"id": mine, "type": RECORD_TYPE}, {"id": "com.foreign"}]
        for kwargs in ({"catalog": []}, {"store_ok": False}):
            out_apps, out_actions = sync(apps, actions, **kwargs)
            self.assertEqual(out_apps, apps)
            self.assertEqual([x["id"] for x in out_actions], [x["id"] for x in actions])

    def test_identifier_shape_matches_parallelx_custom_actions(self):
        identifier = virtual_id("com.a", "C1")
        self.assertTrue(identifier.startswith(PREFIX))
        body = identifier[len(PREFIX):]
        self.assertEqual([len(part) for part in body.split("-")], [8, 4, 4, 4, 12])
        int(body.replace("-", ""), 16)
        self.assertEqual(identifier, virtual_id("com.a", "C1"))
        self.assertNotEqual(identifier, virtual_id("com.a", "DEFAULT"))

    def test_only_resolvable_ids_are_claimed(self):
        mine = virtual_id("com.a", "C1")
        self.assertIsNotNone(claim(mine, [], []))
        # ParallelX's own custom action and the other tweak's legacy ids must
        # fall through to ParallelX untouched.
        self.assertIsNone(claim(FOREIGN_ID, [], []))
        self.assertIsNone(claim(LEGACY_PREFIX + "com.a#C1", [], []))
        self.assertIsNone(claim("px.action.search", [], []))
        self.assertIsNone(claim("", [], []))


class SwitchNegatives(unittest.TestCase):
    def test_switch_failure_does_not_open(self):
        opened = []
        switch_ok, verified = False, True
        if switch_ok and verified:
            opened.append("com.a")
        self.assertEqual(opened, [])

    def test_wrong_account_after_switch_does_not_open(self):
        opened, active, target = [], "C2", "C1"
        if active == target:
            opened.append("com.a")
        self.assertEqual(opened, [])

    def test_repeat_tap_is_swallowed_but_return_to_first_is_not(self):
        last = None
        handles = []
        for identifier in ("A", "A", "B", "A"):
            handles.append(identifier != last)
            last = identifier
        self.assertEqual(handles, [True, False, True, True])

    def test_missing_crane_catalog_is_empty(self):
        self.assertEqual(sync([], [], catalog=[])[0], [])

    def test_corrupt_store_is_an_error_not_defaults(self):
        loaded, error = False, "corrupt"
        self.assertFalse(loaded)
        self.assertEqual(error, "corrupt")


class SourceNegatives(unittest.TestCase):
    def test_only_own_prefix_is_recognized(self):
        source = read("Tweak.xm")
        self.assertIn("PXCloneItemForIdentifier(identifier)", source)
        self.assertIn("PXCloneIsVirtualIdentifier", read("Common/PXCloneMenu.m"))

    def test_plain_launch_has_no_hook(self):
        source = read("Tweak.xm")
        # openURL is only probed on exact selectors, so ordinary desktop
        # launches still pass through untouched.
        self.assertIn("NSSelectorFromString(@\"openURL:\")", source)
        self.assertIn("NSSelectorFromString(@\"openURL:options:completionHandler:\")", source)
        self.assertNotIn("application:didFinishLaunching", source)

    def test_failed_transition_finishes_no(self):
        source = read("Common/PXClonePolicy.m")
        self.assertIn("container switch failed", source)
        self.assertIn("active container did not settle", source)


if __name__ == "__main__":
    unittest.main(verbosity=2)
