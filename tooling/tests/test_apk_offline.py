"""Check actual Android permission declarations, not references to names."""
import importlib.util
import pathlib
import unittest
from xml.etree import ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('inspect_apk', ROOT / 'docs/android-qa/inspect-apk.py')
CHECK = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(CHECK)
INTERNET = 'android.permission.INTERNET'


class OfflineAudit(unittest.TestCase):
    def test_internet_rejected_for_all_permission_forms(self):
        for tag in ('uses-permission', 'uses-permission-sdk-23', 'uses-permission-sdk-m'):
            names = CHECK.declared_permissions({tag: [{'name': INTERNET}]})
            with self.subTest(tag=tag), self.assertRaises(ValueError):
                CHECK.assert_offline({'declaredPermissions': names})

    def test_permission_reference_is_not_a_grant(self):
        names = CHECK.declared_permissions({
            'uses-permission': [{'name': 'android.permission.ACCESS_NETWORK_STATE'}],
            'service': [{'name': INTERNET}],
        })
        self.assertEqual(names, ['android.permission.ACCESS_NETWORK_STATE'])
        CHECK.assert_offline({'declaredPermissions': names})

    def test_release_merger_removes_permission_without_affecting_debug(self):
        root = ET.parse(ROOT / 'android/app/src/release/AndroidManifest.xml').getroot()
        android = '{http://schemas.android.com/apk/res/android}'
        tools = '{http://schemas.android.com/tools}'
        for tag in ('uses-permission', 'uses-permission-sdk-23'):
            self.assertTrue(any(it.get(android + 'name') == INTERNET and
                                it.get(tools + 'node') == 'remove' for it in root.findall(tag)))
