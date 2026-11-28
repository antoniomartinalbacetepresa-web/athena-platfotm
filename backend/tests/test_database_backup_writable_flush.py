"""Windows-compatible durable backup publication; no live data or external IO."""
import os
import stat

import pytest

from app.database.athena_database import AthenaDatabase
from app.services.database_backup_service import DatabaseBackupService


def test_backup_flush_uses_writable_regular_descriptors_and_preserves_hash(tmp_path, monkeypatch):
    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    service = DatabaseBackupService(database)
    original_fsync = os.fsync
    regular_flushes = []

    def windows_compatible_flush(descriptor):
        if stat.S_ISREG(os.fstat(descriptor).st_mode):
            # A zero-length write changes no bytes but rejects a read-only fd,
            # reproducing Windows _commit's EBADF on a Linux test runner too.
            assert os.write(descriptor, b'') == 0
            regular_flushes.append(descriptor)
        original_fsync(descriptor)

    monkeypatch.setattr(os, 'fsync', windows_compatible_flush)
    destination = tmp_path / 'backups' / 'copy.db'
    metadata = service.create_backup(destination)
    assert len(regular_flushes) == 2
    assert service.verify_backup(destination) == metadata
    assert service.restore_backup(destination, tmp_path / 'restored.db') == metadata


@pytest.mark.parametrize('failed_flush', [1, 2])
def test_staged_flush_failure_does_not_publish_an_uncommitted_backup(tmp_path, monkeypatch, failed_flush):
    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    service = DatabaseBackupService(database)
    original_fsync = os.fsync
    regular_flushes = 0

    def reject_flush(descriptor):
        nonlocal regular_flushes
        if stat.S_ISREG(os.fstat(descriptor).st_mode):
            regular_flushes += 1
            if regular_flushes == failed_flush:
                raise OSError('synthetic durable flush failure')
        original_fsync(descriptor)

    monkeypatch.setattr(os, 'fsync', reject_flush)
    destination = tmp_path / 'backups' / 'copy.db'
    with pytest.raises(OSError, match='durable flush failure'):
        service.create_backup(destination)
    assert not destination.exists()
    assert not service.manifest_path_for(destination).exists()
    assert not list(destination.parent.glob('.*.staging-*'))
    assert database.database_path.exists()


def test_restore_flush_failure_does_not_publish_destination(tmp_path, monkeypatch):
    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    service = DatabaseBackupService(database)
    backup = tmp_path / 'backups' / 'copy.db'
    original = service.create_backup(backup)
    destination = tmp_path / 'restored' / 'copy.db'

    def reject_flush(descriptor):
        raise OSError('synthetic restore flush failure')

    monkeypatch.setattr(os, 'fsync', reject_flush)
    with pytest.raises(OSError, match='restore flush failure'):
        service.restore_backup(backup, destination)
    assert not destination.exists()
    assert not list(destination.parent.glob('.*.restore-*'))
    assert service.verify_backup(backup) == original


@pytest.mark.parametrize('replaced_by_concurrent_writer', [False, True])
def test_restore_directory_failure_preserves_only_concurrent_destination(tmp_path, monkeypatch, replaced_by_concurrent_writer):
    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    service = DatabaseBackupService(database)
    backup = tmp_path / 'backups' / 'copy.db'
    original = service.create_backup(backup)
    destination = tmp_path / 'restored' / 'copy.db'

    def reject_directory(directory):
        assert destination.is_file()
        if replaced_by_concurrent_writer:
            destination.unlink()
            destination.write_bytes(b'concurrent destination must survive')
        raise OSError('synthetic restore directory failure')

    monkeypatch.setattr(DatabaseBackupService, '_fsync_directory', staticmethod(reject_directory))
    with pytest.raises(OSError, match='restore directory failure'):
        service.restore_backup(backup, destination)
    if replaced_by_concurrent_writer:
        assert destination.read_bytes() == b'concurrent destination must survive'
    else:
        assert not destination.exists()
    assert not list(destination.parent.glob('.*.restore-*'))
    assert service.verify_backup(backup) == original
