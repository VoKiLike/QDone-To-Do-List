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
                    allowed = ("wrap_content", "30dp")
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
    def test_header_actions_paint_only_the_icon_and_inherit_native_press(self):
        for style in ("qdone_widget", "qdone_widget_scroll"):
            tree = layout(style)
            for name in ("widget_launch", "widget_open_menu"):
                target = by_id(tree, name)
                self.assertEqual(attr(target, "layout_height"), "48dp")
                self.assertEqual(attr(target, "layout_width"), "48dp")
                self.assertEqual(attr(target, "focusable"), "true")
                self.assertIsNone(attr(target, "background"))
                self.assertIsNone(attr(target, "foreground"))
                self.assertEqual(list(target), [by_id(target, name+"_ink")])
                glyph = target[0]
                self.assertEqual(attr(glyph, "duplicateParentState"), "true")
                self.assertEqual(attr(glyph, "layout_gravity"), "center")
                self.assertEqual(attr(glyph, "layout_width"), "24dp")
                self.assertEqual(attr(glyph, "layout_height"), "24dp")

    def test_each_theme_and_state_preserves_the_original_silhouette_and_contrast(self):
        def luminance(rgb):
            rgb = rgb.removeprefix("#")
            def decode(x):
                s = int(x, 16) / 255.0
                return s / 12.92 if s <= .04045 else ((s + .055)/1.055)**2.4
            return sum(k*decode(rgb[i:i+2]) for k,i in ((.2126,0),(.7152,2),(.0722,4)))

        for theme in ("light","graphite","indigo","turquoise"):
            colors = list(ET.parse(RES/"color"/f"qdone_widget_{theme}_glyph.xml").getroot())
            self.assertEqual([(attr(c,"state_pressed"),attr(c,"state_focused")) for c in colors],
                             [("true",None),(None,"true"),(None,None)])
            self.assertEqual(len({attr(c, "color") for c in colors}), 3)
            for name in ("launch","settings"):
                glyph = ET.parse(RES/"drawable"/f"qdone_widget_{theme}_{name}.xml").getroot()
                paths = glyph.findall(".//path")
                self.assertEqual(len(paths), 3)
                # The glyph, never a button-shaped wrapper, holds its own release glow.
                self.assertLess(float(attr(paths[0], "strokeWidth")), 1.0)
                selector = glyph.find(".//selector")
                self.assertGreaterEqual(int(attr(selector, "exitFadeDuration")), 180)
                self.assertEqual(attr(selector[0], "state_pressed"), "true")
                self.assertEqual(attr(selector[-1], "drawable"), "@android:color/transparent")
                self.assertEqual({attr(path, "pathData") for path in paths},
                                 {f"@string/widget_material_{name}_path"})
                self.assertEqual(glyph.findall(".//vector")[1].get(A+"tint"),
                                 f"@color/qdone_widget_{theme}_glyph")
                edge = luminance(attr(paths[0], "strokeColor"))
                for c in colors:
                    ink = luminance(attr(c, "color"))
                    ratio = (max(ink,edge)+.05) / (min(ink,edge)+.05)
                    # For ANY resulting wallpaper+widget luminance at ANY slider
                    # position, either the face or its edge reaches at least sqrt(9)=3:1.
                    self.assertGreaterEqual(ratio, 9.0, (theme,name,c.attrib,ratio))
    def test_theme_frame_and_text_backing_are_separate_native_resources(self):
        palette = {e.get("name"): e.text.strip() for e in ET.parse(
            RES/"values/qdone_widget_surface_colors.xml").getroot()}
        for name in ("light","graphite","indigo","turquoise"):
            frame = ET.parse(RES/"drawable"/f"qdone_widget_{name}_frame.xml").getroot()
            gradient = frame.find("gradient")
            for attrname, key in (("startColor", "gradient_low"),("endColor", "gradient_high")):
                self.assertEqual(attr(gradient, attrname), f"@color/widget_{name}_{key}")
                self.assertIn(f"widget_{name}_{key}",palette)
            self.assertIn(f"widget_{name}_ink_surface",palette)
        start = palette["widget_indigo_gradient_low"].lstrip("#")
        red, green, blue = (int(start[i:i+2],16) for i in (0,2,4))
        self.assertGreater(blue - green, 95)
        self.assertGreater(red - green, 20)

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

    def test_soft_completion_shares_outline_but_not_checkbox_area_or_semantics(self):
        for state in ("ready", "checked"):
            res = ET.parse(RES/"drawable"/f"qdone_widget_check_{state}.xml").getroot()
            outline = res.find("path")
            self.assertEqual(attr(outline, "pathData"), "@string/widget_check_shoulder")
            self.assertLess(float(attr(outline, "strokeWidth")), 1.5)
            self.assertLess(float(attr(outline, "fillAlpha")), .2)
            glyph = res.find("group/path")
            if state == "ready":
                self.assertIsNone(glyph)
            else:
                self.assertEqual(attr(glyph, "pathData"), "@string/widget_material_done_round_path")
        for stem in ("qdone_widget_row", "qdone_widget_row_compact", "qdone_widget_row_table"):
            row = layout(stem)
            toggle = by_id(row, "widget_task_done")
            self.assertEqual(attr(toggle, "layout_height"), "48dp")
            self.assertEqual(attr(toggle, "padding"), "13dp")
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
