"""Published SQLite recovery points must not expose account data to other users."""
import os
import stat

import pytest

from app.database.athena_database import AthenaDatabase
from app.services.database_backup_service import DatabaseBackupService

pytestmark = pytest.mark.skipif(os.name != 'posix', reason='POSIX file mode contract; Windows ACLs are separate')


@pytest.mark.parametrize('restore', [False, True])
def test_recovery_files_are_owner_only_even_with_permissive_umask(tmp_path, restore):
    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    database.database_path.chmod(0o640)
    service = DatabaseBackupService(database)
    backup = tmp_path / 'backups' / 'copy.db'
    previous_umask = os.umask(0)
    try:
        metadata = service.create_backup(backup)
        destination = tmp_path / 'restored' / 'copy.db'
        if restore:
            assert service.restore_backup(backup, destination) == metadata
    finally:
        os.umask(previous_umask)
    paths = [backup, service.manifest_path_for(backup)]
    if restore:
        paths.append(destination)
    assert all(stat.S_IMODE(path.stat().st_mode) == 0o600 for path in paths)
    assert stat.S_IMODE(database.database_path.stat().st_mode) == 0o640
    assert service.verify_backup(backup) == metadata


def test_secondary_recovery_pair_is_private_from_creation_with_permissive_umask(tmp_path):
    from scripts.copy_verified_backup_secondary import copy_verified_backup

    database = AthenaDatabase(tmp_path / 'live.db')
    database.initialize()
    service = DatabaseBackupService(database)
    backup = tmp_path / 'primary' / 'copy.db'
    metadata = service.create_backup(backup)
    previous_umask = os.umask(0)
    try:
        result = copy_verified_backup(
            backup_path=backup, manifest_path=service.manifest_path_for(backup),
            destination_directory=tmp_path / 'secondary',
        )
    finally:
        os.umask(previous_umask)
    from pathlib import Path
    assert stat.S_IMODE(Path(result['backup']).stat().st_mode) == 0o600
    assert stat.S_IMODE(Path(result['manifest']).stat().st_mode) == 0o600
    assert service.verify_backup(Path(result['backup'])) == metadata
