"""Source-level identity regression. This is not a compiled APK proof."""
import re
import unittest
from pathlib import Path
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / "android/app"
A = "{http://schemas.android.com/apk/res/android}"
NATIVE = "com.volkoweb.qdone"
PRODUCT = "com.qbix.qdone"


class AndroidIdentityMigration(unittest.TestCase):
    def test_application_id_changes_without_moving_native_classes(self):
        gradle = (APP / "build.gradle.kts").read_text()
        self.assertIn(f'namespace = "{NATIVE}"', gradle)
        variants = re.search(r'applicationId = when \{([^}]+)\}', gradle).group(1)
        self.assertEqual(dict(re.findall(r'(\w+)\s*->\s*"([^"]+)"', variants)), {
            'qdonePreviewV3': NATIVE + '.preview.v3',
            'qdonePreview': NATIVE + '.preview',
            'else': PRODUCT,
        })
        self.assertNotIn('applicationIdSuffix', gradle)

    def test_actual_manifest_classes_and_aliases_remain_in_native_namespace(self):
        root = ET.parse(APP / "src/main/AndroidManifest.xml").getroot()
        self.assertNotIn(A + 'sharedUserId', root.attrib)
        app = root.find('application')
        names = {node.get(A + 'name') for node in app}
        kotlin = APP / "src/main/kotlin/com/example/flutter_to_do_list_app"
        for name in ('MainActivity', 'WidgetRowActionActivity', 'QDoneWidgetRowsService',
                     'QDoneWidgetProvider', 'WidgetClockReceiver', 'QDoneScheduleRepairReceiver'):
            self.assertIn(NATIVE + '.' + name, names)
            self.assertIn('package ' + NATIVE, (kotlin / (name + '.kt')).read_text())
        aliases = app.findall('activity-alias')
        self.assertEqual(len(aliases), 6)
        self.assertEqual({alias.get(A + 'targetActivity') for alias in aliases}, {NATIVE + '.MainActivity'})
        self.assertEqual({alias.get(A + 'name') for alias in aliases},
                         {NATIVE + '.Launcher' + key for key in ('Original', 'Inverse', 'Winter', 'Accent', 'CubeBlack', 'CubeWhite')})
        for provider in app.findall('provider'):
            self.assertNotIn(NATIVE, provider.get(A + 'authorities', ''))

    def test_widget_and_aliases_resolve_runtime_app_id_and_native_class(self):
        kotlin = APP / "src/main/kotlin/com/example/flutter_to_do_list_app"
        launcher = (kotlin / 'QDoneLauncherIcon.kt').read_text()
        self.assertRegex(launcher, r'ComponentName\(\s*context.packageName,\s*"com.volkoweb.qdone.Launcher')
        self.assertIn('setPackage(context.packageName)', (kotlin / 'WidgetRowActionActivity.kt').read_text())
        widget = (ROOT / 'lib/features/home_widget/data/home_widget_sync_service.dart').read_text()
        self.assertIn("qualifiedAndroidName: '" + NATIVE + ".QDoneWidgetProvider'", widget)
        self.assertIn('RemoteViews(context.packageName', (kotlin / 'QDoneWidgetProvider.kt').read_text())

    def test_release_verifier_enforces_new_id_and_existing_certificate(self):
        build = (ROOT / 'tooling/build_release.ps1').read_text()
        verifier = (ROOT / 'docs/android-qa/verify-release.ps1').read_text()
        self.assertIn('--expect-id ' + PRODUCT, verifier)
        self.assertIn('verify-release.ps1', build)
        self.assertIn('--require-offline', verifier)
        self.assertIn('($BaseCode + 2000)', verifier)
        self.assertIn('libonnxruntime4j_jni.so', verifier)
        self.assertIn('QDONE_RELEASE_KEYSTORE', build)
        for script in (build, verifier):
            self.assertIn('48932ef2786f10c639df8a9ce3031761e6b64147a18d5db63179a0d1df019631', script)
        self.assertIn('--expect-id ' + NATIVE, (ROOT / 'docs/android-qa/verify-release-1.0.1.ps1').read_text())
