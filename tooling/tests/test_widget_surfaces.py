"""Static RemoteViews resource contract; run with Python 3, not an emulator."""
from pathlib import Path
from unittest import TestCase, main
import xml.etree.ElementTree as ET

RES = Path(__file__).resolve().parents[2] / "android/app/src/main/res"
A = "{http://schemas.android.com/apk/res/android}"
def attr(e,k): return e.get(A+k)
def by_id(t,name): return next(e for e in t.iter() if attr(e,"id")=="@+id/"+name)
def layout(name):
    tree = ET.parse(RES/"layout"/(name+".xml")).getroot()
    for parent in list(tree.iter()):
        for child in list(parent):
            if child.tag != "include": continue
            more = layout(child.get("layout").removeprefix("@layout/"))
            index = list(parent).index(child)
            parent.remove(child)
            for offset, item in enumerate(list(more) if more.tag == "merge" else [more]):
                parent.insert(index + offset, item)
    return tree

class SurfaceContracts(TestCase):
    def test_single_surface_and_tight_ink_backings(self):
        for file in sorted((RES/"layout").glob("qdone_widget*.xml")):
            tree = layout(file.stem)
            parents = {child:parent for parent in tree.iter() for child in list(parent)}
            for el in tree.iter():
                id_ = attr(el,"id") or ""
                self.assertNotEqual(id_, "@+id/widget_body_back")
                if id_.endswith("_back") and id_ != "@+id/widget_back":
                    box = parents[el]
                    allowed = ("32dp",) if id_ in ("@+id/widget_launch_back", "@+id/widget_open_menu_back") else ("wrap_content", "30dp")
                    self.assertIn(attr(box,"layout_width"), allowed)
                    self.assertIn(attr(box,"layout_height"), allowed)
                    self.assertEqual(attr(el,"importantForAccessibility"),"no")
                    self.assertTrue(any(x.tag in ("TextView","ImageView") and x != el for x in box))
        root = layout("qdone_widget")
        for name in ("widget_rows","widget_status","widget_more","widget_table_labels"):
            self.assertIsNone(attr(by_id(root,name),"background"))
    def test_ink_and_touch_actions_target_real_view_types(self):
        tree = layout("qdone_widget")
        for name in ("widget_open_menu", "widget_launch", "widget_more", "widget_status"):
            self.assertEqual(attr(by_id(tree,name),"clickable"),"true")
            self.assertEqual(attr(by_id(tree,name),"importantForAccessibility"),"yes")
            self.assertEqual(by_id(tree,name+"_ink").tag,
                "ImageView" if name in ("widget_open_menu","widget_launch") else "TextView")
    def test_artwork_does_not_fill_empty_launcher_space(self):
        tree = layout("qdone_widget")
        surface = by_id(tree, "widget_surface")
        self.assertEqual(attr(surface, "layout_height"), "wrap_content")
        self.assertIsNotNone(by_id(surface, "widget_back"))
        self.assertIsNone(attr(tree, "background"))

    def test_optional_scroll_count_shares_header_instead_of_consuming_a_task_row(self):
        header = by_id(layout("qdone_widget"), "widget_header")
        pager = by_id(header, "widget_more")
        self.assertEqual(attr(pager, "layout_width"), "48dp")
        self.assertEqual(attr(pager, "layout_height"), "48dp")
        self.assertEqual(attr(pager, "clickable"), "true")

    def test_collection_remains_bounded_below_exact_same_fixed_chrome(self):
        static, scroll = layout("qdone_widget"), layout("qdone_widget_scroll")
        self.assertIsNone(static.find(".//ListView"))
        viewport = by_id(scroll, "widget_list")
        self.assertEqual(viewport.tag, "ListView")
        self.assertEqual(attr(viewport, "layout_height"), "0dp")
        self.assertEqual(attr(viewport, "layout_weight"), "1")
        self.assertEqual(attr(viewport, "scrollbars"), "vertical")
        self.assertEqual(ET.tostring(by_id(static, "widget_header")), ET.tostring(by_id(scroll, "widget_header")))

    def test_brand_variant_images_exist_for_notification_and_recents(self):
        project = RES.parents[4]
        manifest = ET.parse(RES.parent / "AndroidManifest.xml").getroot()
        expected = {"Original":"original", "Inverse":"inverse", "Winter":"winter",
                    "Accent":"accent", "CubeBlack":"cube_black", "CubeWhite":"cube_white"}
        for n in manifest.findall("./application/activity-alias"):
            key = attr(n, "name").split(".Launcher")[-1]
            self.assertTrue((project/"assets/images/launcher"/(expected[key]+".png")).is_file())

    def test_equal_hit_targets(self):
        tree = layout("qdone_widget")
        for name in ("widget_open_menu","widget_launch"):
            el = by_id(tree,name)
            self.assertEqual(attr(el,"layout_width"),"48dp")
            self.assertIsNotNone(attr(el,"contentDescription"))
        for file in sorted((RES/"layout").glob("qdone_widget_row*.xml")):
            row = layout(file.stem)
            self.assertIsNotNone(by_id(row,"widget_rule"))
            self.assertEqual(attr(by_id(row,"widget_task_done"),"layout_width"),"48dp")
            self.assertFalse(any(attr(el,"id")=="@+id/widget_row_back" for el in row.iter()))
    def test_all_palettes_have_press_and_focus(self):
        for theme in ("light","graphite","indigo","turquoise"):
            t = ET.parse(RES/"drawable"/f"qdone_widget_{theme}_action.xml")
            self.assertEqual(t.getroot().tag,"ripple")
            for state in ("state_pressed","state_focused"):
                self.assertTrue(any(attr(e,state)=="true" for e in t.iter()))
if __name__=="__main__": main()
