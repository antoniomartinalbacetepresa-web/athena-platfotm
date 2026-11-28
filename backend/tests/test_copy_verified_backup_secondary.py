from __future__ import annotations

import json
from pathlib import Path

import pytest

from app.database.athena_database import AthenaDatabase
from app.services.database_backup_service import DatabaseBackupService
from scripts.copy_verified_backup_secondary import copy_verified_backup


def _backup(tmp_path: Path) -> tuple[Path, Path]:
    database = AthenaDatabase(tmp_path / "live" / "athena.db")
    database.initialize()
    service = DatabaseBackupService(database)
    backup = tmp_path / "primary" / "athena-test.db"
    service.create_backup(backup)
    return backup, service.manifest_path_for(backup)


def test_verified_secondary_copy_preserves_manifest_digest(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    result = copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=tmp_path / "secondary")
    assert result["status"] == "secondary_copy_verified"
    assert Path(result["backup"]).read_bytes() == backup.read_bytes()
    assert Path(result["manifest"]).read_text() == manifest.read_text()
    assert result["sha256"] == json.loads(manifest.read_text())["sha256"]
    assert result["restore_drill"]["schema_version"] > 0
    assert result["policy"] == {
        "secondaryCopyVerified": True,
        "offsiteLocationOperatorAttested": False,
        "offsiteLocationVerified": False,
        "scheduledExecutionVerified": False,
        "productionRecoveryVerified": False,
    }


def test_secondary_copy_rejects_same_primary_directory(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    with pytest.raises(ValueError, match="destino secundario"):
        copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=backup.parent)


def test_secondary_copy_rejects_tampered_primary_before_copy(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    backup.write_bytes(backup.read_bytes() + b"tampered")
    with pytest.raises(RuntimeError, match="manifiesto"):
        copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=tmp_path / "secondary")
    assert not (tmp_path / "secondary").exists()


def test_secondary_copy_never_overwrites_existing_evidence(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    destination = tmp_path / "secondary"
    copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=destination)
    with pytest.raises(FileExistsError, match="ya contiene"):
        copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=destination)


def test_operator_attestation_is_recorded_but_never_promoted_to_verified_offsite_evidence(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    result = copy_verified_backup(
        backup_path=backup,
        manifest_path=manifest,
        destination_directory=tmp_path / "operator-declared-offsite",
        offsite_attested=True,
    )
    assert result["policy"]["secondaryCopyVerified"] is True
    assert result["policy"]["offsiteLocationOperatorAttested"] is True
    assert result["policy"]["offsiteLocationVerified"] is False
    assert result["policy"]["scheduledExecutionVerified"] is False
    assert result["policy"]["productionRecoveryVerified"] is False


def test_secondary_copy_does_not_infer_offsite_from_different_path(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    result = copy_verified_backup(
        backup_path=backup,
        manifest_path=manifest,
        destination_directory=tmp_path / "looks-remote-but-is-not-evidence",
    )
    assert result["policy"]["offsiteLocationOperatorAttested"] is False
    assert result["policy"]["offsiteLocationVerified"] is False


def test_secondary_copy_rejects_manifest_schema_mismatch_before_publication(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    payload = json.loads(manifest.read_text())
    payload["schema_version"] += 1
    manifest.write_text(json.dumps(payload))
    destination = tmp_path / "secondary"
    with pytest.raises(RuntimeError, match="versión de esquema"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=manifest,
            destination_directory=destination,
        )
    assert not destination.exists()


def test_secondary_copy_rejects_invalid_sqlite_even_with_matching_checksum(tmp_path: Path) -> None:
    import hashlib

    backup, manifest = _backup(tmp_path)
    backup.write_bytes(b"not an ATHENA SQLite database")
    payload = json.loads(manifest.read_text())
    payload["sha256"] = hashlib.sha256(backup.read_bytes()).hexdigest()
    payload["size_bytes"] = backup.stat().st_size
    manifest.write_text(json.dumps(payload))
    destination = tmp_path / "secondary"
    with pytest.raises(RuntimeError, match="SQLite"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=manifest,
            destination_directory=destination,
        )
    assert not destination.exists()


def test_secondary_copy_rolls_back_both_files_when_restore_drill_fails(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch,
) -> None:
    backup, manifest = _backup(tmp_path)
    destination = tmp_path / "secondary"

    def reject_drill(*args: object, **kwargs: object) -> None:
        raise RuntimeError("isolated restore failed")

    monkeypatch.setattr(DatabaseBackupService, "run_restore_drill", reject_drill)
    with pytest.raises(RuntimeError, match="isolated restore failed"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=manifest,
            destination_directory=destination,
        )
    assert not (destination / backup.name).exists()
    assert not (destination / manifest.name).exists()


def test_secondary_copy_requires_adjacent_canonical_manifest(tmp_path: Path) -> None:
    backup, manifest = _backup(tmp_path)
    detached_manifest = tmp_path / "detached.manifest.json"
    detached_manifest.write_bytes(manifest.read_bytes())
    with pytest.raises(ValueError, match="manifiesto debe corresponder"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=detached_manifest,
            destination_directory=tmp_path / "secondary",
        )


@pytest.mark.parametrize("relative_destination", ["ancestor", "nested"])
def test_secondary_copy_rejects_ancestor_or_nested_primary_destination(
    tmp_path: Path, relative_destination: str,
) -> None:
    backup, manifest = _backup(tmp_path)
    destination = (
        tmp_path if relative_destination == "ancestor"
        else backup.parent / "nested"
    )
    with pytest.raises(ValueError, match="independiente"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=manifest,
            destination_directory=destination,
        )
    assert not (destination / backup.name).exists()

def test_secondary_directory_durability_failure_removes_new_pair(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch,
) -> None:
    backup, manifest = _backup(tmp_path)
    destination = tmp_path / "secondary"

    original_directory_sync = DatabaseBackupService._fsync_directory
    synced_directories = []

    def reject_directory_sync(path: Path) -> None:
        synced_directories.append(Path(path))
        # Restore drills now flush their own directories too. Inject the fault
        # only at the secondary publication boundary this regression exercises.
        if Path(path) == destination:
            raise OSError("secondary directory fsync failed")
        original_directory_sync(path)

    monkeypatch.setattr(
        DatabaseBackupService, "_fsync_directory",
        staticmethod(reject_directory_sync),
    )
    with pytest.raises(OSError, match="secondary directory fsync failed"):
        copy_verified_backup(
            backup_path=backup,
            manifest_path=manifest,
            destination_directory=destination,
        )
    assert destination in synced_directories
    assert not (destination / backup.name).exists()
    assert not (destination / manifest.name).exists()
    assert backup.is_file() and manifest.is_file()


@pytest.mark.parametrize('replacement', ['backup', 'manifest', 'both'])
def test_secondary_failure_preserves_observed_concurrent_replacements(tmp_path, monkeypatch, replacement):
    backup, manifest = _backup(tmp_path)
    destination = tmp_path / 'secondary'
    original_sync = DatabaseBackupService._fsync_directory
    replacements = []

    def fail_after_replacement(path):
        if Path(path) != destination:
            original_sync(path)
            return
        for source, kind in ((backup, 'backup'), (manifest, 'manifest')):
            if replacement in (kind, 'both'):
                target = destination / source.name
                # Keep the original inode alive, avoiding accidental inode reuse.
                target.rename(destination / (source.name + '.original'))
                target.write_bytes(b'concurrent evidence must survive')
                replacements.append(target)
        raise OSError('synthetic secondary publication failure')

    monkeypatch.setattr(DatabaseBackupService, '_fsync_directory', staticmethod(fail_after_replacement))
    with pytest.raises(OSError, match='secondary publication failure'):
        copy_verified_backup(backup_path=backup, manifest_path=manifest, destination_directory=destination)
    assert replacements
    for target in replacements:
        assert target.read_bytes() == b'concurrent evidence must survive'
    assert backup.is_file() and manifest.is_file()
