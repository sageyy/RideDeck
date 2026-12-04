from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile, ZipInfo

from make_personal_ipa import ACTIONS_IPA, APP, FILES, make_personal_ipa


class PersonalIPATests(unittest.TestCase):
    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.original = self.root / "clean.ipa"
        self.personal = self.root / "private" / "test.ipa"
        self.identities = self.root / "MFi"
        self.identities.mkdir()
        for filename in FILES:
            (self.identities / filename).write_bytes(b"placeholder")
        with ZipFile(self.original, "w") as archive:
            archive.writestr(APP + "Info.plist", plistlib.dumps({"CFBundleIdentifier": "com.ridedeck.app"}))
            executable = ZipInfo(APP + "RideDeck")
            executable.create_system = 3
            executable.external_attr = 0o100755 << 16
            archive.writestr(executable, b"fixture executable")

    def test_personal_only(self):
        original_bytes = self.original.read_bytes()
        make_personal_ipa(self.original, self.identities, self.personal)
        self.assertEqual(self.original.read_bytes(), original_bytes)
        with ZipFile(self.personal) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(archive.getinfo(APP + "RideDeck").external_attr >> 16, 0o100755)
            for filename in FILES:
                self.assertEqual(archive.read(APP + filename), b"placeholder")

    def test_accepts_actions_archive_without_extracting_other_entries(self):
        source = self.root / "ridedeck-build.zip"
        with ZipFile(source, "w") as archive:
            archive.write(self.original, ACTIONS_IPA)
            archive.writestr("../not-extracted.txt", b"ignore other entries")
        original_bytes = source.read_bytes()
        make_personal_ipa(source, self.identities, self.personal)
        self.assertEqual(source.read_bytes(), original_bytes)
        self.assertFalse((self.root / "not-extracted.txt").exists())
        with ZipFile(self.personal) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(archive.read(APP + FILES[-1]), b"placeholder")

    def test_invalid_actions_archive_does_not_create_a_package(self):
        source = self.root / "invalid.zip"
        with ZipFile(source, "w") as archive:
            archive.write(self.original, "nested/" + ACTIONS_IPA)
        with self.assertRaisesRegex(ValueError, ACTIONS_IPA):
            make_personal_ipa(source, self.identities, self.personal)
        self.assertFalse(self.personal.exists())

    def test_missing_file_never_creates_a_package(self):
        (self.identities / FILES[0]).unlink()
        with self.assertRaisesRegex(ValueError, FILES[0]):
            make_personal_ipa(self.original, self.identities, self.personal)
        self.assertFalse(self.personal.exists())

    def test_invalid_file_cleans_up_temporary_package(self):
        (self.identities / FILES[-1]).write_bytes(b"")
        with self.assertRaisesRegex(ValueError, FILES[-1]):
            make_personal_ipa(self.original, self.identities, self.personal)
        self.assertEqual(list(self.personal.parent.iterdir()), [])

    def test_refuses_signed_source_or_previous_personal_build(self):
        for extra in (APP + "_CodeSignature/CodeResources", APP + FILES[-1].upper()):
            source = self.root / (Path(extra).name + ".ipa")
            source.write_bytes(self.original.read_bytes())
            with ZipFile(source, "a") as archive:
                archive.writestr(extra, b"fixture")
            with self.assertRaises(ValueError):
                make_personal_ipa(source, self.identities, self.personal)
            self.assertFalse(self.personal.exists())
