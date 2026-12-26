#!/usr/bin/python3
"""Stage the fixed own-code Windows source kit before the app resource seal.

No Windows tools, keys, configuration, execution or provisioning are involved.
The reviewed manifest is pinned here and in the app export identity. All source
files are verified before this script touches a previously staged bundle folder.
"""

import hashlib
import json
import os
import pathlib
import stat
import sys
import uuid


MANIFEST = "WindowsServicingWorker.source-manifest.json"
MANIFEST_SHA256 = "7f3bc064f30aad610430a0216688f30957b1dc26b587ee9b1983eea4b9760106"
NAMES = frozenset((
    "WindowsServicingWorker.ps1", "WindowsServicingWorker.cs",
    "WindowsServicingWorker.Tests.ps1", "WindowsServicingWorker.README.md",
    "WindowsDriverSourceExtractionWorker.ps1", "WindowsDriverSourceExtractionWorker.cs",
    "WindowsDriverSourceExtractionWorker.Tests.ps1", "WindowsDriverSourceExtractionWorker.Fixtures.cs",
    "WindowsDriverSourceExtractionWorker.README.md", "worker-config.example.json",
))
ALL_NAMES = NAMES | {MANIFEST}
DIRECTORY_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC | os.O_NOFOLLOW


def physical_directory(path):
    path = pathlib.Path(path)
    if not path.is_absolute() or any(part in (".", "..") for part in path.parts) or "\0" in str(path):
        raise ValueError("a physical absolute directory is required")
    current = os.open("/", DIRECTORY_FLAGS)
    try:
        for component in path.parts[1:]:
            next_fd = os.open(component, DIRECTORY_FLAGS, dir_fd=current)
            os.close(current)
            current = next_fd
        return current
    except BaseException:
        os.close(current)
        raise


def file_identity(info):
    return (info.st_dev, info.st_ino, info.st_mode, info.st_uid, info.st_gid,
            info.st_nlink, info.st_size, info.st_mtime_ns, info.st_ctime_ns)


def read_regular(directory, name, maximum):
    if name not in ALL_NAMES:
        raise ValueError("unsupported worker file")
    fd = os.open(name, os.O_RDONLY | os.O_CLOEXEC | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=directory)
    try:
        before = os.fstat(fd)
        if not stat.S_ISREG(before.st_mode) or before.st_nlink != 1 or not 0 < before.st_size <= maximum:
            raise ValueError("worker file must be a bounded, single-link regular file")
        chunks = []
        count = 0
        while count <= maximum:
            chunk = os.read(fd, min(16384, maximum + 1 - count))
            if not chunk:
                break
            chunks.append(chunk)
            count += len(chunk)
        after = os.fstat(fd)
        named = os.stat(name, dir_fd=directory, follow_symlinks=False)
        if count != before.st_size or count > maximum or file_identity(before) != file_identity(after) or file_identity(after) != file_identity(named):
            raise ValueError("worker file changed while reading")
        return b"".join(chunks)
    finally:
        os.close(fd)


def verified_inputs(project):
    source = physical_directory(project / "Scripts")
    try:
        manifest = read_regular(source, MANIFEST, 64 * 1024)
        if hashlib.sha256(manifest).hexdigest() != MANIFEST_SHA256:
            raise ValueError("Windows worker source inventory identity mismatch")
        document = json.loads(manifest)
        entries = document.get("files")
        if document.get("schemaVersion") != 1 or not isinstance(entries, list) or len(entries) != len(NAMES) or \
                {entry["path"] for entry in entries} != {"Scripts/" + name for name in NAMES}:
            raise ValueError("Windows worker inventory is not the fixed finite source set")
        inputs = {MANIFEST: manifest}
        for entry in entries:
            name = entry["path"][len("Scripts/"):]
            count = entry["byteCount"]
            if type(count) is not int or not 0 < count <= 2 * 1024 * 1024 or name not in NAMES:
                raise ValueError("invalid worker file bound")
            data = read_regular(source, name, count)
            if len(data) != count or hashlib.sha256(data).hexdigest() != entry["sha256"]:
                raise ValueError("Windows worker source size/hash mismatch")
            inputs[name] = data
        if sum(map(len, inputs.values())) > 8 * 1024 * 1024:
            raise ValueError("worker source kit exceeds its total bound")
        return inputs
    finally:
        os.close(source)


def write_new(directory, name, data):
    fd = os.open(name, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_CLOEXEC | os.O_NOFOLLOW, 0o444, dir_fd=directory)
    try:
        offset = 0
        while offset < len(data):
            written = os.write(fd, data[offset:])
            if written <= 0:
                raise OSError("worker source write made no progress")
            offset += written
        os.fsync(fd)
    finally:
        os.close(fd)


def remove_known_bundle_copy(resources):
    try:
        previous = os.open("WindowsWorker", DIRECTORY_FLAGS, dir_fd=resources)
    except FileNotFoundError:
        return
    try:
        if set(os.listdir(previous)) != {"Scripts"}:
            raise ValueError("refusing to remove unexpected WindowsWorker build content")
        scripts = os.open("Scripts", DIRECTORY_FLAGS, dir_fd=previous)
        try:
            if set(os.listdir(scripts)) != ALL_NAMES:
                raise ValueError("refusing to remove unexpected Windows worker files")
            # Validate the whole finite old build inventory before deleting any.
            for name in ALL_NAMES:
                read_regular(scripts, name, 2 * 1024 * 1024)
            os.fchmod(scripts, 0o700)
            os.fchmod(previous, 0o700)
            for name in ALL_NAMES:
                os.unlink(name, dir_fd=scripts)
        finally:
            os.close(scripts)
        os.rmdir("Scripts", dir_fd=previous)
    finally:
        os.close(previous)
    os.rmdir("WindowsWorker", dir_fd=resources)


def stage(app, project):
    if app.suffix != ".app":
        raise ValueError("destination must be an application build")
    inputs = verified_inputs(project)
    resources = physical_directory(app / "Contents" / "Resources")
    staging_name = ".ipxease-worker-stage-" + uuid.uuid4().hex
    staging = -1
    scripts = -1
    published = False
    try:
        os.mkdir(staging_name, 0o700, dir_fd=resources)
        staging = os.open(staging_name, DIRECTORY_FLAGS, dir_fd=resources)
        os.mkdir("Scripts", 0o700, dir_fd=staging)
        scripts = os.open("Scripts", DIRECTORY_FLAGS, dir_fd=staging)
        for name, data in sorted(inputs.items()):
            write_new(scripts, name, data)
        for name, data in inputs.items():
            if read_regular(scripts, name, len(data)) != data:
                raise ValueError("staged Windows worker bytes failed verification")
        if set(os.listdir(scripts)) != ALL_NAMES:
            raise ValueError("staged Windows worker contains unexpected files")
        os.fsync(scripts)
        os.fsync(staging)
        remove_known_bundle_copy(resources)
        os.rename(staging_name, "WindowsWorker", src_dir_fd=resources, dst_dir_fd=resources)
        published = True
        os.fchmod(scripts, 0o555)
        os.fchmod(staging, 0o555)
        os.fsync(resources)
        print("Verified and staged 11 Windows worker source/guide files; no external tools or secrets.")
    finally:
        if not published and scripts >= 0:
            for name in ALL_NAMES:
                try:
                    os.unlink(name, dir_fd=scripts)
                except FileNotFoundError:
                    pass
        if scripts >= 0:
            os.close(scripts)
        if not published and staging >= 0:
            try:
                os.rmdir("Scripts", dir_fd=staging)
            except FileNotFoundError:
                pass
        if staging >= 0:
            os.close(staging)
        if not published:
            try:
                os.rmdir(staging_name, dir_fd=resources)
            except FileNotFoundError:
                pass
        os.close(resources)


def main():
    if len(sys.argv) != 2:
        raise ValueError("usage: stage-windows-worker.py /physical/path/to/IPXease.app")
    project = pathlib.Path(__file__).absolute().parent.parent
    stage(pathlib.Path(sys.argv[1]).absolute(), project)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, json.JSONDecodeError) as error:
        print("Windows worker staging failed: " + str(error), file=sys.stderr)
        sys.exit(1)
