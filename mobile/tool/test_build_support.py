"""Offline-only checks. No Firebase credentials, Apple account or signing key needed."""
import json
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch

import build_support as checks


class BuildSafety(unittest.TestCase):
    def test_explicit_project_required(self):
        for invalid in [None, "demo-rescue27", "default", "--project=wrong", "123", ""]:
            with self.assertRaises(SystemExit):
                checks.project_id(invalid)
        self.assertEqual(checks.project_id("private-app-123"), "private-app-123")

    def test_separate_targets(self):
        checks.check_identifiers()
        self.assertIn("--dart-define=DEMO=true", checks.flags("demo", None, "test"))
        options = checks.flags("emulator", None, "127.0.0.1")
        self.assertIn("--dart-define=LOCAL_BACKEND=true", options)
        self.assertIn("--dart-define=EMULATOR_HOST=127.0.0.1", options)
        with self.assertRaises(SystemExit):
            checks.flags("live", None, "")
        with self.assertRaises(SystemExit):
            checks.ios("live", "simulator", None)

    def test_mismatched_firebase_apps(self):
        def apps(args, _):
            target = args[2]
            key = "packageName" if target == "ANDROID" else "bundleId"
            return json.dumps({"result": [{"projectId": "private-app-123", "platform": target,
                              "appId": "1:123:" + target.lower() + ":aabbcc", key: checks.APP}]})
        with patch.object(checks, "tool", return_value="fake"), patch.object(checks, "output", apps):
            ids = checks.registrations("private-app-123", Path("."))
            self.assertEqual(ids["ios"], "1:123:ios:aabbcc")
            with self.assertRaises(SystemExit):
                checks.registrations("another-project-999", Path("."))

    def test_generated_options(self):
        with tempfile.TemporaryDirectory() as folder:
            options = Path(folder) / "firebase_options.dart"
            options.write_text("""
            static const FirebaseOptions android = FirebaseOptions(
              projectId: 'private-app-123', appId: '1:123:android:123abc');
            static const FirebaseOptions ios = FirebaseOptions(
              projectId: 'private-app-123', appId: '1:123:ios:567def', iosBundleId: 'org.rescue27.app');
            """)
            checks.check_options(options, "private-app-123")
            with self.assertRaises(SystemExit):
                checks.check_options(options, "different-project")
            with self.assertRaises(SystemExit):
                checks.check_options(options, "private-app-123", {"android": "wrong"})
            options.write_text(options.read_text().replace(checks.APP, checks.APP + ".demo"))
            with self.assertRaises(SystemExit):
                checks.check_options(options, "private-app-123")
            self.assertIn("launch(options: DefaultFirebaseOptions.currentPlatform)",
                          checks.live_source("private-app-123"))

    def test_ios_isolated_sandbox(self):
        for variant in ["demo", "emulator"]:
            with tempfile.TemporaryDirectory() as folder:
                work = Path(folder)
                checks.stage(work, android=True)
                checks.check_identifiers(work)
                bundle = checks.APP + "." + variant
                checks.prepare_ios(work, variant, bundle, "TEST123456", None)
                project = (work / checks.PBX).read_text()
                self.assertEqual(project.count(f"PRODUCT_BUNDLE_IDENTIFIER = {bundle};"), 3)
                self.assertEqual(project.count("DEVELOPMENT_TEAM = TEST123456;"), 3)
                entitlement_file = work / "ios/Runner/Runner.entitlements"
                values = plistlib.loads(entitlement_file.read_bytes())
                self.assertNotIn("com.apple.developer.associated-domains", values)
                self.assertIn("keychain-access-groups", values)
                for path in [checks.OPTIONS, checks.ENTRY, "android/key.properties"]:
                    self.assertFalse((work / path).exists())
        checks.check_identifiers()

    def test_links_off_unless_live_and_verified(self):
        with patch.dict("os.environ", {}, clear=True):
            self.assertIsNone(checks.verified_domain("live"))
        with patch.dict("os.environ", {"INVITE_DOMAIN_VERIFIED": "true", "INVITE_DOMAIN": "example.invalid"}):
            self.assertIsNone(checks.verified_domain("demo"))
            self.assertEqual(checks.verified_domain("live"), "example.invalid")
        with patch.dict("os.environ", {"INVITE_DOMAIN_VERIFIED": "true", "INVITE_DOMAIN": "example.invalid/x"}):
            with self.assertRaises(SystemExit):
                checks.verified_domain("live")


if __name__ == "__main__":
    unittest.main()
