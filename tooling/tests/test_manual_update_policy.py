"""Static regression: official external links, no installer/overlay grants."""
from pathlib import Path
import unittest
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
A = '{http://schemas.android.com/apk/res/android}'
MAIN = ROOT / 'android/app/src/main'
NATIVE = MAIN / 'kotlin/com/example/flutter_to_do_list_app'


class ManualUpdatePolicyTest(unittest.TestCase):
    def test_release_permits_only_manual_network_use_without_install_or_overlay_permission(self):
        main = ET.parse(MAIN / 'AndroidManifest.xml').getroot()
        release = ET.parse(ROOT / 'android/app/src/release/AndroidManifest.xml').getroot()
        permissions = {child.get(A + 'name') for child in main if child.tag.startswith('uses-permission')}
        self.assertTrue({'android.permission.INTERNET', 'android.permission.REQUEST_INSTALL_PACKAGES',
                         'android.permission.SYSTEM_ALERT_WINDOW'}.isdisjoint(permissions))
        internet_removals = {child.tag for child in release
                             if child.get(A + 'name') == 'android.permission.INTERNET'
                             and child.get('{http://schemas.android.com/tools}node') == 'remove'}
        self.assertEqual({'uses-permission-sdk-23'}, internet_removals)
        self.assertEqual('false', release.find('application').get(A+'usesCleartextTraffic'))
        self.assertIsNotNone(release.find("uses-permission[@"+A+"name='android.permission.INTERNET']"))
        source = (NATIVE / 'QDoneAbout.kt').read_text()
        self.assertIn('Intent.ACTION_VIEW', source)
        self.assertIn('Intent.CATEGORY_BROWSABLE', source)
        self.assertNotIn('ACTION_INSTALL_PACKAGE', source)
        self.assertNotIn('ACTION_MANAGE_UNKNOWN_APP_SOURCES', source)
        self.assertNotIn('WebView(', source)

    def test_fixed_native_destinations_and_no_uri_arguments(self):
        about = (NATIVE / 'QDoneAbout.kt').read_text()
        catalog = (NATIVE / 'KeeperReleaseSources.kt').read_text()
        self.assertIn('https://github.com/VoKiLike/QDone-To-Do-List/releases/latest', about)
        self.assertIn('call.arguments == null && openExternal(activity, APP_RELEASES)', about)
        self.assertIn('https://huggingface.co/QBiXTeam/keeper-lite', catalog)
        self.assertIn('mapOf("huggingface" to HF_REPOSITORY)', catalog)
        self.assertIn('KeeperReleaseSources.all()[it]', about)
        self.assertNotIn('/resolve/main/', catalog)


if __name__ == '__main__':
    unittest.main()
