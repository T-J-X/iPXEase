#!/usr/bin/env python3
"""Isolated developer fixtures; never touches real Applications or invokes PXE.

Without arguments, this driver compiles production and fixture native tools plus
one tiny inert child beneath its own /private/tmp namespace. An explicit fixture
tool may be supplied for inspection reuse. No compiler is used by installers.
"""
import argparse
import contextlib
import ctypes
import hashlib
import os
import pathlib
import plistlib
import selectors
import shlex
import shutil
import signal
import sqlite3
import stat
import subprocess
import time
import unittest
import uuid

TOOL = None
PRODUCTION_TOOL = None
SOURCE = None
STUB = None

STUB_SOURCE = r'''
#define _DARWIN_C_SOURCE 1
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
extern char **environ;
int main(int argc, char **argv) {
    if (argc != 2 || strcmp(argv[1], "--help") != 0) return 41;
    if (environ[0] != NULL) return 42;
    char mode[64] = {0};
    int fd = open(".fixture-behavior", O_RDONLY);
    if (fd < 0) return 43;
    ssize_t count = read(fd, mode, sizeof(mode) - 1); close(fd);
    if (count <= 0) return 44;
    if (strcmp(mode, "success") == 0) { puts("ORIGINAL env-empty"); return 0; }
    if (strcmp(mode, "replacement") == 0) { puts("REPLACEMENT"); return 0; }
    if (strcmp(mode, "nonzero") == 0) { puts("nonzero"); return 7; }
    if (strcmp(mode, "flood") == 0) {
        char bytes[8192]; memset(bytes, 'x', sizeof(bytes));
        for (int index = 0; index < 64; ++index) if (write(1, bytes, sizeof(bytes)) < 0) return 8;
        return 0;
    }
    if (strcmp(mode, "holdpipe") == 0) {
        pid_t descendant = fork();
        if (descendant < 0) return 45;
        if (descendant == 0) { struct timespec delay = {0, 600000000}; nanosleep(&delay, NULL); _exit(0); }
        puts("parent-exit"); return 0;
    }
    if (strcmp(mode, "ignoreterm") == 0) signal(SIGTERM, SIG_IGN);
    printf("READY pid=%ld\n", (long)getpid()); fflush(stdout);
    /* Even a broken supervisor fixture cannot leave an indefinite child. */
    struct timespec started, now, tick = {0, 10000000};
    clock_gettime(CLOCK_MONOTONIC, &started);
    do { nanosleep(&tick, NULL); clock_gettime(CLOCK_MONOTONIC, &now); }
    while ((now.tv_sec - started.tv_sec) < 8);
    return 46;
}
'''


def identity(tool):
    result = subprocess.run([str(tool), "--identity"], capture_output=True, timeout=5)
    if result.returncode != 0:
        raise RuntimeError("Native identity query failed: " + result.stderr.decode(errors="replace"))
    lines = result.stdout.decode("ascii").splitlines()
    if len(lines) != 3 or lines[0] != "schemaVersion=1":
        raise RuntimeError("Unexpected native identity schema")
    values = dict(line.split("=", 1) for line in lines)
    if values["sourceSHA256"] != hashlib.sha256(SOURCE.read_bytes()).hexdigest():
        raise RuntimeError("Native tool does not bind the current source bytes")
    return values


@contextlib.contextmanager
def owned_fixture():
    root = pathlib.Path("/private/tmp/ipxease-native-fixture-" + uuid.uuid4().hex)
    root.mkdir(mode=0o700)
    original = root.lstat()
    expected = (original.st_dev, original.st_ino, original.st_uid, stat.S_IMODE(original.st_mode))
    try:
        yield root
    finally:
        # These are driver-created fixture bytes under an unpredictable private
        # root. Never follow or remove a changed fixture root.
        observed = root.lstat()
        current = (observed.st_dev, observed.st_ino, observed.st_uid, stat.S_IMODE(observed.st_mode))
        if not stat.S_ISDIR(observed.st_mode) or current != expected or expected[2:] != (os.geteuid(), 0o700):
            raise RuntimeError("Fixture root authority changed; retained for inspection: " + str(root))
        shutil.rmtree(root)


class NativeMigrationTests(unittest.TestCase):
    def setUp(self):
        self.fixture = owned_fixture()
        self.root = self.fixture.__enter__()
        self.addCleanup(self.fixture.__exit__, None, None, None)
        self.applications = self.root / "Applications"
        self.applications.mkdir(mode=0o755)
        self.pair_root = self.root / "Library/Application Support/PXEase"
        self.pair_root.mkdir(mode=0o755, parents=True)
        self.journal = self.pair_root / "BrandingMigration/migration-Fixture123"
        self.journal.mkdir(mode=0o700, parents=True)
        self.legacy = self.applications / "PXE Studio.app"
        self.modern = self.applications / "IPXease.app"

    def command(self, *arguments, fault=None):
        command = [str(TOOL), "--fixture-root", str(self.root)]
        if fault:
            command += ["--fixture-fault", fault]
        return command + list(map(str, arguments))

    def bundle(self, app=None):
        app = app or self.legacy
        app.mkdir(mode=0o755)
        (app / "sentinel.bin").write_bytes(b"owned payload\x00\xff")
        return app

    def rename_arguments(self, source, destination, observed=None):
        observed = observed or source.lstat()
        return ["rename-directory", source, destination, observed.st_dev, observed.st_ino,
                observed.st_uid, observed.st_gid, format(observed.st_mode & 0o7777, "o")]

    def invoke(self, *arguments, fault=None, timeout=6, **kwargs):
        return subprocess.run(self.command(*arguments, fault=fault), capture_output=True,
                              timeout=timeout, **kwargs)

    def helper(self, mode="success", app=None):
        app = app or self.legacy
        parent = app / "Contents/Library/LaunchServices"
        parent.mkdir(mode=0o755, parents=True)
        helper = parent / "PXEStudioDaemon"
        shutil.copyfile(STUB, helper)
        helper.chmod(0o555)
        (parent / ".fixture-behavior").write_text(mode)
        return helper

    def log(self):
        log = self.journal / ("rollback-helper-help." + uuid.uuid4().hex)
        descriptor = os.open(log, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        os.close(descriptor)
        return log

    def assert_failed_preserved(self, result, source, destination):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertTrue(source.is_dir())
        self.assertEqual((source / "sentinel.bin").read_bytes(), b"owned payload\x00\xff")
        self.assertFalse((destination / source.name).exists(), "Source must never nest in the destination")

    def catalog_home(self):
        home = self.root / "Users/Operator"
        home.mkdir(mode=0o700, parents=True, exist_ok=True)
        return home

    def catalog(self, version=25, legacy=False):
        parent = self.catalog_home() / "Library/Application Support/PXEase"
        if not legacy:
            parent /= "Library"
        parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        path = parent / "catalog.sqlite3"
        with sqlite3.connect(path) as database:
            database.execute("CREATE TABLE operator_writes (id INTEGER PRIMARY KEY, value BLOB)")
            database.execute("INSERT INTO operator_writes VALUES (1, ?)", (b"later profile/source write\x00\xff",))
            database.execute("PRAGMA user_version = " + str(version))
        path.chmod(0o600)
        return path

    def catalog_witness(self):
        return {str(path.relative_to(self.root)): (path.lstat().st_ino, path.lstat().st_mode, path.read_bytes())
                for path in (self.root / "Users").rglob("*")
                if path.is_file() and not path.is_symlink()}

    def test_catalog_reader_bound_preserves_all_fixture_bytes(self):
        for version in (24, 25, 26, 27, 28, 29):
            path = self.catalog(version)
            before = self.catalog_witness()
            for reader in (25, 26, 27, 28):
                with self.subTest(version=version, reader=reader):
                    result = self.invoke("catalog-preflight", str(reader))
                    self.assertEqual(result.returncode == 0, version <= reader, result.stderr)
                    self.assertEqual(self.catalog_witness(), before)
            path.unlink()

    def test_older_catalog_in_either_layout_cannot_mask_newer_operator_writes(self):
        for legacy_version, current_version in ((26, 28), (28, 26), (27, 26), (26, 27)):
            legacy = self.catalog(legacy_version, legacy=True)
            current = self.catalog(current_version)
            before = self.catalog_witness()
            for reader in (26, 27, 28):
                with self.subTest(legacy=legacy_version, current=current_version, reader=reader):
                    result = self.invoke("catalog-preflight", str(reader))
                    self.assertEqual(result.returncode == 0,
                                     reader >= max(legacy_version, current_version), result.stderr)
                    self.assertEqual(self.catalog_witness(), before)
            legacy.unlink()
            current.unlink()

    def test_newer_schema_and_operator_writes_in_wal_refuse_even_the_current_reader(self):
        path = self.catalog(27)
        with contextlib.closing(sqlite3.connect(path)) as database:
            self.assertEqual(database.execute("PRAGMA journal_mode=WAL").fetchone()[0], "wal")
            database.execute("PRAGMA wal_autocheckpoint=0")
            database.execute("PRAGMA user_version=28")
            payload = b"operator write after upgrade\x00\xff"
            database.execute("INSERT INTO operator_writes VALUES (2, ?)", (payload,))
            database.commit()
            self.assertEqual(int.from_bytes(path.read_bytes()[60:64], "big"), 27)
            self.assertGreater(path.with_name(path.name + "-wal").stat().st_size, 0)
            before = self.catalog_witness()
            for reader in (27, 28):
                with self.subTest(reader=reader):
                    self.assertNotEqual(self.invoke("catalog-preflight", str(reader)).returncode, 0)
                    self.assertEqual(self.catalog_witness(), before)
            self.assertEqual(database.execute("PRAGMA user_version").fetchone()[0], 28)
            self.assertEqual(database.execute("SELECT value FROM operator_writes WHERE id=2").fetchone()[0], payload)

    def test_unknown_reader_only_accepts_no_catalog(self):
        self.catalog_home()
        result = self.invoke("catalog-preflight", "unknown")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.catalog()
        before = self.catalog_witness()
        self.assertNotEqual(self.invoke("catalog-preflight", "unknown").returncode, 0)
        self.assertEqual(self.catalog_witness(), before)

    def test_invalid_or_missing_reader_capability_is_not_an_empty_catalog_bypass(self):
        self.catalog_home()
        for arguments in ((), ("",), ("0",), ("025",), ("-1",), ("25x",), ("2147483648",)):
            with self.subTest(arguments=arguments):
                self.assertNotEqual(self.invoke("catalog-preflight", *arguments).returncode, 0)

    def test_legacy_layout_also_blocks_incompatible_reader(self):
        self.catalog(25, legacy=True)
        before = self.catalog_witness()
        result = self.invoke("catalog-preflight", "24")
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.catalog_witness(), before)

    def test_malformed_catalog_and_zero_version_refuse_without_changes(self):
        path = self.catalog(0)
        for malformed in (None, b"not a database", b"SQLite format 3\x00" + bytes(496)):
            with self.subTest(malformed=malformed):
                if malformed is not None:
                    path.write_bytes(malformed)
                before = self.catalog_witness()
                self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
                self.assertEqual(self.catalog_witness(), before)

    def test_recovery_and_malformed_sidecars_refuse_without_deleting_them(self):
        path = self.catalog(24)
        for suffix in ("-wal", "-shm", "-journal"):
            sidecar = path.with_name(path.name + suffix)
            contents = (b"retained recovery bytes",) if suffix == "-wal" else (b"", b"retained recovery bytes")
            for content in contents:
                with self.subTest(suffix=suffix, content=content):
                    sidecar.write_bytes(content)
                    before = self.catalog_witness()
                    result = self.invoke("catalog-preflight", "25")
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(b"Do not delete journal files", result.stderr)
                    self.assertEqual(self.catalog_witness(), before)
            sidecar.unlink()
        path.unlink()
        sidecar.write_bytes(b"orphan recovery must not be ignored")
        self.assertNotEqual(self.invoke("catalog-preflight", "unknown").returncode, 0)

    def test_actual_system_sqlite_persistent_empty_wal_is_readable_without_changing_sidecars(self):
        path = self.catalog(24)
        library = ctypes.CDLL("/usr/lib/libsqlite3.dylib")
        pointer = ctypes.c_void_p
        library.sqlite3_open_v2.argtypes = [ctypes.c_char_p, ctypes.POINTER(pointer), ctypes.c_int, ctypes.c_char_p]
        library.sqlite3_exec.argtypes = [pointer, ctypes.c_char_p, pointer, pointer, pointer]
        library.sqlite3_file_control.argtypes = [pointer, ctypes.c_char_p, ctypes.c_int, pointer]
        library.sqlite3_close.argtypes = [pointer]
        database = pointer()
        self.assertEqual(library.sqlite3_open_v2(os.fsencode(path), ctypes.byref(database), 2, None), 0)
        try:
            self.assertEqual(library.sqlite3_exec(database, b"PRAGMA journal_mode=WAL; SELECT * FROM operator_writes", None, None, None), 0)
            # Explicitly retain this actual system-SQLite fixture's sidecars.
            # Apple's observed default is recorded separately; the regression
            # does not depend on every supported OS choosing the same default.
            persist = ctypes.c_int(1)
            self.assertEqual(library.sqlite3_file_control(database, b"main", 10, ctypes.byref(persist)), 0)
        finally:
            self.assertEqual(library.sqlite3_close(database), 0)
        wal = path.with_name(path.name + "-wal")
        shm = path.with_name(path.name + "-shm")
        self.assertEqual(wal.stat().st_size, 0)
        self.assertGreaterEqual(shm.stat().st_size, 32768)
        self.assertEqual(shm.stat().st_size % 32768, 0)
        before = self.catalog_witness()
        result = self.invoke("catalog-preflight", "24")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.catalog_witness(), before)
        self.assertNotEqual(self.invoke("catalog-preflight", "23").returncode, 0)
        self.assertEqual(self.catalog_witness(), before)

    def test_empty_wal_is_bound_through_header_read_and_growth_or_replacement_refuses(self):
        path = self.catalog(25)
        wal = path.with_name(path.name + "-wal")
        shm = path.with_name(path.name + "-shm")
        wal.write_bytes(b"")
        shm.write_bytes(bytes(32768))
        original = path.read_bytes()
        for fault in ("catalogWALGrow", "catalogWALReplace"):
            with self.subTest(fault=fault):
                wal.write_bytes(b"")
                before_inode = wal.stat().st_ino
                result = self.invoke("catalog-preflight", "25", fault=fault)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(path.read_bytes(), original)
                self.assertEqual(shm.read_bytes(), bytes(32768))
                if fault == "catalogWALGrow":
                    self.assertEqual(wal.read_bytes(), b"frame")
                else:
                    self.assertNotEqual(wal.stat().st_ino, before_inode)
                    self.assertEqual(path.with_name("fixture-retained-wal").stat().st_ino, before_inode)

    def test_empty_wal_with_unsafe_or_unpaired_shm_is_not_accepted(self):
        path = self.catalog(25)
        wal = path.with_name(path.name + "-wal")
        shm = path.with_name(path.name + "-shm")
        wal.write_bytes(b"")
        shm.write_bytes(bytes(32768))
        wal.unlink()
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
        wal.write_bytes(b"")
        shm.chmod(0o666)
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
        shm.unlink()
        shm.symlink_to(path.name)
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)

    def test_real_uncheckpointed_wal_schema_is_never_read_from_stale_main_header(self):
        path = self.catalog(24)
        with sqlite3.connect(path) as database:
            database.execute("PRAGMA journal_mode=WAL")
            database.execute("PRAGMA wal_autocheckpoint=0")
            database.execute("PRAGMA user_version=25")
            database.commit()
            self.assertTrue(path.with_name(path.name + "-wal").is_file())
            before = self.catalog_witness()
            self.assertNotEqual(self.invoke("catalog-preflight", "24").returncode, 0)
            self.assertEqual(self.catalog_witness(), before)
            self.assertEqual(database.execute("PRAGMA user_version").fetchone()[0], 25)

    def test_symlinked_catalog_and_parent_refuse(self):
        path = self.catalog()
        retained = path.with_name("retained.sqlite3")
        path.rename(retained)
        path.symlink_to(retained.name)
        before = retained.read_bytes()
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
        self.assertEqual(retained.read_bytes(), before)
        path.unlink()
        retained.rename(path)
        home = self.root / "Users/Operator"
        renamed = self.root / "RetainedHome"
        home.rename(renamed)
        home.symlink_to(renamed, target_is_directory=True)
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)

    def test_catalog_hardlink_fifo_and_mutable_parents_refuse(self):
        path = self.catalog()
        link = path.with_name("second-link")
        os.link(path, link)
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
        link.unlink()
        parent = path.parent
        parent.chmod(0o777)
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)
        parent.chmod(0o700)
        path.unlink()
        os.mkfifo(path, 0o600)
        started = time.monotonic()
        self.assertNotEqual(self.invoke("catalog-preflight", "25", timeout=2).returncode, 0)
        self.assertLess(time.monotonic() - started, 2)

    def test_newer_catalog_refusal_precedes_app_move_and_preserves_later_writes(self):
        self.catalog(25)
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        before = self.catalog_witness()
        # Execute the real preflight and real descriptor-bound rename as one
        # fail-closed sequence, retaining the original protected app on refusal.
        command = '"$1" --fixture-root "$2" catalog-preflight "$3" && "$1" --fixture-root "$2" "${@:4}"'
        result = subprocess.run(["/bin/zsh", "-c", command, "fixture", str(TOOL), str(self.root), "24",
                                 *map(str, self.rename_arguments(source, destination))], capture_output=True, timeout=6)
        self.assertNotEqual(result.returncode, 0)
        self.assertTrue(source.is_dir())
        self.assertFalse(destination.exists())
        self.assertEqual((source / "sentinel.bin").read_bytes(), b"owned payload\x00\xff")
        self.assertEqual(self.catalog_witness(), before)

    def test_shipping_scripts_gate_before_their_first_app_or_identity_mutation(self):
        scripts = pathlib.Path(__file__).resolve().parent
        preinstall = (scripts / "Installer/preinstall").read_text()
        self.assertLess(preinstall.index("\nrequire_catalog_compatible_install\n"),
                        preinstall.index('record_exists "/Users/$service_name"'))
        rollback = (scripts / "product-migration.zsh").read_text().split("rollback_migration() {", 1)[1]
        self.assertLess(rollback.index("  locate_old_app\n"), rollback.index("  require_rollback_catalog_compatibility\n"))
        self.assertLess(rollback.index("  require_rollback_catalog_compatibility\n"), rollback.index("  if exists \"$pair_file\""))

    def test_actual_rollback_guard_uses_declared_capability_or_unknown_without_build_mapping(self):
        scripts = pathlib.Path(__file__).resolve().parent
        source = (scripts / "product-migration.zsh").read_text()
        name = "require_rollback_catalog_compatibility"
        function = name + "() {" + source.split(name + "() {", 1)[1].split("\n}\n", 1)[0] + "\n}\n"
        app = self.bundle()
        contents = app / "Contents"
        contents.mkdir()
        shim = self.root / "fixture-native-command"
        shim.write_text("#!/bin/zsh\nexec " + shlex.quote(str(TOOL)) + " --fixture-root " +
                        shlex.quote(str(self.root)) + ' "$@"\n')
        shim.chmod(0o500)
        script = self.root / "rollback-guard-fixture.zsh"
        script.write_text('set -euo pipefail\nold_app_location="$1"\ncatalog_verifier="$2"\n'
                          'fail() { print -u2 -- "$*"; exit 65; }\n' + function + name + "\n")
        catalog = self.catalog(25)
        before = self.catalog_witness()
        for capability in (None, "unknown", "25", 25.0, True, 0, 2147483648, 24, 25):
            with self.subTest(capability=capability):
                info = {"CFBundleVersion": "120"}
                if capability is not None:
                    info["IPXeaseCatalogSchemaVersion"] = capability
                (contents / "Info.plist").write_bytes(plistlib.dumps(info))
                result = subprocess.run(["/bin/zsh", str(script), str(app), str(shim)],
                                        capture_output=True, timeout=6)
                self.assertEqual(result.returncode == 0, type(capability) is int and capability == 25, result.stderr)
                self.assertEqual(self.catalog_witness(), before)
        catalog.unlink()
        (contents / "Info.plist").write_bytes(plistlib.dumps({"CFBundleVersion": "117"}))
        result = subprocess.run(["/bin/zsh", str(script), str(app), str(shim)], capture_output=True, timeout=6)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_standard_archive_container_is_passive_but_direct_active_state_is_not_skipped(self):
        self.catalog_home()
        archives = self.root / "Users/Deleted Users"
        archives.mkdir(mode=0o700)
        (archives / "Previous Operator.dmg").write_bytes(b"archive bytes are never opened")
        result = self.invoke("catalog-preflight", "unknown", fault="localHomeMissing")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((archives / "Previous Operator.dmg").read_bytes(), b"archive bytes are never opened")
        (archives / "Library").mkdir()
        self.assertNotEqual(self.invoke("catalog-preflight", "25").returncode, 0)

    def test_standard_finder_metadata_is_passive_but_symlink_or_directory_is_not(self):
        self.catalog_home()
        metadata = self.root / "Users/.DS_Store"
        metadata.write_bytes(b"fixture Finder metadata is never opened")
        original = metadata.read_bytes()
        result = self.invoke("catalog-preflight", "unknown", fault="localHomeTimeout", timeout=3)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(metadata.read_bytes(), original)
        metadata.unlink()
        metadata.symlink_to("Operator", target_is_directory=True)
        self.assertNotEqual(self.invoke("catalog-preflight", "unknown").returncode, 0)
        metadata.unlink()
        metadata.mkdir(mode=0o700)
        # A directory must never inherit the file-only metadata exemption.
        self.assertNotEqual(self.invoke("catalog-preflight", "unknown").returncode, 0)

    def test_unrelated_empty_physical_home_does_not_require_account_search(self):
        self.catalog_home()
        (self.root / "Users/Unmapped Empty Home").mkdir(mode=0o700)
        result = self.invoke("catalog-preflight", "25", fault="localHomeTimeout", timeout=3)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_actual_catalog_requires_unique_matching_local_identity(self):
        self.catalog()
        before = self.catalog_witness()
        for fault in ("localHomeMissing", "localHomeAmbiguous", "localHomeMismatch"):
            with self.subTest(fault=fault):
                result = self.invoke("catalog-preflight", "25", fault=fault)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b"local account identity", result.stderr)
                self.assertEqual(self.catalog_witness(), before)

    def test_local_identity_lookup_stall_has_process_deadline_and_retains_catalog(self):
        self.catalog()
        before = self.catalog_witness()
        started = time.monotonic()
        result = self.invoke("catalog-preflight", "25", fault="localHomeTimeout", timeout=3)
        self.assertNotEqual(result.returncode, 0)
        self.assertLess(time.monotonic() - started, 3)
        self.assertIn(b"timed out without changing data", result.stderr)
        self.assertEqual(self.catalog_witness(), before)

    def test_current_verifier_selection_preserves_historical_mutation_tool_and_pins(self):
        source = (pathlib.Path(__file__).resolve().parent / "product-migration.zsh").read_text()
        name = "select_rollback_catalog_verifier"
        function = name + "() {" + source.split(name + "() {", 1)[1].split("\n}\n", 1)[0] + "\n}\n"
        identity_path = self.journal / "old-identity.plist"
        identity_path.write_bytes(plistlib.dumps({"authenticationLane": "privateExactPair", "teamIdentifier": ""}))
        historical_tool = self.journal / "product-migration-native"
        historical_tool.write_bytes(b"immutable historical mutation tool lacks new command")
        before = (historical_tool.stat().st_ino, historical_tool.read_bytes(), identity_path.read_bytes())
        current_tool = self.root / "product-migration-native"
        current_tool.write_text("#!/bin/zsh\nexec " + shlex.quote(str(TOOL)) + ' "$@"\n')
        current_tool.chmod(0o500)
        script = self.root / "current-recovery-companion.zsh"
        script.write_text('set -euo pipefail\nsetopt FUNCTION_ARGZERO\nmigration_companion_path="${0:A}"\n'
            'migration_companion_directory="${migration_companion_path:h}"\n'
            'journal_dir="$1"\nnative_tool="$journal_dir/product-migration-native"\n'
            'native_binary_hash=retainedBinary\nnative_source_hash=retainedSource\n'
            'exists() { [[ -e "$1" || -L "$1" ]]; }\n'
            'plist_value() { /usr/bin/plutil -extract "$2" raw -o - "$1"; }\n'
            'fail() { print -u2 -- "$*"; exit 65; }\n'
            # Authentication itself is covered by the existing signing gates;
            # this unit seam checks that verifier selection uses it and never
            # replaces the historical tool/pins after successful verification.
            'verify_native_tool() { [[ "$2" == privateExactPair && -z "$3" ]] || exit 65; '
            'native_tool="$1"; native_binary_hash=currentBinary; native_source_hash=currentSource; }\n' + function +
            name + '\n[[ "$native_tool" == "$journal_dir/product-migration-native" && '
            '"$native_binary_hash" == retainedBinary && "$native_source_hash" == retainedSource && '
            '"$catalog_verifier" == "$migration_companion_directory/product-migration-native" ]]\n')
        result = subprocess.run(["/bin/zsh", str(script), str(self.journal)], cwd=self.applications,
                                capture_output=True, timeout=6)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((historical_tool.stat().st_ino, historical_tool.read_bytes(), identity_path.read_bytes()), before)
        current_tool.chmod(0o700)
        current_tool.write_text("#!/bin/zsh\nexit 64\n")
        current_tool.chmod(0o500)
        result = subprocess.run(["/bin/zsh", str(script), str(self.journal)], cwd=self.applications,
                                capture_output=True, timeout=6)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"historical recovery companion has no catalog verifier", result.stderr)
        self.assertEqual((historical_tool.stat().st_ino, historical_tool.read_bytes(), identity_path.read_bytes()), before)

    def test_exclusive_retirement_and_restoration_preserve_inode_and_bytes(self):
        source = self.bundle()
        before = source.stat()
        destination = self.journal / "LegacyApp.app"
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(source.exists())
        self.assertEqual(destination.stat().st_ino, before.st_ino)
        self.assertEqual((destination / "sentinel.bin").read_bytes(), b"owned payload\x00\xff")
        result = self.invoke(*self.rename_arguments(destination, source))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(source.stat().st_ino, before.st_ino)

    def test_standard_admin_writable_applications_parent(self):
        try:
            os.chown(self.applications, -1, 80)
        except PermissionError:
            self.skipTest("Host cannot assign fixture Applications to admin GID80")
        self.applications.chmod(0o775)
        source = self.bundle()
        result = self.invoke(*self.rename_arguments(source, self.journal / "LegacyApp.app"))
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_world_writable_parent_refuses_before_move(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        self.applications.chmod(0o777)
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertFalse(destination.exists())

    def test_foreign_owned_source_refuses_before_move(self):
        if os.geteuid() != 0:
            self.skipTest("Foreign ownership fixture requires root; ordinary fixtures remain unprivileged")
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        os.chown(source, 65534, -1)
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertFalse(destination.exists())

    def test_existing_directory_never_nests_or_overwrites(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        destination.mkdir(mode=0o700)
        (destination / "retained.bin").write_bytes(b"keep")
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertEqual((destination / "retained.bin").read_bytes(), b"keep")

    def test_destination_appearing_at_syscall_boundary_preserves_source(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        result = self.invoke(*self.rename_arguments(source, destination), fault="destinationBeforeRename")
        self.assert_failed_preserved(result, source, destination)
        self.assertTrue(destination.is_dir())
        self.assertEqual(list(destination.iterdir()), [])

    def test_symlink_destination_and_target_remain_untouched(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        untouched = self.root / "untouched"
        untouched.mkdir(mode=0o700)
        destination.symlink_to(untouched, target_is_directory=True)
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertTrue(destination.is_symlink())
        self.assertEqual(list(untouched.iterdir()), [])

    def test_stale_inode_refuses_replacement_bundle(self):
        source = self.bundle()
        observed = source.stat()
        source.rename(self.root / "original-preserved")
        self.bundle(source)
        destination = self.journal / "LegacyApp.app"
        result = self.invoke(*self.rename_arguments(source, destination, observed))
        self.assert_failed_preserved(result, source, destination)
        self.assertFalse(destination.exists())
        self.assertTrue((self.root / "original-preserved/sentinel.bin").exists())

    def test_symlink_parent_refuses_without_following(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        moved_parent = self.root / "physical-applications"
        self.applications.rename(moved_parent)
        self.applications.symlink_to(moved_parent, target_is_directory=True)
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertFalse(destination.exists())

    def test_root_payload_writable_acl_refuses(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        subprocess.run(["/bin/chmod", "+a", "everyone allow write,delete", str(source)], check=True)
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)
        self.assertFalse(destination.exists())

    def test_unknown_acl_lookup_error_refuses_and_preserves_source(self):
        source = self.bundle()
        destination = self.journal / "LegacyApp.app"
        result = self.invoke(*self.rename_arguments(source, destination), fault="aclLookupFailure")
        self.assert_failed_preserved(result, source, destination)
        self.assertIn(b"stage=rename-source-parent", result.stderr)
        self.assertFalse(destination.exists())

    def test_namespace_does_not_move_unrelated_owned_directory(self):
        source = self.bundle(self.root / "unrelated")
        destination = self.journal / "LegacyApp.app"
        result = self.invoke(*self.rename_arguments(source, destination))
        self.assert_failed_preserved(result, source, destination)

    def test_helper_help_empty_environment_and_zero_exit(self):
        helper, log = self.helper(), self.log()
        result = self.invoke("helper-help", helper, log)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(b"physicalExitObserved=true", result.stdout)
        self.assertIn(b"exitCode=0", result.stdout)
        self.assertEqual(log.read_bytes(), b"ORIGINAL env-empty\n")

    def test_nonzero_helper_is_reaped_and_fails(self):
        result = self.invoke("helper-help", self.helper("nonzero"), self.log())
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"physicalExitObserved=true", result.stdout)
        self.assertIn(b"exitCode=7", result.stdout)

    def test_output_limit_fails_and_reaps_with_bounded_capture(self):
        log = self.log()
        result = self.invoke("helper-help", self.helper("flood"), log)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"physicalExitObserved=true", result.stdout)
        self.assertLessEqual(log.stat().st_size, 65536)
        self.assertEqual(log.stat().st_size, 65536)

    def test_nonempty_or_unrelated_log_is_never_overwritten(self):
        helper = self.helper()
        log = self.log()
        log.write_bytes(b"retained evidence")
        result = self.invoke("helper-help", helper, log)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(log.read_bytes(), b"retained evidence")
        unrelated = self.root / "unrelated-empty-file"
        unrelated.touch(mode=0o600)
        result = self.invoke("helper-help", helper, unrelated)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(unrelated.stat().st_size, 0)

    def test_broken_clock_kills_term_ignoring_child_with_bounded_reap(self):
        started = time.monotonic()
        result = self.invoke("helper-help", self.helper("ignoreterm"), self.log(), fault="clockAfterSpawn")
        self.assertLess(time.monotonic() - started, 5)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"physicalExitObserved=true", result.stdout)
        self.assertIn(b"signal=9", result.stdout)

    def test_inherited_ignored_sigchld_does_not_lose_child_reap(self):
        result = self.invoke("helper-help", self.helper(), self.log(),
                             preexec_fn=lambda: signal.signal(signal.SIGCHLD, signal.SIG_IGN))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(b"physicalExitObserved=true", result.stdout)

    def stop_owned(self, process):
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=3)

    def test_cancellation_reaps_owned_child(self):
        helper, log = self.helper("wait"), self.log()
        process = subprocess.Popen(self.command("helper-help", helper, log), stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE)
        self.addCleanup(self.stop_owned, process)
        deadline = time.monotonic() + 3
        while b"READY" not in log.read_bytes():
            self.assertIsNone(process.poll(), "Native helper exited before fixture readiness")
            self.assertLess(time.monotonic(), deadline, "Owned fixture never began")
            time.sleep(0.01)
        process.send_signal(signal.SIGINT)
        stdout, stderr = process.communicate(timeout=5)
        self.assertNotEqual(process.returncode, 0, stderr)
        self.assertIn(b"physicalExitObserved=true", stdout)
        self.assertIn(b"reason=interrupted", stdout)

    def test_held_helper_directory_prevents_bundle_path_substitution(self):
        helper, log = self.helper(), self.log()
        process = subprocess.Popen(self.command("helper-help", helper, log, fault="pauseBeforeSpawn"),
                                   stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.stop_owned, process)
        with selectors.DefaultSelector() as ready:
            ready.register(process.stdout, selectors.EVENT_READ)
            self.assertTrue(ready.select(timeout=3), "Native helper never reached its bounded descriptor barrier")
            self.assertEqual(process.stdout.readline(), b"FIXTURE_BOUND_HELPER\n")
        self.legacy.rename(self.journal / "LegacyApp.app")
        self.helper("replacement", self.legacy)
        stdout, stderr = process.communicate(input=b"C", timeout=5)
        self.assertEqual(process.returncode, 0, stderr)
        self.assertIn(b"physicalExitObserved=true", stdout)
        self.assertEqual(log.read_bytes(), b"ORIGINAL env-empty\n")

    def test_postexit_pipe_holder_fails_bounded_drain(self):
        started = time.monotonic()
        result = self.invoke("helper-help", self.helper("holdpipe"), self.log())
        self.assertLess(time.monotonic() - started, 2)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(b"physicalExitObserved=true", result.stdout)
        self.assertIn(b"reason=drainDeadline", result.stdout)
        # The finite inert descendant exits without signaling an unowned PID.
        time.sleep(0.7)


def compile_native(source, output, fixture):
    source_sha = hashlib.sha256(source.read_bytes()).hexdigest()
    command = ["/usr/bin/xcrun", "clang", "-std=c17", "-O2", "-Wall", "-Wextra", "-Werror",
               "-mmacosx-version-min=26.0", "-arch", "arm64", "-arch", "x86_64",
               '-DPXE_MIGRATION_SOURCE_SHA256="' + source_sha + '"']
    if fixture:
        command.append("-DPXE_MIGRATION_NATIVE_TESTING=1")
    subprocess.run(command + [str(source), "-framework", "OpenDirectory", "-framework", "CoreFoundation", "-o", str(output)], check=True, timeout=60)
    subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", "--options", "runtime",
                    "--identifier", "dev.pxestudio.productmigration", str(output)], check=True, timeout=15)
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--all-architectures", str(output)],
                   check=True, timeout=15)
    architectures = subprocess.run(["/usr/bin/lipo", "-archs", str(output)], check=True,
                                   capture_output=True, timeout=5).stdout.decode("ascii").split()
    if len(architectures) != 2 or set(architectures) != {"arm64", "x86_64"}:
        raise RuntimeError("Fixture compilation must cover both production architectures")
    output.chmod(0o555)


def main():
    global TOOL, PRODUCTION_TOOL, SOURCE, STUB
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--tool", type=pathlib.Path)
    parser.add_argument("--production-tool", type=pathlib.Path)
    parser.add_argument("--source", type=pathlib.Path,
                        default=pathlib.Path(__file__).resolve().parent / "InstallerNative/product-migration-native.c")
    args = parser.parse_args()
    if args.production_tool is not None and args.tool is None:
        parser.error("--production-tool requires an explicit --tool")
    SOURCE = args.source.resolve(strict=True)
    with owned_fixture() as compiler_root:
        if args.tool is None:
            TOOL = compiler_root / "product-migration-native-fixture"
            PRODUCTION_TOOL = compiler_root / "product-migration-native-production"
            compile_native(SOURCE, PRODUCTION_TOOL, fixture=False)
            compile_native(SOURCE, TOOL, fixture=True)
        else:
            TOOL = args.tool.resolve(strict=True)
            PRODUCTION_TOOL = args.production_tool.resolve(strict=True) if args.production_tool is not None else None
        if identity(TOOL)["fixtureMode"] != "true":
            raise RuntimeError("Refusing to run fixtures against a production tool")
        if PRODUCTION_TOOL is not None:
            if identity(PRODUCTION_TOOL)["fixtureMode"] != "false":
                raise RuntimeError("Production identity incorrectly enables fixtures")
            result = subprocess.run([str(PRODUCTION_TOOL), "--fixture-root", "/private/tmp/invalid", "rename-directory"],
                                    capture_output=True, timeout=5)
            if result.returncode == 0:
                raise RuntimeError("Production binary accepted a fixture entry point")
        fixture_source = compiler_root / "inert-child.c"
        STUB = compiler_root / "inert-child"
        fixture_source.write_text(STUB_SOURCE)
        subprocess.run(["/usr/bin/xcrun", "clang", "-std=c11", "-Wall", "-Wextra", "-Werror",
                        "-mmacosx-version-min=26.0", str(fixture_source), "-o", str(STUB)], check=True, timeout=30)
        suite = unittest.defaultTestLoader.loadTestsFromTestCase(NativeMigrationTests)
        result = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if result.wasSuccessful() else 1


if __name__ == "__main__":
    raise SystemExit(main())
