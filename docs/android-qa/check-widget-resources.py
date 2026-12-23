#!/usr/bin/env python3
"""Static layout/resource checks only; no claim that RemoteViews inflated on a launcher."""
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".").resolve()
base = root / "android/app/src/main"
res = base / "res"
kt = next(base.glob("kotlin/**/QDoneWidgetProvider.kt")).read_text()
a = "{http://schemas.android.com/apk/res/android}"
all_res = set()
all_ids = set()
documents = {}
for p in res.rglob("*"):
    if not p.is_file():
        continue
    kind = p.parent.name.split("-")[0]
    if kind != "values":
        all_res.add((kind, p.stem))
    if p.suffix != ".xml":
        continue
    node = ET.parse(p).getroot()
    documents[p] = node
    if kind == "values":
        all_res.update((child.tag, child.get("name")) for child in node)
    all_ids.update(i.get(a+"id", "")[5:] for i in node.iter() if i.get(a+"id","").startswith("@+id/"))
manifest = ET.parse(base / "AndroidManifest.xml").getroot()
errors = []
def check(condition, msg):
    if not condition: errors.append(msg)
for p, node in documents.items():
    for tag in node.iter():
        for value in tag.attrib.values():
            m = re.fullmatch(r"@(drawable|layout|color|mipmap|string|xml)/(\w+)", value)
            if m:
                check(m.groups() in all_res, f"{p.name}: {value} missing")
for typ, name in re.findall(r"(?<!android\.)R\.(id|drawable|string|layout)\.(\w+)",kt):
    check(name in all_ids if typ == "id" else (typ,name) in all_res, f"Kotlin: R.{typ}.{name} missing")
for p,node in documents.items():
    if p.parent.name != "layout" or not p.name.startswith("qdone_widget"): continue
    tree = list(node.iter())
    for inc in node.iter("include"):
        layout = inc.get("layout", "").removeprefix("@layout/")
        subtree = documents.get(res/"layout"/f"{layout}.xml")
        check(subtree is not None, f"{p.name}: shared layout {layout} unavailable")
        if subtree is not None: tree.extend(subtree.iter())
    ids = {x.get(a+"id","")[5:]: x for x in tree}
    check(all(n.tag in {"FrameLayout","LinearLayout","ImageView","TextView","ListView","include","merge"} for n in tree),f"{p.name}: unsupported class")
    row = p.stem.startswith("qdone_widget_row")
    required = ("widget_task_content", "widget_task_done", "widget_rule", "widget_task_title",
                "widget_task_meta", "widget_task_title_back", "widget_task_meta_back") if row else (
                "widget_back", "widget_header_rule", "widget_launch", "widget_open_menu", "widget_open_app",
                "widget_more", "widget_status", "widget_headline_back", "widget_day_label_back",
                "widget_more_ink", "widget_status_ink", "widget_open_menu_ink", "widget_launch_ink")
    check(all(id_ in ids for id_ in required), f"{p.name}: missing {set(required)-ids.keys()}")
    check("widget_body_back" not in ids, f"{p.name}: double-painted global plate would hide wallpaper")
    if p.stem.endswith("_table"):
        for stem in ("widget_task_time", "widget_task_category"):
            check(stem in ids and stem+"_back" in ids, f"{p.name}: missing {stem} and backing")
    if p.stem == "qdone_widget_scroll":
        check(ids["widget_list"].tag == "ListView" and ids["widget_list"].get(a+"layout_weight") == "1",
              "overflow viewport must be a real bounded vertical list")
    if not row:
        for i in ("widget_status","widget_more","widget_launch","widget_open_menu"):
            check(i+"_ink" in ids and ids[i+"_ink"].tag == (
                "TextView" if i in ("widget_status","widget_more") else "ImageView"),
                f"{p.name}: ink-target class mismatch on {i}")
    if row:
        check(ids["widget_task_done"].get(a+"layout_width") == "48dp",f"{p.name}: inconsistent toggle width")
        check("widget_row_back" not in ids, f"{p.name}: unexpected row card")
    else:
        for i in ("widget_launch","widget_open_menu"):
            check(ids[i].get(a+"contentDescription") is not None and ids[i].get(a+"layout_width") == "48dp",f"{i}: inaccessible icon")
            check("R.id."+i in kt, f"{i}: not configured by provider")
            check(i+"_back" not in ids and ids[i+"_ink"].get(a+"duplicateParentState") == "true",
                  f"{p.name}: {i} must colour the glyph, not a key wrapper")
for theme in ("light","graphite","turquoise","indigo"):
    action=documents[res/"drawable"/f"qdone_widget_{theme}_action.xml"]
    check(action.tag == "ripple" and any(n.get(a+"state_pressed") == "true" for n in action.iter()),f"{theme}: missing press feedback")
    tones = documents[res/"color"/f"qdone_widget_{theme}_glyph.xml"]
    check(tones.tag == "selector" and all(any(e.get(a+k) == "true" for e in tones)
          for k in ("state_pressed", "state_focused")), f"{theme}: both icon states are required")
    for actionName in ("launch", "settings"):
        glyph = documents[res/"drawable"/f"qdone_widget_{theme}_{actionName}.xml"]
        check(glyph.tag == "layer-list" and len(glyph.findall(".//path")) == 3,
              f"{theme}/{actionName}: expected glyph edge, face, and glyph-only release feedback")
        check(f"R.drawable.qdone_widget_{theme}_{actionName}" in kt,
              f"{theme}/{actionName}: icon is not mapped by the provider")
    checker = documents[res/"drawable"/f"qdone_widget_{theme}_check_feedback.xml"]
    check(checker.tag == "inset" and checker.get(a+"insetTop") == "8dp",
          f"{theme}: checkbox feedback should not flash a full row")
for mark in ("inverse", "accent", "winter", "cube_black", "cube_white"):
    check(("drawable","qdone_widget_mark_"+mark) in all_res,
          f"{mark}: visible widget identity missing")
check("R.drawable.qdone_widget_check_ready" in kt and
      "R.drawable.qdone_widget_check_checked " in kt, "both visible checkbox states required")
service = next((i for i in manifest.findall("./application/service")
                if i.get(a+"name", "").endswith("QDoneWidgetRowsService")), None)
check(service is not None and service.get(a+"permission") == "android.permission.BIND_REMOTEVIEWS"
      and service.get(a+"exported") == "false", "private RemoteViewsService binding")
router = next((i for i in manifest.findall("./application/activity")
               if i.get(a+"name", "").endswith("WidgetRowActionActivity")), None)
check(router is not None and router.get(a+"exported") == "false" and router.get(a+"noHistory") == "true",
      "private no-history collection click dispatcher")
aliases=manifest.findall("./application/activity-alias")
check(len(aliases)==6, "six advertised icon aliases expected")
check(sum(n.get(a+"enabled")=="true" for n in aliases)==1,"one default enabled launcher expected")
for n in aliases:
    icon=n.get(a+"icon","").removeprefix("@mipmap/")
    check(("mipmap",icon) in all_res,"missing "+icon)
    check(n.get(a+"targetActivity")=="com.volkoweb.qdone.MainActivity","incorrect alias target")
    for density in ("mdpi","hdpi","xhdpi","xxhdpi","xxxhdpi"):
        check((res/f"mipmap-{density}"/(icon+".png")).is_file(),f"missing {density}/{icon}.png")
for error in errors: print("FAIL:",error)
if errors: raise SystemExit(1)
print(f"PASS: {len(documents)} resource XML files parsed; 5 widget layouts and shared chrome, 4 press states, {len(aliases)} icon aliases; static checks only.")
