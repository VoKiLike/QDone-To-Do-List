import copy
import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location('compare', pathlib.Path(__file__).with_name('compare-backups.py'))
cmp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cmp)


class RoundTrip(unittest.TestCase):
    def setUp(self):
        self.old = {"app": "QDone", "schemaVersion": 3, "settings": {"widgetTransparency": .62},
                    "tasks": [{"id": "a", "subtasks": [{"id": "s", "title": "Шаг", "isCompleted": True, "completedAt": "2026-03-01T10:00:00.000"}]},
                              {"id": "b", "subtasks": []}], "completions": [{"t": "b"}, {"t": "a"}]}
        self.new = copy.deepcopy(self.old)
        self.new["tasks"].reverse()
        self.new["completions"].reverse()
        step = self.new["tasks"][1]["subtasks"][0]
        step["done"] = step.pop("isCompleted")
        self.new["tasks"][0].pop("subtasks")

    def test_roundtrip(self):
        self.assertEqual(cmp.compare(self.old, self.new, strict=True), [])

    def test_omitted_time(self):
        del self.new["tasks"][1]["subtasks"][0]["completedAt"]
        self.assertTrue(cmp.compare(self.old, self.new))

    def test_duplicate(self):
        self.new["tasks"][0]["id"] = "a"
        with self.assertRaises(ValueError):
            cmp.compare(self.old, self.new)

    def test_settings(self):
        self.new["settings"]["widgetTransparency"] = .5
        self.assertTrue(cmp.compare(self.old, self.new))

    def test_types(self):
        self.new["tasks"][1]["subtasks"][0]["done"] = 1
        with self.assertRaises(ValueError):
            cmp.compare(self.old, self.new)

    def test_strict_additive(self):
        self.new["settings"]["extra"] = "v"
        self.assertFalse(cmp.compare(self.old, self.new))
        self.assertTrue(cmp.compare(self.old, self.new, strict=True))
