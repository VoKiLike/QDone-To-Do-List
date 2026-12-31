"""Use the production Java implementation with in-memory connections; no live service required."""
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class KeeperHubTest(unittest.TestCase):
    @unittest.skipUnless(shutil.which('javac') and shutil.which('java'), 'JDK required')
    def test_java(self):
        with tempfile.TemporaryDirectory() as out:
            subprocess.run(['javac', '-encoding', 'UTF-8', '-d', out,
                            str(ROOT / 'android/app/src/keeperOn/java/com/volkoweb/qdone/keeper/KeeperHub.java'),
                            str(ROOT / 'tooling/keeper/tests/KeeperHubHostCheck.java')], check=True)
            subprocess.run(['java', '-cp', out, 'com.volkoweb.qdone.keeper.KeeperHubHostCheck'], check=True)
