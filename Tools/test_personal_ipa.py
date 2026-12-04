from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile, ZipInfo

from make_personal_ipa import APP, FILES, make_personal_ipa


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

    def test_refuses_signed_source(self):
        source = self.root / "signed.ipa"
        source.write_bytes(self.original.read_bytes())
        with ZipFile(source, "a") as archive:
            archive.writestr(APP + "_CodeSignature/CodeResources", b"fixture")
        with self.assertRaises(ValueError):
            make_personal_ipa(source, self.identities, self.personal)
        self.assertFalse(self.personal.exists())

    def test_replaces_bundled_identity_without_duplicate_entries(self):
        source = self.root / "bundled.ipa"
        source.write_bytes(self.original.read_bytes())
        with ZipFile(source, "a") as archive:
            for filename in FILES:
                archive.writestr(APP + filename, b"bundled placeholder")
            archive.writestr(APP + FILES[-1].upper(), b"uppercase fixture")
        make_personal_ipa(source, self.identities, self.personal)
        with ZipFile(self.personal) as archive:
            names = archive.namelist()
            self.assertEqual(len(names), len(set(names)))
            for filename in FILES:
                self.assertEqual(archive.read(APP + filename), b"placeholder")
            self.assertNotIn(APP + FILES[-1].upper(), names)
